import 'dart:async';
import 'dart:convert';
import 'dart:io';

Future<String> compileCliBinary() async {
  final dir = await Directory.systemTemp.createTemp('airclone_wire_bin_');
  final output = '${dir.path}/airclone-cli';
  final result = await Process.run(Platform.resolvedExecutable, [
    'compile',
    'exe',
    'bin/airclone_cli.dart',
    '-o',
    output,
  ], workingDirectory: Directory.current.path);
  if (result.exitCode != 0) {
    throw StateError('compile failed: ${result.stdout}\n${result.stderr}');
  }
  return output;
}

Future<ProcessResult> runCliBinary(
  String binary,
  List<String> args, {
  required Map<String, String> environment,
  String? stdinText,
}) async {
  final process = await Process.start(
    binary,
    args,
    environment: environment,
    includeParentEnvironment: false,
  );
  final stdoutFuture = process.stdout.transform(utf8.decoder).join();
  final stderrFuture = process.stderr.transform(utf8.decoder).join();
  try {
    if (stdinText != null) {
      process.stdin.write(stdinText);
    }
    await process.stdin.close();
  } catch (_) {
    // The program may exit without reading stdin.
  }
  final code = await process.exitCode;
  return ProcessResult(
    process.pid,
    code,
    await stdoutFuture,
    await stderrFuture,
  );
}

Future<Map<String, String>> baseEnv(Directory root) async {
  final home = Directory('${root.path}/home');
  await home.create(recursive: true);
  final runtime = Directory('${root.path}/run');
  await runtime.create(recursive: true);
  return {
    'HOME': home.path,
    'XDG_RUNTIME_DIR': runtime.path,
    'PATH': Platform.environment['PATH'] ?? '/usr/bin:/bin',
  };
}

class McpProcess {
  final Process process;
  final StreamIterator<String> _lines;
  final StringBuffer stderrBuffer = StringBuffer();
  late final StreamSubscription<String> _stderrSub;

  McpProcess._(this.process)
    : _lines = StreamIterator(
        process.stdout
            .cast<List<int>>()
            .transform(utf8.decoder)
            .transform(const LineSplitter()),
      ) {
    _stderrSub = process.stderr
        .cast<List<int>>()
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
          stderrBuffer.writeln(line);
        });
  }

  static Future<McpProcess> start(
    String binary,
    List<String> args,
    Map<String, String> env,
  ) async {
    final process = await Process.start(
      binary,
      args,
      environment: env,
      includeParentEnvironment: false,
    );
    return McpProcess._(process);
  }

  void send(Object message) {
    process.stdin.add(utf8.encode('${jsonEncode(message)}\n'));
  }

  void sendRaw(String text) {
    process.stdin.write(text);
  }

  Future<Map<String, Object?>> read([
    Duration timeout = const Duration(seconds: 10),
  ]) async {
    final hasNext = await _lines.moveNext().timeout(timeout);
    if (!hasNext) throw StateError('stdout closed');
    final decoded = jsonDecode(_lines.current);
    return (decoded as Map).cast<String, Object?>();
  }

  Future<void> closeStdin() => process.stdin.close();

  Future<int> finish([Duration timeout = const Duration(seconds: 10)]) =>
      process.exitCode.timeout(timeout);

  Future<void> kill() async {
    process.kill();
    await process.exitCode;
  }

  Future<void> waitStreamDone() => _stderrSub.cancel();
}

// Builds the console program `airclone-cli` for the system this runs on.
//
//   dart tool/build_cli.dart --out <folder>
//
// It compiles packages/airclone_wire/bin/airclone_cli.dart to a self-contained
// executable, prints its size, and runs `--help` once as a check. The output
// name is `airclone-cli.exe` on Windows and `airclone-cli` elsewhere, so it
// sits beside the app executable under the name DECISIONS.md D3 gives it.
//
// The script is deliberately pure Dart: Dart ships with Flutter on all three
// release runners (Linux, Windows and macOS). On macOS it builds the slice for
// the runner's own processor only; release.yml builds the two Mac slices on
// two runners and joins them with lipo, because `dart compile exe` cannot
// cross-compile macOS targets (Dart 3.13 accepts only Linux cross targets).
import 'dart:io';

const String _helpMarker = 'Airclone command line.';
const String _commandsMarker = 'Commands:';

Future<void> main(List<String> args) async {
  exitCode = await _run(args);
}

Future<int> _run(List<String> args) async {
  String? out;
  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    if (arg == '--help' || arg == '-h') {
      stdout.writeln('Usage: dart tool/build_cli.dart --out <folder>');
      return 0;
    }
    if (arg == '--out' || arg == '-o') {
      if (i + 1 >= args.length) return _usage('--out needs a folder');
      out = args[++i];
    } else if (arg.startsWith('--out=')) {
      out = arg.substring('--out='.length);
    } else if (arg.startsWith('-')) {
      return _usage('unknown option: $arg');
    } else if (out == null) {
      out = arg;
    } else {
      return _usage('more than one output folder given');
    }
  }
  if (out == null || out.trim().isEmpty)
    return _usage('no output folder given');

  final repoRoot = File.fromUri(Platform.script).parent.parent;
  final packageDir = Directory(_join(repoRoot.path, 'packages/airclone_wire'));
  final entry = File(_join(packageDir.path, 'bin/airclone_cli.dart'));
  if (!entry.existsSync()) {
    stderr.writeln('build_cli: cannot find ${entry.path}');
    return 1;
  }

  final dart = Platform.resolvedExecutable;
  // Use the local pub cache first: a machine without internet has the
  // packages after `pub get --offline`, but plain `dart pub get` still asks
  // pub.dev for advisories and fails there. Fall back to the network when the
  // cache cannot satisfy the lockfile.
  var pub = await _runToEnd(dart, const [
    'pub',
    'get',
    '--offline',
  ], workingDirectory: packageDir.path);
  if (pub == null) return 1;
  if (pub.exitCode != 0) {
    pub = await _runToEnd(dart, const [
      'pub',
      'get',
    ], workingDirectory: packageDir.path);
    if (pub == null) return 1;
  }
  if (pub.exitCode != 0) {
    _printFailure('dart pub get failed in ${packageDir.path}', pub);
    return 1;
  }

  final outDir = Directory(out).absolute;
  outDir.createSync(recursive: true);
  final name = Platform.isWindows ? 'airclone-cli.exe' : 'airclone-cli';
  final output = File(_join(outDir.path, name));
  if (output.existsSync()) output.deleteSync();

  final compile = await _runToEnd(dart, [
    'compile',
    'exe',
    '--verbosity=error',
    'bin/airclone_cli.dart',
    '-o',
    output.path,
  ], workingDirectory: packageDir.path);
  if (compile == null) return 1;
  if (compile.exitCode != 0) {
    _printFailure('dart compile exe failed', compile);
    return 1;
  }

  final size = output.existsSync() ? output.lengthSync() : 0;
  if (size == 0) {
    stderr.writeln('build_cli: $name was not written to ${output.path}');
    return 1;
  }
  if (!Platform.isWindows) {
    // dart compile exe writes 0700; packages need a normal executable mode.
    final chmod = await _runToEnd('chmod', [
      '755',
      output.path,
    ], workingDirectory: outDir.path);
    if (chmod == null || chmod.exitCode != 0) {
      if (chmod != null) {
        _printFailure('chmod 755 failed on ${output.path}', chmod);
      }
      return 1;
    }
  }
  stdout.writeln('Built $name: $size bytes at ${output.path}');

  final help = await _runToEnd(output.path, const [
    '--help',
  ], workingDirectory: outDir.path);
  if (help == null) return 1;
  final text = help.stdout.toString();
  if (help.exitCode != 0 ||
      !text.contains(_helpMarker) ||
      !text.contains(_commandsMarker)) {
    _printFailure('$name --help did not print the command help', help);
    return 1;
  }
  stdout.writeln('Checked --help: exit 0, ${text.length} characters');
  return 0;
}

int _usage(String message) {
  stderr.writeln('build_cli: $message');
  stderr.writeln('Usage: dart tool/build_cli.dart --out <folder>');
  return 2;
}

Future<ProcessResult?> _runToEnd(
  String executable,
  List<String> args, {
  required String workingDirectory,
}) async {
  try {
    return await Process.run(
      executable,
      args,
      workingDirectory: workingDirectory,
      runInShell: false,
    );
  } on ProcessException catch (error) {
    stderr.writeln('build_cli: could not run $executable: ${error.message}');
    return null;
  }
}

void _printFailure(String message, ProcessResult result) {
  stderr.writeln('build_cli: $message');
  final out = result.stdout.toString().trim();
  final err = result.stderr.toString().trim();
  if (out.isNotEmpty) stderr.writeln(out);
  if (err.isNotEmpty) stderr.writeln(err);
}

String _join(String base, String relative) {
  final sep = Platform.pathSeparator;
  final normalized = relative.replaceAll('/', sep);
  return base.endsWith(sep) ? '$base$normalized' : '$base$sep$normalized';
}

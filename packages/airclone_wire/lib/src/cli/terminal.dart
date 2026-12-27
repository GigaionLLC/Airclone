import 'dart:async';
import 'dart:convert';
import 'dart:io';

abstract class CliTerminal {
  void writeOut(String text);
  void writeErr(String text);
  Future<void> flush();
  bool get stdinHasTerminal;
  bool get stdoutHasTerminal;
  Future<String?> readLine();

  /// Raw bytes, for output that must stay byte for byte.
  void writeOutBytes(List<int> bytes) =>
      writeOut(utf8.decode(bytes, allowMalformed: true));
  void writeErrBytes(List<int> bytes) =>
      writeErr(utf8.decode(bytes, allowMalformed: true));
}

class StdCliTerminal implements CliTerminal {
  final _outputFailures = StreamController<Object>.broadcast();

  StdCliTerminal() {
    // A closed pipe can fail asynchronously on done, after flush has returned.
    unawaited(
      stdout.done.then(
        (_) {},
        onError: (Object e) {
          if (!_outputFailures.isClosed) _outputFailures.add(e);
        },
      ),
    );
    unawaited(
      stderr.done.then(
        (_) {},
        onError: (Object e) {
          if (!_outputFailures.isClosed) _outputFailures.add(e);
        },
      ),
    );
  }

  /// Errors of stdout or stderr that arrive after a write (broken pipe).
  Stream<Object> get outputFailures => _outputFailures.stream;

  @override
  void writeOut(String text) => stdout.write(text);

  @override
  void writeOutBytes(List<int> bytes) => stdout.add(bytes);

  @override
  void writeErr(String text) => stderr.write(text);

  @override
  void writeErrBytes(List<int> bytes) => stderr.add(bytes);

  @override
  Future<void> flush() async {
    await stdout.flush();
    await stderr.flush();
  }

  @override
  bool get stdinHasTerminal => stdin.hasTerminal;

  @override
  bool get stdoutHasTerminal => stdout.hasTerminal;

  bool get stderrHasTerminal => stderr.hasTerminal;

  @override
  Future<String?> readLine() async {
    await flush();
    return stdin.readLineSync();
  }
}

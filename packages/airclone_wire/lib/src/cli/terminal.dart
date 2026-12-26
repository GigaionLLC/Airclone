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

  @override
  Future<String?> readLine() async {
    await flush();
    return stdin.readLineSync();
  }
}

import 'dart:io';

abstract class CliTerminal {
  void writeOut(String text);
  void writeErr(String text);
  Future<void> flush();
  bool get stdinHasTerminal;
  bool get stdoutHasTerminal;
  Future<String?> readLine();
}

class StdCliTerminal implements CliTerminal {
  @override
  void writeOut(String text) => stdout.write(text);

  @override
  void writeErr(String text) => stderr.write(text);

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

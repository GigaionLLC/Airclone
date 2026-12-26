// Trial console helper for lane airclone-14-proof: copies stdin bytes to stdout,
// exits 0 at end of input. Built with `dart compile exe` to measure a pure
// console alternative to the GUI-subsystem app executable.
import 'dart:async';
import 'dart:io';

Future<void> main(List<String> args) async {
  await for (final chunk in stdin) {
    stdout.add(chunk);
    await stdout.flush();
  }
  await stdout.flush();
  exit(0);
}

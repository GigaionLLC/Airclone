/// Proof trial for 1.4.0 (lane/airclone-14-proof): does the app's own process
/// carry stdin/stdout cleanly when no window is wanted?
///
/// `--stdio-echo` copies stdin bytes to stdout and exits 0 on end of input.
/// Deliberately imports only dart:io, so a stray print from anything else
/// shows up as dirt on stdout instead of being blamed on this file.
library;

import 'dart:async';
import 'dart:io';

const String kStdioEchoFlag = '--stdio-echo';

bool isStdioEchoInvocation(List<String> args) =>
    args.contains(kStdioEchoFlag);

/// Copies stdin to stdout byte for byte, flushing every chunk, and exits 0 at
/// end of input. Never returns.
Future<Never> runStdioEcho() async {
  await for (final chunk in stdin) {
    stdout.add(chunk);
    await stdout.flush();
  }
  await stdout.flush();
  exit(0);
}

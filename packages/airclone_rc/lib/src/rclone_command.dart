/// A child rclone program started for one command (the terminal console).
library;

import 'dart:async';
import 'dart:io';

/// Starts a standalone `rclone <args>` child with the engine's own program,
/// config file and config password. Off [RcloneClient] on purpose: only the
/// spawned-binary engine can run one.
abstract interface class RcloneCommandHost {
  Future<RcloneCommand> startCommand(
    List<String> args, {
    String? workingDirectory,
  });
}

class RcloneCommand {
  factory RcloneCommand(Process process) => RcloneCommand._(
    process.stdout,
    process.stderr,
    process.exitCode,
    process.pid,
    () => _stopProcess(process),
  );

  /// For tests: streams, an exit code and what ending it does.
  RcloneCommand.forTest({
    required Stream<List<int>> stdout,
    required Stream<List<int>> stderr,
    required Future<int> exitCode,
    required Future<void> Function() stop,
    int pid = 0,
  }) : this._(stdout, stderr, exitCode, pid, stop);

  RcloneCommand._(
    this.stdout,
    this.stderr,
    this.exitCode,
    this.pid,
    Future<void> Function() stop,
  ) : _stop = stop;

  final Stream<List<int>> stdout;
  final Stream<List<int>> stderr;
  final Future<int> exitCode;
  final int pid;
  final Future<void> Function() _stop;
  Future<void>? _stopped;

  /// Ends the child: TERM, five seconds, KILL on POSIX; kill on Windows (it is
  /// also in the app's kill-on-close job object).
  Future<void> stop() => _stopped ??= _stop();
}

Future<void> _stopProcess(Process process) async {
  if (Platform.isWindows) {
    try {
      process.kill();
    } catch (_) {}
    try {
      await process.exitCode.timeout(const Duration(seconds: 5));
    } catch (_) {}
    return;
  }
  try {
    process.kill(ProcessSignal.sigterm);
  } catch (_) {}
  try {
    await process.exitCode.timeout(const Duration(seconds: 5));
  } catch (_) {
    try {
      process.kill(ProcessSignal.sigkill);
    } catch (_) {}
    try {
      await process.exitCode.timeout(const Duration(seconds: 2));
    } catch (_) {}
  }
}

/// Runs one rclone command from a terminal (`airclone-cli console ...`).
///
/// The app checks the words itself, starts the engine's own rclone program as a
/// child and streams its output. Nothing is asked, like rclone itself.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' show min;

import 'package:airclone_ipc/limits.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:path/path.dart' as p;

import '../rclone/models/job.dart';
import '../state/console/console_command.dart';
import '../state/console/console_redaction.dart';
import '../state/console/rclone_commands.dart';
import '../state/engine_flags.dart';
import '../state/quick/quick_client.dart' show engineBehind;
import 'errors.dart';
import 'gate.dart';
import 'look_actions.dart';

/// A row in the transfers list for a running console command.
abstract interface class ConsoleJobs {
  int start(String source);
  void onStop(int id, Future<void> Function() stop);
  void finish(int id, JobStatus status, {String? error});
}

class NoConsoleJobs implements ConsoleJobs {
  const NoConsoleJobs();
  @override
  int start(String source) => -1;
  @override
  void onStop(int id, Future<void> Function() stop) {}
  @override
  void finish(int id, JobStatus status, {String? error}) {}
}

/// All console commands running now, so quitting Airclone or turning the
/// switches off ends every one of them.
class ConsoleRuns {
  final _stops = <Future<void> Function()>{};

  void add(Future<void> Function() stop) => _stops.add(stop);
  void remove(Future<void> Function() stop) => _stops.remove(stop);

  bool get isEmpty => _stops.isEmpty;
  bool get isFull => _stops.length >= 4;

  Future<void> stopAll() async {
    final all = [..._stops];
    if (all.isEmpty) return;
    await Future.wait([
      for (final stop in all) stop().catchError((Object _) {}),
    ]);
  }
}

Future<Answer> runConsole(
  AllowedCall call,
  CallStop stop,
  ConsoleJobs jobs,
  ConsoleRuns runs,
) async {
  if (!call.caller.cli) {
    throw const AssistantError(AssistantCode.consoleForbidden);
  }
  final words = [for (final w in call.args['words'] as List) w as String];
  final cmd = ConsoleCommand(words);
  final flags = cmd.flags;
  for (final flag in flags) {
    final name = flagName(flag);
    if (kRefusedEngineFlags.contains(name)) {
      throw AssistantError(
        AssistantCode.consoleRefused,
        'Blocked: "$name" cannot be used in the console — it can expose '
        'credentials or start a server. Remove it and run "${cmd.verb}" again.',
      );
    }
  }
  final tier = classifyTier(cmd.verb, flags);
  if (tier == CommandTier.blocked) {
    throw AssistantError(
      AssistantCode.consoleRefused,
      blockedMessage(cmd.verb, flags),
    );
  }
  if (hasCredentialDump(cmd)) {
    throw const AssistantError(
      AssistantCode.consoleRefused,
      'Refused: -vv / --dump can echo credentials to the log. Remove it, or '
      'use a lower verbosity.',
    );
  }
  if (cmd.verb == 'rcat') {
    throw const AssistantError(
      AssistantCode.consoleRefused,
      'Refused: "rcat" reads its input from standard input, and commands in the '
      'terminal cannot send input to rclone.',
    );
  }
  final cwd = call.args['cwd'] as String;
  if (!p.isAbsolute(cwd) || !FileSystemEntity.isDirectorySync(cwd)) {
    throw const AssistantError(AssistantCode.consoleCwd);
  }

  final behind = engineBehind(call.client);
  if (behind is! RcloneCommandHost) {
    throw const AssistantError(AssistantCode.consoleEngine);
  }
  final RcloneCommandHost host = behind as RcloneCommandHost;
  if (stop.stopped) throw AssistantError(stop.why!);
  if (runs.isFull) throw const AssistantError(AssistantCode.busy);
  stop.acting.value = true;

  final safe = redactedPreview(cmd);
  final jobId = jobs.start(safe);
  RcloneCommand? process;
  final spawned = Completer<RcloneCommand?>();
  var stopRequested = false;
  var killedByStop = false;
  Future<void> kill() async {
    stopRequested = true;
    try {
      final child = process ?? await spawned.future;
      await child?.stop();
    } catch (_) {
      // It never started, or is already gone.
    }
  }

  jobs.onStop(jobId, kill);
  runs.add(kill);
  var status = JobStatus.failed;
  String? jobError;
  try {
    final RcloneCommand child;
    try {
      child = await host.startCommand(words, workingDirectory: cwd);
    } on RcloneException catch (e) {
      // Why the engine may not run it, in Airclone's own words.
      if (!spawned.isCompleted) spawned.complete(null);
      throw AssistantError(AssistantCode.consoleRefused, e.message);
    } catch (_) {
      if (!spawned.isCompleted) spawned.complete(null);
      throw const AssistantError(
        AssistantCode.consoleRefused,
        'Airclone could not start rclone.',
      );
    }
    process = child;
    if (!spawned.isCompleted) spawned.complete(child);
    void endIt() {
      if (killedByStop) return;
      killedByStop = true;
      unawaited(child.stop());
    }

    unawaited(stop.whenStopped.then((_) => endIt()));
    if (stopRequested || stop.stopped) endIt();
    var outputFailed = false;
    void outputEnded() {
      if (outputFailed) return;
      outputFailed = true;
      unawaited(child.stop());
    }

    final outDone = _pumpStdout(
      child.stdout,
      stop.output,
    ).catchError((Object _) => outputEnded());
    final errDone = _pumpStderr(
      child.stderr,
      stop.output,
    ).catchError((Object _) => outputEnded());
    final code = await child.exitCode;
    await Future.wait([outDone, errDone]);
    if (stop.stopped) {
      status = JobStatus.canceled;
      jobError = stop.why!.wire;
      throw AssistantError(stop.why!);
    }
    if (stopRequested) {
      status = JobStatus.canceled;
      jobError = AssistantCode.cancelled.wire;
      throw const AssistantError(AssistantCode.cancelled);
    }
    if (killedByStop || outputFailed) {
      status = JobStatus.canceled;
      jobError = AssistantCode.cancelled.wire;
      throw const AssistantError(AssistantCode.cancelled);
    }
    status = code == 0 ? JobStatus.success : JobStatus.failed;
    if (code != 0) jobError = 'exit code $code';
    return Answer({'exitCode': code}, note: 'exit $code', partly: code != 0);
  } finally {
    runs.remove(kill);
    jobs.finish(jobId, status, error: jobError);
  }
}

Future<void> _emit(OutputSink? sink, String stream, List<int> bytes) async {
  final out = sink;
  if (out == null || bytes.isEmpty) return;
  for (var i = 0; i < bytes.length; i += BridgeLimits.maxOutputBytes) {
    final end = min(i + BridgeLimits.maxOutputBytes, bytes.length);
    await out(stream, bytes.sublist(i, end));
  }
}

Future<void> _pumpStdout(Stream<List<int>> stream, OutputSink? sink) async {
  await for (final chunk in stream) {
    if (chunk.isNotEmpty) await _emit(sink, 'out', chunk);
  }
}

Future<void> _pumpStderr(Stream<List<int>> stream, OutputSink? sink) async {
  var buffer = '';
  const decoder = Utf8Decoder(allowMalformed: true);
  await for (final chunk in stream.transform(decoder)) {
    buffer += chunk;
    while (true) {
      final at = buffer.indexOf('\n');
      if (at < 0) break;
      final line = buffer.substring(0, at + 1);
      buffer = buffer.substring(at + 1);
      await _emit(sink, 'err', utf8.encode(redactOutputLine(line)));
    }
  }
  if (buffer.isNotEmpty) {
    await _emit(sink, 'err', utf8.encode(redactOutputLine(buffer)));
  }
}

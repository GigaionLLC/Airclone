/// The commands about what the window of Airclone has: its transfers, and its
/// tabs.
library;

import '../rclone/models/job.dart';
import '../rclone/models/remote.dart';
import '../state/entry_details.dart';
import '../state/places.dart';
import 'errors.dart';
import 'gate.dart';
import 'look_actions.dart';

/// What the core needs of the app around it.
abstract class AppWindow {
  List<Job> get transfers;
  Future<void> stopTransfer(int id);

  /// Shows [folder] of [place] in a tab, with [file] selected, and brings the
  /// window up.
  Future<void> show(SavedPlace place, String folder, {String? file});

  /// Something on [remote] has another name now, or is new: what is on screen of
  /// it is out of date.
  void changed(Remote remote);
}

Future<Answer> openInAirclone(AllowedCall call, AppWindow window) async {
  final at = call.target!;
  if (await call.isOwnFile(at)) {
    throw const AssistantError(AssistantCode.notFound);
  }
  final found = await detailsOf(call.client, at.fs, at.path);
  if (found == null) throw const AssistantError(AssistantCode.notFound);
  if (found.entry.isDir) {
    await window.show(at.place, at.path);
  } else {
    // A file is never opened, only shown where it is.
    final slash = at.path.lastIndexOf('/');
    await window.show(
      at.place,
      slash < 0 ? '' : at.path.substring(0, slash),
      file: at.path.substring(slash + 1),
    );
  }
  return const Answer({'shown': true}, count: 1);
}

/// [started] are the jobs that assistants have started: an assistant is told of
/// no other. None is told what the files are, or what the engine said.
Future<Answer> transfers(
  AllowedCall call,
  AppWindow window,
  Set<int> started, [
  Set<int> dryRunJobs = const {},
]) async {
  final mine = [
    for (final j in window.transfers.reversed)
      if (call.caller.cli || started.contains(j.id)) j,
  ];
  // Counted from 1 out there, from 0 in here.
  final asked = call.args['jobId'] as int?;
  if (call.args['action'] == 'list') {
    if (asked != null) throw const AssistantError(AssistantCode.badRequest);
    final rows = fittingRows([
      for (final j in mine)
        {
          'jobId': j.id + 1,
          'type': j.type.name,
          'state': j.status.name,
          'bytes': j.bytes,
          'total': j.total,
          'speed': j.speedBps.round(),
          'error': j.status == JobStatus.failed
              ? AssistantCode.engine.text
              : null,
          if (dryRunJobs.contains(j.id)) 'dryRun': true,
          if (dryRunJobs.contains(j.id)) 'note': kDryRunOnlyNote,
        },
    ]);
    return Answer(
      {'transfers': rows},
      truncated: rows.length < mine.length,
      count: rows.length,
    );
  }

  if (asked == null) throw const AssistantError(AssistantCode.badRequest);
  // A connection that is for looking only stops nothing.
  if (call.caller.only != null) {
    throw const AssistantError(AssistantCode.notAllowedPermission);
  }
  final job = mine.where((j) => j.id == asked - 1).firstOrNull;
  if (job == null) throw const AssistantError(AssistantCode.notFound);
  if (job.isActive) await window.stopTransfer(job.id);
  // It can have been done by then.
  final now = window.transfers.where((j) => j.id == job.id).firstOrNull;
  return Answer({
    'stopped': job.isActive && now?.status != JobStatus.success,
  }, count: 1);
}

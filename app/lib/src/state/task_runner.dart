import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../rclone/models/job.dart';
import 'engine_controller.dart';
import 'file_times.dart';
import 'jobs_controller.dart';
import 'paste_flow.dart' show Reader;
import 'scheduler_controller.dart';
import 'task_kind.dart';
import 'task_run_gate.dart';
import 'tasks_controller.dart';
import 'transfer_options.dart';
import 'transfer_service.dart';

/// What [task] runs with when somebody starts it, whatever is saved: a backup
/// only copies and keeps what it replaces, and a Sync has a limit for deleting.
TransferOptions optionsToRun(TransferTask task) =>
    task.kind == TaskKind.transfer
    ? withScheduledDeleteCap(task.options)
    : backupOptions(task.options);

/// Said instead of running a two-way task whose listings the engine no longer
/// reads, see [needsFirstSyncAgain].
const String kNeedsFirstSyncAgain =
    'Not run: since an update of Airclone this two-way task needs its first '
    'sync again. Open Airclone and start it from the tasks list.';

/// Starts [task], which the caller has claimed in the [TaskRunGate], and returns
/// its job. The claim follows that job from here, or ends when this throws. How
/// it went gets into the history of the task; after that comes [ended].
///
/// [read] has to outlive the widget that starts it.
Future<int> startClaimedTask(
  Reader read,
  TransferTask task,
  TransferOptions options, {
  bool forceResync = false,
  void Function(Job job)? ended,
  Future<bool> Function()? mayStart,
}) async {
  final gate = read(taskRunGateProvider.notifier);
  final tasks = read(tasksProvider.notifier);
  final int jobId;
  try {
    if (task.schedule != null) {
      // Or the next tick runs what was due a second time. The task as it is now,
      // as its history can have grown.
      final now =
          read(tasksProvider).where((t) => t.id == task.id).firstOrNull ?? task;
      tasks.update(now.copyWith(lastRun: DateTime.now()));
    }
    jobId = await read(transferServiceProvider).transferAdvancedRaw(
      srcFs: task.srcFs,
      dstFs: task.dstFs,
      srcLabel: task.srcLabel,
      dstLabel: task.dstLabel,
      options: options,
      forceResync: forceResync,
      mayStart: mayStart,
    );
  } catch (_) {
    gate.release(task.id);
    rethrow;
  }
  gate.attach(task.id, jobId);
  unawaited(
    recordRunOutcome(
      readClient: () => read(engineControllerProvider).client,
      tasks: tasks,
      readJobs: () => read(jobsControllerProvider),
      taskId: task.id,
      jobId: jobId,
      over: read(jobsControllerProvider.notifier).endOf(jobId),
      stopJob: (id) => read(jobsControllerProvider.notifier).stop(id),
    ).then((job) {
      if (job != null) ended?.call(job);
    }),
  );
  return jobId;
}

/// The run that makes the two-way baseline of [task], which the caller has
/// claimed. Only its own success marks the baseline made, and never that of a
/// dry run: a wrong "made" is worse than another resync.
///
/// Watched through [app], as the run outlives the dialog it was started from.
///
/// A first sync that is made again, because the times of files mean something
/// else now, keeps every file that it replaces, on both sides.
Future<void> startBaselineRun(
  ProviderContainer app,
  TransferTask task, {
  required String resyncMode,
  required bool dryRun,
}) async {
  final times = app.read(fileTimesProvider);
  final again = needsFirstSyncAgain(
    task.options,
    task.srcFs,
    task.dstFs,
    times,
  );
  final client = app.read(engineControllerProvider).client;
  final contents =
      client != null &&
      sizeMayBeAll(task.srcFs, task.dstFs, times) &&
      await haveCommonHash(client, task.srcFs, task.dstFs);
  final jobId = await startClaimedTask(
    app.read,
    task,
    task.options.copyWith(
      comparesContents: contents,
      resyncMode: resyncMode,
      dryRun: dryRun,
      keepsReplacedIn: again ? keptFolderName(DateTime.now()) : null,
    ),
    forceResync: true,
  );
  if (!dryRun) {
    _markBaselineOnSuccess(
      app,
      task,
      jobId,
      hasTimes: times == FileTimes.kept,
      contents: contents,
      again: again,
    );
  }
}

void _markBaselineOnSuccess(
  ProviderContainer app,
  TransferTask task,
  int jobId, {
  required bool hasTimes,
  required bool contents,
  required bool again,
}) {
  final jobs = app.read(jobsControllerProvider.notifier);
  ProviderSubscription<List<Job>>? watch;
  var over = false;
  void stop() {
    over = true;
    watch?.close();
  }

  void look() {
    if (over) return;
    // As it is now: listeners of a long list are told late.
    final job = jobs.jobOf(jobId);
    // Gone, or reset by a Retry.
    if (job == null || job.attempts != 1) return stop();
    switch (job.status) {
      case JobStatus.success:
        final now = app
            .read(tasksProvider)
            .where((t) => t.id == task.id)
            .firstOrNull;
        // The task may have been deleted, or given other folders, meanwhile.
        if (now != null && now.srcFs == task.srcFs && now.dstFs == task.dstFs) {
          app
              .read(tasksProvider.notifier)
              .update(
                now.copyWith(
                  options: now.options.copyWith(
                    baselineEstablished: true,
                    baselineHasTimes: hasTimes,
                    comparesContents: contents,
                    leavesOutKept: again ? true : null,
                  ),
                ),
              );
        }
        stop();
      case JobStatus.failed:
        stop();
      case JobStatus.canceled:
        // A Stop that came too late: the row is then corrected to success.
        unawaited(jobs.lookedInto(jobId).then((_) => stop()));
      case JobStatus.queued || JobStatus.running:
        break;
    }
  }

  watch = app.listen(jobsControllerProvider, (_, _) => look());
  if (over) watch.close();
  look();
}

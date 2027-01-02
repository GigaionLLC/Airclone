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
  Future<void> Function(String folder)? keeping,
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
      keeping: keeping,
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
/// Whether [task] was made before two-way runs compared contents, on a phone
/// that does not allow file times to be set: it compares sizes and nothing
/// else.
bool comparesSizeOnly(TransferTask task, FileTimes? times) =>
    task.options.mode == TransferMode.bisync &&
    task.options.baselineEstablished &&
    !task.options.comparesContents &&
    sizeMayBeAll(task.srcFs, task.dstFs, times);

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
      // Also when an old task is made anew to compare more than sizes: a
      // newer time can be that of an old copy there too.
      keepsReplaced: again || comparesSizeOnly(task, times),
    ),
    forceResync: true,
    // Left out from now on, however this attempt ends.
    keeping: (folder) async {
      final now = app
          .read(tasksProvider)
          .where((t) => t.id == task.id)
          .firstOrNull;
      if (now == null) return;
      final saved = await app
          .read(tasksProvider.notifier)
          .updateSaved(
            now.copyWith(
              options: now.options.copyWith(
                keptFolders: [...now.options.keptFolders, folder],
              ),
            ),
          );
      if (!saved) throw StateError('the saved tasks could not be written');
    },
  );
  if (!dryRun) {
    _markBaselineOnSuccess(
      app,
      task,
      jobId,
      hasTimes: times == FileTimes.kept,
      contents: contents,
    );
  }
}

/// Marks the baseline made when the run succeeds, in its first attempt or in a
/// Retry of the same row. A Retry also gets its own line in the history.
void _markBaselineOnSuccess(
  ProviderContainer app,
  TransferTask task,
  int jobId, {
  required bool hasTimes,
  required bool contents,
}) {
  final jobs = app.read(jobsControllerProvider.notifier);
  ProviderSubscription<List<Job>>? watch;
  var over = false;
  var written = 1;
  // The attempt that the user stopped, and that nothing is left to correct.
  int? stopped;
  void stop() {
    over = true;
    watch?.close();
  }

  void look() {
    if (over) return;
    // As it is now: listeners of a long list are told late.
    final job = jobs.jobOf(jobId);
    if (job == null) return stop();
    if (!job.isFinished) return;
    final now = app
        .read(tasksProvider)
        .where((t) => t.id == task.id)
        .firstOrNull;
    // The task may have been deleted, or given other folders, meanwhile.
    if (now == null || now.srcFs != task.srcFs || now.dstFs != task.dstFs) {
      return stop();
    }
    final ok = job.status == JobStatus.success && job.attempts != stopped;
    if (job.status == JobStatus.canceled) {
      final attempt = job.attempts;
      // A Stop that came too late: the row is then corrected to success.
      unawaited(
        jobs.lookedInto(jobId).then((_) {
          if (jobs.jobOf(jobId)?.status == JobStatus.canceled) {
            stopped = attempt;
          }
        }),
      );
    }
    // The first attempt is written by [recordRunOutcome].
    if (job.attempts > written) {
      written = job.attempts;
      unawaited(
        app
            .read(tasksProvider.notifier)
            .recordRun(
              task.id,
              TaskRunRecord(
                at: DateTime.now(),
                ok: ok,
                error: job.error,
                notice: job.notice,
                duration: Duration.zero,
              ),
            ),
      );
    }
    if (!ok) return;
    final latest = app.read(tasksProvider).firstWhere((t) => t.id == task.id);
    app
        .read(tasksProvider.notifier)
        .update(
          latest.copyWith(
            options: latest.options.copyWith(
              baselineEstablished: true,
              baselineHasTimes: hasTimes,
              comparesContents: contents,
            ),
          ),
        );
    stop();
  }

  watch = app.listen(jobsControllerProvider, (_, _) => look());
  if (over) watch.close();
  look();
}

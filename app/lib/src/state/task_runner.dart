import 'dart:async';

import '../rclone/models/job.dart';
import 'engine_controller.dart';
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

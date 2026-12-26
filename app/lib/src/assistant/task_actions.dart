/// The commands about saved tasks. An assistant is told only of those whose both
/// ends are in places where it may run them, and of no other that there is one.
library;

import 'dart:async';

import 'package:airclone_rc/airclone_rc.dart';

import '../rclone/models/job.dart';
import '../state/engine_controller.dart';
import '../state/file_ops.dart';
import '../state/jobs_controller.dart';
import '../state/name_conflict.dart';
import '../state/paste_flow.dart' show Reader;
import '../state/places.dart';
import '../state/sync_preview.dart';
import '../state/task_run_gate.dart';
import '../state/task_runner.dart';
import '../state/tasks_controller.dart';
import '../state/transfer_options.dart';
import '../ui/format.dart';
import 'approval.dart';
import 'change_actions.dart';
import 'errors.dart';
import 'gate.dart';
import 'look_actions.dart';
import 'place_path.dart';
import 'settings.dart';

typedef _End = ({SavedPlace place, String rel});
typedef _Open = ({TransferTask task, _End src, _End dst});

AssistantError _refused(String text) =>
    AssistantError(AssistantCode.badRequest, text);

/// The place that [fs] is in, or null when the caller may run no tasks there.
_End? _endOf(AllowedCall call, String fs) {
  final at = placeOf(fs);
  for (final (place, allow) in call.places) {
    if (!allow.contains(Permission.tasks)) continue;
    final top = placeOf(place.remote.fs, place.root);
    if (at.length < top.length) continue;
    if ([for (final (i, part) in top.indexed) at[i] == part].contains(false)) {
      continue;
    }
    final rel = at.skip(top.length).join('/');
    if (isPlainPath(rel)) return (place: place, rel: rel);
  }
  return null;
}

Future<List<_Open>> _tasksOf(AllowedCall call, Reader read) async {
  await read(tasksProvider.notifier).ready;
  return [
    for (final t in read(tasksProvider))
      if ((_endOf(call, t.srcFs), _endOf(call, t.dstFs)) case (
        final src?,
        final dst?,
      ))
        (task: t, src: src, dst: dst),
  ];
}

String _written(_End end) =>
    end.rel.isEmpty ? end.place.label : '${end.place.label}: ${end.rel}';

Future<Answer> listTasks(AllowedCall call, Reader read) async {
  if (call.args.containsKey('taskId')) {
    throw const AssistantError(AssistantCode.badRequest);
  }
  final all = await _tasksOf(call, read);
  final rows = fittingRows([
    for (final (:task, :src, :dst) in all)
      {
        'id': task.id,
        'name': task.name,
        'src': _written(src),
        'dst': _written(dst),
        'mode': optionsToRun(task).mode.name,
        'schedule': task.schedule?.describe() ?? '',
        'lastRun': (task.history.firstOrNull?.at ?? task.lastRun)
            ?.toUtc()
            .toIso8601String(),
      },
  ]);
  return Answer(
    {'tasks': rows},
    truncated: rows.length < all.length,
    count: rows.length,
  );
}

/// What a run would do, as far as somebody has to know it before.
typedef _Effect = ({
  /// In the target, from its top.
  List<String> deleted,
  List<String> replaced,

  /// The other files that would be sent.
  List<String> sent,

  /// Of a two-way sync only the numbers are known.
  ({int deleted, int sent})? both,
});

Future<Found> runTask(
  AllowedCall call,
  CallStop stop,
  Reader read, {
  required void Function(Caller caller, int job) started,
  required void Function(AllowedCall call, Job job) ended,
  void Function(int job)? dryStarted,
}) async {
  final id = call.args['taskId'];
  if (id == null) throw const AssistantError(AssistantCode.badRequest);
  final open = (await _tasksOf(
    call,
    read,
  )).where((t) => t.task.id == id).firstOrNull;
  if (open == null) {
    // The same for one that there is and one that there is not.
    throw const AssistantError(
      AssistantCode.notFound,
      'There is no such task among those that you may run.',
    );
  }
  final (:task, :src, :dst) = open;
  call.trace
    ..place = src.place.label
    ..path = src.rel
    ..toPlace = dst.place.label
    ..toPath = dst.rel;
  const busy = AssistantError(
    AssistantCode.busy,
    'This task is running already.',
  );
  if (read(taskRunGateProvider.notifier).isRunning(task.id)) throw busy;

  final source = await call.resolve(src.place, src.rel);
  final (folder, missing) = await _targetOf(call, dst);
  var options = optionsToRun(task);
  final mode = options.mode;
  if (mode == TransferMode.bisync && !options.baselineEstablished) {
    throw _refused(
      'The first run of this task decides which side wins. The user has to '
      'start it in Airclone.',
    );
  }
  // Read anew each time: from an empty folder a Sync deletes everything.
  final empty = await read(fileOpsProvider).isRootEmpty(task.srcFs);
  if (empty == null) throw const AssistantError(AssistantCode.notFound);
  if (empty && mode == TransferMode.sync) throw _nothingThere;

  String fullPath(SavedPlace place, String rel) => rel.isEmpty
      ? place.root
      : place.root.isEmpty
      ? rel
      : '${place.root}/$rel';
  final changed = <ChangeTarget>[
    if (mode == TransferMode.move || mode == TransferMode.bisync)
      (place: src.place, path: fullPath(src.place, src.rel)),
    (place: dst.place, path: fullPath(dst.place, dst.rel)),
  ];
  final dryNow = await call.wouldBeDry(changed);
  if (call.recheck && dryNow) {
    throw const AssistantError(AssistantCode.dryRunOnly);
  }
  final forcedDry = dryNow;
  if (forcedDry) options = options.copyWith(dryRun: true);

  final deletes = mode != TransferMode.copy;
  final replaces =
      !leavesExisting(options) && !options.keepReplaced && !options.immutable;
  final shared = !options.dryRun && await call.othersSee(folder, missing);
  Question? question;
  if (!options.dryRun && (deletes || replaces || shared)) {
    final effect = mode == TransferMode.bisync
        ? await _tryOutBothWays(call.client, stop, task, options)
        : await _tryOut(read, stop, task, options);
    if (deletes || shared || effect.replaced.isNotEmpty) {
      question = _question(call, open, options, effect, shared: shared);
    } else {
      // Nothing is in the way now, and what comes until then stays.
      options = options.copyWith(skipExisting: true);
    }
  }

  int? jobNumber;
  var beforeJobs = const <int>{};
  Future<bool> still() async {
    try {
      final now = await call.again();
      if (!options.dryRun) {
        final dryNow = await now.wouldBeDry(changed);
        if (dryNow) {
          _stopForDryRunOnly(read, beforeJobs, jobNumber);
          return false;
        }
      }
      final same = (await _tasksOf(now, read)).any(
        (t) =>
            t.task.id == id &&
            t.task.srcFs == task.srcFs &&
            t.task.dstFs == task.dstFs,
      );
      if (!same) return false;
      final (target, gone) = await _targetOf(now, dst);
      return (await now.resolve(src.place, src.rel)).onDisk == source.onDisk &&
          target.onDisk == folder.onDisk &&
          (shared || options.dryRun || !await now.othersSee(target, gone));
    } on AssistantError catch (e) {
      if (e.code == AssistantCode.dryRunOnly) {
        _stopForDryRunOnly(read, beforeJobs, jobNumber);
        return false;
      }
      rethrow;
    }
  }

  return Found(question: question, () async {
    if (!identical(read(engineControllerProvider).client, call.client)) {
      throw const AssistantError(AssistantCode.engineDown);
    }
    final gate = read(taskRunGateProvider.notifier);
    if (await gate.tryClaim(task.id) != TaskClaim.claimed) throw busy;
    beforeJobs = {for (final j in read(jobsControllerProvider)) j.id};
    final job = await startClaimedTask(
      read,
      task,
      options,
      mayStart: () => orNot(still),
      ended: (id) {
        final job = read(
          jobsControllerProvider,
        ).where((j) => j.id == id).firstOrNull;
        if (job != null) ended(call, job);
      },
    );
    jobNumber = job;
    started(call.caller, job);
    if (forcedDry) dryStarted?.call(job);
    return Answer(
      {
        'jobId': job + 1,
        'status': JobStatus.queued.name,
        if (forcedDry) 'dryRun': true,
        if (forcedDry) 'note': kDryRunOnlyNote,
      },
      count: 1,
      note: forcedDry
          ? kDryRunOnlyNote
          : 'task “${task.name}”, job ${job + 1}',
      dryRun: options.dryRun,
    );
  });
}

void _stopForDryRunOnly(Reader read, Set<int> before, int? jobNumber) {
  final jobs = read(jobsControllerProvider);
  final id =
      jobNumber ??
      jobs
          .where((j) => j.isActive && !before.contains(j.id))
          .lastOrNull
          ?.id;
  if (id == null) return;
  read(
    jobsControllerProvider.notifier,
  ).markDone(id, JobStatus.failed, error: kDryRunOnlyStopped);
}

const _nothingThere = AssistantError(
  AssistantCode.badRequest,
  'The source has no files or could not be read. A Sync would delete everything '
  'in the target, so it was not started.',
);

/// The folder that the task writes to. When it is not there yet, the last one on
/// the way that is, and the name of the first one that is not.
Future<(ResolvedPath, String?)> _targetOf(AllowedCall call, _End dst) async {
  var rel = dst.rel;
  String? missing;
  while (true) {
    try {
      return (await call.resolve(dst.place, rel), missing);
    } on AssistantError catch (e) {
      if (e.code != AssistantCode.notFound || rel.isEmpty) rethrow;
      final slash = rel.lastIndexOf('/');
      missing = rel.substring(slash + 1);
      rel = slash < 0 ? '' : rel.substring(0, slash);
    }
  }
}

/// The comparison that the app shows before a Sync.
Future<_Effect> _tryOut(
  Reader read,
  CallStop stop,
  TransferTask task,
  TransferOptions options,
) async {
  final job = CompareJob();
  unawaited(stop.whenStopped.then((_) => job.cancel()));
  final found = await read(fileOpsProvider).compare(
    task.srcFs,
    task.dstFs,
    config: previewConfig(options),
    filter: filterBlock(options),
    job: job,
  );
  if (stop.stopped) throw AssistantError(stop.why!);
  if (found == null) throw const AssistantError(AssistantCode.engineDown);
  // Of a source that is not there it says that all of the target is too much.
  if (found.error.isNotEmpty ||
      !found.success &&
          !RegExp(r'^\d+ differences found$').hasMatch(found.status)) {
    throw const AssistantError(
      AssistantCode.engine,
      'Not all files could be compared, so the task was not started.',
    );
  }
  final preview = previewFrom(found, options);
  if (options.mode == TransferMode.sync &&
      found.match.isEmpty &&
      found.differ.isEmpty &&
      found.missingOnDst.isEmpty) {
    throw _nothingThere;
  }
  if (preview.wouldAbortOnMaxDelete) {
    throw _refused(
      'This would delete ${groupedNumber(preview.wouldDelete.length)} files, '
      'and the limit of the task is ${groupedNumber(options.maxDeleteFiles!)}. '
      'It was not started.',
    );
  }
  final leaves = leavesExisting(options);
  return (
    deleted: preview.wouldDelete,
    replaced: leaves || options.immutable
        ? const <String>[]
        : preview.wouldOverwrite,
    sent: [
      ...preview.wouldCreate,
      // A move sends what is the same too, and deletes it at the source.
      if (options.mode == TransferMode.move && !leaves) ...found.match,
    ],
    both: null,
  );
}

/// The app has no comparison for both ways, so here the engine tries it out.
Future<_Effect> _tryOutBothWays(
  RcloneClient client,
  CallStop stop,
  TransferTask task,
  TransferOptions options,
) async {
  final api = RcApi(client);
  final group = 'assistant-${identityHashCode(stop)}-${_tried++}';
  final params = buildRcCall(
    options.copyWith(dryRun: true),
    task.srcFs,
    task.dstFs,
  ).params;
  final job = (await api.sync.bisync(
    path1: task.srcFs,
    path2: task.dstFs,
    extra: params,
    options: RcOptions(async: true, group: group),
  )).id;
  while (true) {
    if (stop.stopped) {
      unawaited(api.job.stop(job).then((_) {}, onError: (_) {}));
      throw AssistantError(stop.why!);
    }
    final now = await api.job.status(job);
    if (now['finished'] == true) {
      if (now['success'] == true) break;
      throw const AssistantError(
        AssistantCode.engine,
        'Trying the task out did not work, so it was not started.',
      );
    }
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }
  final stats = await api.core.stats(group: group);
  int number(String key) => (stats[key] as num?)?.toInt() ?? 0;
  return (
    deleted: const <String>[],
    replaced: const <String>[],
    sent: const <String>[],
    both: (deleted: number('deletes'), sent: number('transfers')),
  );
}

var _tried = 0;

String _files(int n) => '${groupedNumber(n)} ${n == 1 ? 'file' : 'files'}';

Question _question(
  AllowedCall call,
  _Open open,
  TransferOptions options,
  _Effect effect, {
  required bool shared,
}) {
  final (:task, :src, :dst) = open;
  final (:deleted, :replaced, :sent, :both) = effect;
  final moves = options.mode == TransferMode.move;
  String inTarget(String path) => join(dst.rel, path);
  final lost = deleted.length + replaced.length + (both?.deleted ?? 0);
  return Question(
    caller: call.caller,
    title:
        'Run the task “${task.name}” (${switch (options.mode) {
          TransferMode.copy => 'copy',
          TransferMode.move => 'move',
          TransferMode.sync => 'sync, one way',
          TransferMode.bisync => 'sync, both ways',
        }})?',
    place: _written(dst),
    from: _written(src),
    paths: lost > 0 && both == null
        ? [...deleted.map(inTarget), ...replaced.map(inTarget)]
        : [dst.rel.isEmpty ? dst.place.label : dst.rel],
    about: [
      if (lost > 0 && both == null) ...[
        for (final _ in deleted) 'Is deleted.',
        for (final _ in replaced) 'Is replaced.',
      ],
    ],
    total: both != null
        ? 'Tried out: deletes ${_files(both.deleted)} and copies '
              '${_files(both.sent)}, both sides together.'
        : [
            'Tried out: deletes ${_files(deleted.length)} in the target',
            'replaces ${_files(replaced.length)}',
            '${moves ? 'moves' : 'copies'} ${_files(sent.length)}.',
          ].join(', '),
    warning: [
      if (moves) 'What is moved is no longer in the source.',
      if (lost > 0)
        options.keepReplaced
            ? 'What is replaced or deleted is kept under another name.'
            : 'What is replaced or deleted does not go to a trash.',
      if (shared) 'The target is, or has in it, a place that others can see.',
    ].join(' '),
    stamps: [
      task.srcFs,
      task.dstFs,
      options.toJson(),
      deleted.length,
      both == null ? null : [both.deleted, both.sent],
      if (moves) sent,
    ],
  );
}

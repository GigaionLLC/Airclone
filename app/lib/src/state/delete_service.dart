import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../rclone/models/job.dart';
import '../rclone/models/remote.dart';
import 'file_ops.dart';
import 'jobs_controller.dart';
import 'recycle_bin.dart';
import 'tree_state.dart' show parentOf;

/// One entry to delete and the folder it lives in.
typedef DeleteItem = ({String parentPath, RcloneFile file});

/// [items] minus anything inside a folder that is itself being deleted. The
/// tree can select both, and the folder takes its contents with it - deleting
/// them again would only report failures for files that are rightly gone.
List<DeleteItem> withoutNested(List<DeleteItem> items) {
  final folders = {
    for (final i in items)
      if (i.file.isDir) join(i.parentPath, i.file.name),
  };
  bool nested(String parent) {
    for (var p = parent; p.isNotEmpty; p = parentOf(p)) {
      if (folders.contains(p)) return true;
    }
    return false;
  }

  return [
    for (final i in items)
      if (!nested(i.parentPath)) i,
  ];
}

/// What became of the entries of one delete, by name.
@immutable
class DeleteReport {
  const DeleteReport({
    required this.total,
    this.failed = const [],
    this.firstError,
    this.stopped = false,
    this.partly,
    this.untouched = const [],
    this.binned = 0,
    this.refused = const [],
    this.whyRefused,
  });

  final int total;

  /// Could not be deleted; the first of them because of [firstError].
  final List<String> failed;
  final Object? firstError;

  /// Whether the user stopped it.
  final bool stopped;

  /// The folder it was stopped in, which may have lost a part of its contents.
  final String? partly;

  /// Not begun when it was stopped.
  final List<String> untouched;

  /// How many of the deleted ones are in the bin.
  final int binned;

  /// Still there, because the bin did not take them; the first of them because
  /// of [whyRefused]. They can still be deleted for good, after a question.
  final List<DeleteItem> refused;
  final String? whyRefused;

  /// How many are still there.
  int get left =>
      failed.length +
      (partly == null ? 0 : 1) +
      untouched.length +
      refused.length;
  int get deleted => total - left;

  /// This one, and then [next] for those that were [refused] here.
  DeleteReport followedBy(DeleteReport next) => DeleteReport(
    total: total,
    failed: [...failed, ...next.failed],
    firstError: firstError ?? next.firstError,
    stopped: stopped || next.stopped,
    partly: partly ?? next.partly,
    untouched: [...untouched, ...next.untouched],
    binned: binned + next.binned,
    refused: next.refused,
    whyRefused: next.whyRefused,
  );
}

/// What is to happen to the entries of one delete, found out before anything is
/// done.
@immutable
class DeletePlan {
  const DeletePlan({
    this.binName,
    this.toBin = const [],
    this.forGood = const [],
    this.why,
    this.never = const [],
    this.whyNever,
  });

  /// What the user calls the bin, such as `Trash`. Null when none is used.
  final String? binName;
  final List<DeleteItem> toBin;

  /// Only after a question.
  final List<DeleteItem> forGood;

  /// Why the first of [forGood] does not go to the bin, as a sentence. Null when
  /// that needs no explaining.
  final String? why;

  /// Must not be deleted; the first of them because of [whyNever].
  final List<DeleteItem> never;
  final String? whyNever;
}

/// Deletes several things as one job, with a count and a Stop.
class DeleteService {
  DeleteService(this._ref);
  final Ref _ref;

  /// On their way to the bin. That asks nothing, so a second press of the key
  /// can come before the first one is done.
  final _going = <String>{};
  static String _key(Remote remote, DeleteItem i) =>
      '${remote.fs}|${join(i.parentPath, i.file.name)}';

  /// What would become of [items]. They go to the bin of the system when they
  /// are on a disk of this computer and it takes them, unless [forGood].
  Future<DeletePlan> plan(
    Remote remote,
    List<DeleteItem> items, {
    bool forGood = false,
  }) async {
    if (!usesBin(remote)) return DeletePlan(forGood: items);
    final bin = _ref.read(recycleBinProvider);
    if (bin is NoBin) return DeletePlan(forGood: items);
    final todo = [
      for (final i in items)
        if (!_going.contains(_key(remote, i))) i,
    ];
    if (todo.isEmpty) return const DeletePlan();
    var checks = const <BinCheck>[];
    String? name;
    try {
      checks = await bin.check(remote.fs, [
        for (final i in todo)
          (path: join(i.parentPath, i.file.name), isDir: i.file.isDir),
      ]);
      name = forGood
          ? null
          : await bin.nameFor(remote.fs, todo.first.parentPath);
    } catch (_) {
      // Nobody knows if there is a bin, so there is none.
    }
    final toBin = <DeleteItem>[];
    final rest = <DeleteItem>[];
    final never = <DeleteItem>[];
    String? why;
    String? whyNever;
    for (final (at, i) in todo.indexed) {
      final check = at < checks.length ? checks[at] : const BinCheck.no();
      switch (check.verdict) {
        case BinVerdict.never:
          never.add(i);
          whyNever ??= check.why;
        case BinVerdict.yes when !forGood:
          toBin.add(i);
        case _:
          if (!forGood && rest.isEmpty) why = check.why;
          rest.add(i);
      }
    }
    return DeletePlan(
      binName: toBin.isEmpty ? null : name ?? 'bin',
      toBin: toBin,
      forGood: rest,
      why: why,
      never: never,
      whyNever: whyNever,
    );
  }

  /// Moves [toBin] to the bin and then deletes [items] for good, both from
  /// [remote] and one after the other. One that cannot be deleted never stops
  /// the rest, and one that the bin does not take is left alone and named in the
  /// report. [explain] puts the outcome in words for the job, or returns null
  /// when there is nothing to say.
  ///
  /// A single file is no job: it is over before that could be seen.
  Future<DeleteReport> deleteAll(
    Remote remote,
    List<DeleteItem> items, {
    List<DeleteItem> toBin = const [],
    required String? Function(DeleteReport) explain,
  }) async {
    final keys = {for (final i in toBin) _key(remote, i)};
    _going.addAll(keys);
    try {
      return await _deleteAll(remote, items, toBin, explain);
    } finally {
      _going.removeAll(keys);
    }
  }

  Future<DeleteReport> _deleteAll(
    Remote remote,
    List<DeleteItem> forGood,
    List<DeleteItem> toBin,
    String? Function(DeleteReport) explain,
  ) async {
    final bin = _ref.read(recycleBinProvider);
    final items = [...toBin, ...forGood];
    final ops = _ref.read(fileOpsProvider);
    final jobs = items.length > 1 || forGood.any((i) => i.file.isDir)
        ? _ref.read(jobsControllerProvider.notifier)
        : null;
    CompareJob? running;
    var stop = false;
    final job = jobs?.add(
      type: JobType.delete,
      source: _label(remote, items),
      dest: '',
      total: items.length,
    );
    if (job != null) {
      // The loop below ends the job, once it knows what is gone.
      jobs!.registerCancel(job.id, () async {
        stop = true;
        await running?.cancel();
      });
    }
    final failed = <String>[];
    Object? firstError;
    String? partly;
    final refused = <DeleteItem>[];
    String? whyRefused;
    var binned = 0;
    var at = 0;
    for (; at < items.length && !stop; at++) {
      final (:parentPath, :file) = items[at];
      running = CompareJob();
      final goesToBin = at < toBin.length;
      try {
        if (goesToBin) {
          await bin.put(remote.fs, (
            path: join(parentPath, file.name),
            isDir: file.isDir,
          ));
          binned++;
        } else {
          await ops.deleteEntry(remote, file, parentPath, job: running);
        }
      } on BinRefused catch (e) {
        refused.add(items[at]);
        whyRefused ??= e.why;
      } catch (e) {
        if (stop && file.isDir && !goesToBin) {
          partly = file.name;
        } else {
          failed.add(file.name);
          firstError ??= e;
        }
      }
      if (job != null) jobs!.update(job.id, bytes: at + 1);
    }
    final report = DeleteReport(
      total: items.length,
      failed: failed,
      firstError: firstError,
      stopped: stop && (partly != null || at < items.length),
      partly: partly,
      untouched: [for (final i in items.skip(at)) i.file.name],
      binned: binned,
      refused: refused,
      whyRefused: whyRefused,
    );
    if (job != null) {
      jobs!.markDone(
        job.id,
        report.stopped
            ? JobStatus.canceled
            : failed.isEmpty && refused.isEmpty
            ? JobStatus.success
            : JobStatus.failed,
        error: explain(report),
      );
    }
    return report;
  }

  static String _label(Remote remote, List<DeleteItem> items) {
    final one = items.length == 1;
    final parents = {for (final i in items) i.parentPath};
    final parent = parents.length == 1 ? parents.single : '';
    final what = one ? items.single.file.name : '${items.length} items';
    return '${remote.name}:${join(parent, what)}';
  }
}

final deleteServiceProvider = Provider<DeleteService>(DeleteService.new);

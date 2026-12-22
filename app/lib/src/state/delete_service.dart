import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../rclone/models/job.dart';
import '../rclone/models/remote.dart';
import 'file_ops.dart';
import 'jobs_controller.dart';

/// One entry to delete and the folder it lives in.
typedef DeleteItem = ({String parentPath, RcloneFile file});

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

  /// How many are still there.
  int get left => failed.length + (partly == null ? 0 : 1) + untouched.length;
  int get deleted => total - left;
}

/// Deletes several things as one job, with a count and a Stop.
class DeleteService {
  DeleteService(this._ref);
  final Ref _ref;

  /// Deletes [items] from [remote] one after the other. One that cannot be
  /// deleted never stops the rest. [explain] puts the outcome in words for the
  /// job, or returns null when there is nothing to say.
  ///
  /// A single file is no job: it is over before that could be seen.
  Future<DeleteReport> deleteAll(
    Remote remote,
    List<DeleteItem> items, {
    required String? Function(DeleteReport) explain,
  }) async {
    final ops = _ref.read(fileOpsProvider);
    final jobs = items.length > 1 || items.any((i) => i.file.isDir)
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
    var at = 0;
    for (; at < items.length && !stop; at++) {
      final (:parentPath, :file) = items[at];
      running = CompareJob();
      try {
        await ops.deleteEntry(remote, file, parentPath, job: running);
      } catch (e) {
        if (stop && file.isDir) {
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
    );
    if (job != null) {
      jobs!.markDone(
        job.id,
        report.stopped
            ? JobStatus.canceled
            : failed.isEmpty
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

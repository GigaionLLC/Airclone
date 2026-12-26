import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/display_name.dart';
import '../rclone/models/remote.dart';
import '../state/delete_service.dart';
import '../state/recycle_bin.dart';
import '../state/tree_state.dart';
import 'file_op_dialogs.dart';
import 'change_failure.dart';
import 'op_failure.dart';
import 'pane_drag.dart';

export '../state/delete_service.dart' show DeleteItem, DeleteReport;

/// The known listing of a folder, unfiltered, or null when there is none.
typedef FolderListing = List<RcloneFile>? Function(String folder);

/// Deletes every one of [items] from [remote]. The one delete behind the toolbar,
/// the menus, the Delete key, the previews and the phone bar.
///
/// On a disk of this computer they go to the bin of the system, without a
/// question. Whatever cannot go there is only deleted after one question that
/// says it is for good, and so is everything on a remote, on a phone, and with
/// [forGood]. See `state/recycle_bin.dart`.
///
/// An entry that cannot be deleted never stops the rest: the failures are
/// collected and named in one message, as is what a Stop left (see
/// [DeleteService]). `ran` is false when nothing was attempted
/// (nothing to delete, or the user cancelled); `failed` is how many entries are
/// still there. Re-listing is the caller's job, and is due whenever it ran.
/// [listing] is what the question's warning about shared names is based on.
/// [sayProblem] says what went wrong where a snack bar would not be seen.
Future<({bool ran, int failed})> confirmAndDelete(
  BuildContext context,
  WidgetRef ref,
  Remote remote,
  List<DeleteItem> items, {
  required FolderListing listing,
  bool forGood = false,
  Future<void> Function(String problem)? sayProblem,
}) async {
  // Taken now: the pane may be gone by the time a long delete ends.
  final messenger = ScaffoldMessenger.maybeOf(context);
  final done = await deleteAsking(
    context,
    ref.read(deleteServiceProvider),
    remote,
    items,
    listing: listing,
    forGood: forGood,
  );
  if (done == null) return (ran: false, failed: 0);
  if (done.problem != null && sayProblem != null) {
    await sayProblem(done.problem!);
  } else if (done.said case final said? when messenger?.mounted ?? false) {
    messenger!
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            displayText(said),
            maxLines: 5,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      );
  }
  return (ran: done.report != null, failed: done.report?.left ?? 0);
}

/// What came of a delete. [problem] is what went wrong, if anything; [said] is
/// all there is to say. [report] is null when nothing was attempted.
typedef DeleteDone = ({DeleteReport? report, String? said, String? problem});

/// The questions and the work of [confirmAndDelete], which leaves saying the
/// outcome to the caller. Null when the user cancelled or there was nothing to
/// delete.
Future<DeleteDone?> deleteAsking(
  BuildContext context,
  DeleteService service,
  Remote remote,
  List<DeleteItem> items, {
  required FolderListing listing,
  bool forGood = false,
}) async {
  final targets = withoutNested(items);
  if (targets.isEmpty) return null;
  Future<bool> ask(
    List<DeleteItem> which, {
    String? why,
    String? alsoBinned,
  }) async {
    if (!context.mounted) return false;
    return showDeleteConfirm(
      context,
      [for (final t in which) t.file],
      place: deletePlace(remote, which.map((t) => t.parentPath)),
      sharedNames: sharingNames(which, listing),
      why: why,
      alsoBinned: alsoBinned,
    );
  }

  final plan = usesBin(remote)
      ? await service.plan(remote, targets, forGood: forGood)
      : DeletePlan(forGood: targets);
  if (plan.never.isNotEmpty) {
    // All or nothing: the others were picked together with it by mistake.
    final problem =
        "Couldn't delete ${_names([for (final i in plan.never) i.file.name])}: "
        '${plan.whyNever ?? 'it must not be deleted.'}';
    return (report: null, said: problem, problem: problem);
  }
  final bin = plan.binName;
  final binned = plan.toBin.length;
  if (plan.forGood.isNotEmpty) {
    final ok = await ask(
      plan.forGood,
      why: plan.why,
      alsoBinned: binned == 0
          ? null
          : binned == 1
          ? '"${displayName(plan.toBin.single.file.name)}" goes to the $bin.'
          : 'The other $binned items go to the $bin.',
    );
    if (!ok) return null;
  } else if (binned == 0) {
    return null; // All of it is on its way already.
  }
  String? explain(DeleteReport r) => deleteOutcomeText(r, remote: remote);
  var report = await service.deleteAll(
    remote,
    plan.forGood,
    toBin: plan.toBin,
    explain: explain,
  );
  if (report.refused.isNotEmpty &&
      !report.stopped &&
      await ask(report.refused, why: report.whyRefused)) {
    report = report.followedBy(
      await service.deleteAll(remote, report.refused, explain: explain),
    );
  }
  final problem = explain(report);
  final said = [if (bin != null) ?binnedText(report, bin), ?problem].join(' ');
  return (report: report, said: said.isEmpty ? null : said, problem: problem);
}

/// Where things went, or null when nothing went to the [bin].
String? binnedText(DeleteReport r, String bin) => switch (r.binned) {
  0 => null,
  1 when r.total == 1 => 'Moved to $bin',
  final n => 'Moved ${n == 1 ? '1 item' : '$n items'} to $bin.',
};

/// [items] minus anything inside a folder that is itself being deleted. The
/// tree can select both, and the folder takes its contents with it - deleting
/// them again would only report failures for files that are rightly gone.
List<DeleteItem> withoutNested(List<DeleteItem> items) {
  final folders = {
    for (final i in items)
      if (i.file.isDir) joinPath(i.parentPath, i.file.name),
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

/// The entries of [items] that share their name with another entry of the same
/// kind in their folder that is staying. Google Drive allows that, and rclone
/// deletes by path, so the delete may hit the one that should stay. When all of
/// them are being deleted, it does not matter which goes first.
List<RcloneFile> sharingNames(List<DeleteItem> items, FolderListing listing) {
  // Counted per folder in one pass: a selection can be a whole big folder.
  final staying = <(String, String, bool), int>{};
  for (final folder in {for (final i in items) i.parentPath}) {
    for (final f in listing(folder) ?? const <RcloneFile>[]) {
      staying.update(
        (folder, f.name, f.isDir),
        (n) => n + 1,
        ifAbsent: () => 1,
      );
    }
  }
  for (final i in items) {
    staying.update(
      (i.parentPath, i.file.name, i.file.isDir),
      (n) => n - 1,
      ifAbsent: () => 0,
    );
  }
  return [
    for (final i in items)
      if (staying[(i.parentPath, i.file.name, i.file.isDir)]! > 0) i.file,
  ];
}

/// What to say about a delete that left something, or null when all is gone.
String? deleteOutcomeText(DeleteReport r, {Remote? remote}) {
  final failure = r.firstError == null
      ? null
      : deleteFailureText(r.failed, r.total, r.firstError!, remote: remote);
  final refused = r.refused.isEmpty
      ? null
      : 'Not deleted: ${_names([for (final i in r.refused) i.file.name])}. '
                '${r.whyRefused ?? ''}'
            .trim();
  if (!r.stopped) {
    final all = [?refused, ?failure].join(' ');
    return all.isEmpty ? null : all;
  }
  final rest = r.untouched.length;
  return [
    'Stopped: ${r.deleted} of ${r.total} deleted.',
    if (r.partly != null) '"${r.partly}" may have lost some of its contents.',
    if (rest > 0) 'Not touched: ${_names(r.untouched)}.',
    ?refused,
    ?failure,
  ].join(' ');
}

String _names(List<String> names) => names.length <= 3
    ? names.map(displayName).join(', ')
    : '${names.take(3).map(displayName).join(', ')} and ${names.length - 3} more';

/// What to say when [failed] of [total] entries of [remote] could not be deleted.
String deleteFailureText(
  List<String> failed,
  int total,
  Object error, {
  Remote? remote,
}) {
  final known = remote == null
      ? null
      : changeFailureReason(
          '$error',
          remote: remote.name,
          isLocal: remote.isLocal,
          names: failed,
        );
  final reason = known ?? failureReason(error);
  if (total == 1) return "Couldn't delete ${failed.single}: $reason";
  return "Couldn't delete ${_names(failed)} (${failed.length} of $total): $reason";
}

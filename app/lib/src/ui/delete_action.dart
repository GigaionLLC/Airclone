import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../rclone/models/remote.dart';
import '../state/delete_service.dart';
import '../state/tree_state.dart';
import 'file_op_dialogs.dart';
import 'change_failure.dart';
import 'op_failure.dart';
import 'pane_drag.dart';

export '../state/delete_service.dart' show DeleteItem;

/// The known listing of a folder, unfiltered, or null when there is none.
typedef FolderListing = List<RcloneFile>? Function(String folder);

/// Asks once, then deletes every one of [items] from [remote]. The one bulk
/// delete behind the toolbar, the menus, the Delete key and the phone bar.
///
/// An entry that cannot be deleted never stops the rest: the failures are
/// collected and named in one message, as is what a Stop left (see
/// [DeleteService]). `ran` is false when nothing was attempted
/// (nothing to delete, or the user cancelled); `failed` is how many entries are
/// still there. Re-listing is the caller's job, and is due whenever it ran.
/// [listing] is what the question's warning about shared names is based on.
Future<({bool ran, int failed})> confirmAndDelete(
  BuildContext context,
  WidgetRef ref,
  Remote remote,
  List<DeleteItem> items, {
  required FolderListing listing,
}) async {
  final targets = withoutNested(items);
  if (targets.isEmpty) return (ran: false, failed: 0);
  // Taken now: the pane may be gone by the time a long delete ends.
  final service = ref.read(deleteServiceProvider);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final ok = await showDeleteConfirm(
    context,
    [for (final t in targets) t.file],
    place: deletePlace(remote, targets.map((t) => t.parentPath)),
    sharedNames: sharingNames(targets, listing),
  );
  if (!ok) return (ran: false, failed: 0);
  final report = await service.deleteAll(
    remote,
    targets,
    explain: (r) => deleteOutcomeText(r, remote: remote),
  );
  final said = deleteOutcomeText(report, remote: remote);
  if (said != null && (messenger?.mounted ?? false)) {
    messenger!
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(said, maxLines: 5, overflow: TextOverflow.ellipsis),
        ),
      );
  }
  return (ran: true, failed: report.left);
}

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
  if (!r.stopped) return failure;
  final rest = r.untouched.length;
  return [
    'Stopped: ${r.deleted} of ${r.total} deleted.',
    if (r.partly != null) '"${r.partly}" may have lost some of its contents.',
    if (rest > 0) 'Not touched: ${_names(r.untouched)}.',
    ?failure,
  ].join(' ');
}

String _names(List<String> names) => names.length <= 3
    ? names.join(', ')
    : '${names.take(3).join(', ')} and ${names.length - 3} more';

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

import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../rclone/models/remote.dart';
import '../state/diagnostics.dart';
import '../state/file_ops.dart';
import '../state/tree_state.dart';
import 'file_op_dialogs.dart';
import 'pane_drag.dart';

/// One entry to delete and the folder it lives in.
typedef DeleteItem = ({String parentPath, RcloneFile file});

/// Asks once, then deletes every one of [items] from [remote]. The one bulk
/// delete behind the toolbar, the menus, the Delete key and the phone bar.
///
/// An entry that cannot be deleted never stops the rest: the failures are
/// collected and named in one message. `ran` is false when nothing was attempted
/// (nothing to delete, or the user cancelled); `failed` is how many entries are
/// still there. Re-listing is the caller's job, and is due whenever it ran.
Future<({bool ran, int failed})> confirmAndDelete(
  BuildContext context,
  WidgetRef ref,
  Remote remote,
  List<DeleteItem> items,
) async {
  final targets = withoutNested(items);
  if (targets.isEmpty) return (ran: false, failed: 0);
  // Taken now: the pane may be gone by the time a long delete ends.
  final ops = ref.read(fileOpsProvider);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final ok = await showDeleteConfirm(context, [
    for (final t in targets) t.file,
  ]);
  if (!ok) return (ran: false, failed: 0);
  final failed = <String>[];
  Object? firstError;
  for (final t in targets) {
    try {
      await ops.deleteEntry(remote, t.file, t.parentPath);
    } catch (e) {
      failed.add(t.file.name);
      firstError ??= e;
    }
  }
  if (firstError != null && (messenger?.mounted ?? false)) {
    messenger!
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            deleteFailureText(failed, targets.length, firstError),
            maxLines: 5,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      );
  }
  return (ran: true, failed: failed.length);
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

/// What to say when [failed] of [total] entries could not be deleted. The
/// engine's reason can quote a request URL, so it is redacted.
String deleteFailureText(List<String> failed, int total, Object error) {
  final reason = redactSensitive(
    error is RcloneException ? error.message : '$error',
  );
  if (total == 1) return "Couldn't delete ${failed.single}: $reason";
  final names = failed.length <= 3
      ? failed.join(', ')
      : '${failed.take(3).join(', ')} and ${failed.length - 3} more';
  return "Couldn't delete $names (${failed.length} of $total): $reason";
}

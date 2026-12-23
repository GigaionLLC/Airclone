import 'package:airclone_rc/airclone_rc.dart' show RcloneFile;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/browser_controller.dart';
import '../state/file_ops.dart';
import '../state/folder_outcome.dart';
import 'commands/file_actions.dart' show hiddenAmong;
import 'file_op_dialogs.dart';
import 'op_failure.dart';

/// Asks for a name and creates that folder in pane [index]'s open folder, then
/// re-lists the tab it was asked in. The one path behind the toolbar, the
/// menus and the phone sheet.
Future<void> createFolderIn(
  BuildContext context,
  WidgetRef ref,
  int index,
) async {
  final state = ref.read(paneProvider(index));
  final remote = state.remote;
  if (remote == null) return;
  // Taken now: another tab may be in front by the time the folder exists.
  final ctrl = ref.read(paneProvider(index).notifier);
  final tab = ctrl.currentTab;
  final folder = state.openFolder;
  final ops = ref.read(fileOpsProvider);
  final there = state.childrenOf(folder) ?? const <RcloneFile>[];
  final name = await showNewFolderDialog(
    context,
    taken: {for (final e in there) e.name},
    hidden: hiddenAmong(state, folder, there),
    note: ops.newFolderNote(remote, folder),
  );
  if (name == null || !context.mounted) return;
  final made = await runOrReport(
    context,
    "Couldn't create $name",
    () => ops.newFolder(remote, folder, name),
  );
  if (made && context.mounted) {
    ref.read(folderOutcomeProvider.notifier).state = FolderOutcome(
      remote.fs,
      folder,
      {name},
    );
  }
  folder == state.path
      ? await ctrl.refresh(tab: tab)
      : await ctrl.reloadFolders([folder], tab: tab);
}

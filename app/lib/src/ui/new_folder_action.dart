import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/browser_controller.dart';
import '../state/file_ops.dart';
import '../state/folder_outcome.dart';
import 'file_op_dialogs.dart';
import 'op_failure.dart';

/// Asks for a name and creates that folder in pane [index]'s folder, then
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
  final ops = ref.read(fileOpsProvider);
  final name = await showNewFolderDialog(
    context,
    taken: state.entries.map((e) => e.name).toSet(),
  );
  if (name == null || !context.mounted) return;
  final made = await runOrReport(
    context,
    "Couldn't create $name",
    () => ops.newFolder(remote, state.path, name),
  );
  if (made && context.mounted) {
    ref.read(folderOutcomeProvider.notifier).state = FolderOutcome(
      remote.fs,
      state.path,
      {name},
    );
  }
  await ctrl.refresh(tab: tab);
}

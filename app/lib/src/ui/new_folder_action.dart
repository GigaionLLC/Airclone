import 'package:airclone_rc/airclone_rc.dart' show RcloneFile;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/display_name.dart';
import '../state/browser_controller.dart';
import '../state/engine_controller.dart';
import '../state/file_ops.dart';
import '../state/folder_outcome.dart';
import '../state/s3_pager.dart' show S3NameTaken, S3UnsupportedNameException;
import 'change_failure.dart';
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
  if (!ref.read(engineControllerProvider).isReady) return;
  final state = ref.read(paneProvider(index));
  final remote = state.remote;
  if (remote == null) return;
  // Taken now: another tab may be in front by the time the folder exists.
  final ctrl = ref.read(paneProvider(index).notifier);
  final tab = ctrl.currentTab;
  final folder = state.openFolder;
  final ops = ref.read(fileOpsProvider);
  final partial = state.isBigFolderIncomplete && folder == state.path;
  final there = state.childrenOf(folder) ?? const <RcloneFile>[];
  final name = await showNewFolderDialog(
    context,
    taken: {for (final e in there) e.name},
    hidden: hiddenAmong(state, folder, there),
    note: ops.newFolderNote(remote, folder),
  );
  if (name == null || !context.mounted) return;
  if (partial) {
    final S3NameTaken taken;
    try {
      taken = await ops.nameTaken(remote, folder, name);
    } on S3UnsupportedNameException catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.maybeOf(
          context,
        )?.showSnackBar(SnackBar(content: Text(e.message)));
      }
      return;
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(
            content: Text('Could not check whether the name is free.'),
          ),
        );
      }
      return;
    }
    if (taken != S3NameTaken.none) {
      if (context.mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(
            content: Text(
              'A file or folder named "${displayName(name)}" already exists here.',
            ),
          ),
        );
      }
      return;
    }
  }
  if (!context.mounted) return;
  final made = await runOrReport(
    context,
    "Couldn't create ${displayName(name)}",
    () => ops.newFolder(remote, folder, name, parentPartial: partial),
    reason: (e) => changeFailureReason(
      '$e',
      remote: remote.name,
      isLocal: remote.isLocal,
      names: [name, ...folder.split('/')],
    ),
  );
  // Taken now, as in [runOrReport].
  final messenger = context.mounted ? ScaffoldMessenger.maybeOf(context) : null;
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
  // A server that refuses it, and storage that keeps no empty folders, can both
  // call it a success.
  if (!made || !context.mounted || !(messenger?.mounted ?? false)) return;
  final now = ref.read(paneProvider(index));
  if (now.remote != remote || now.openFolder != folder) return;
  if (now.openLoading || now.openError != null) return;
  final after = now.childrenOf(folder);
  if (after == null || after.any((f) => f.name == name)) return;
  try {
    if (now.isBigFolderIncomplete && folder == now.path) {
      if (await ops.nameTaken(remote, folder, name) != S3NameTaken.none) {
        return;
      }
    } else if (await ops.isThere(remote, folder, name)) {
      return;
    }
  } catch (_) {
    return;
  }
  if (!messenger!.mounted) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(
          'The folder "${displayName(name)}" was not made. ${displayName(remote.name)} may only be '
          'readable, or keep no empty folders.',
        ),
      ),
    );
}

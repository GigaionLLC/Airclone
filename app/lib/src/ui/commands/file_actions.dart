/// What can be done with files and folders. The one implementation behind the
/// pane's toolbar and menus and the command list (`app_commands.dart`).
library;

import '../../state/display_name.dart';
import 'package:airclone_rc/airclone_rc.dart' show RcloneFile;
import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/models/job.dart';
import '../../rclone/models/remote.dart';
import '../../state/app_layout.dart';
import '../../state/arranged_layout.dart';
import '../../state/bookmarks_controller.dart';
import '../../state/browser_controller.dart';
import '../../state/clipboard_controller.dart';
import '../../state/download_settings.dart';
import '../../state/engine_controller.dart';
import '../../state/file_ops.dart';
import '../../state/file_times.dart';
import '../../state/folder_outcome.dart';
import '../../state/host_platform.dart';
import '../../state/name_conflict.dart';
import '../../state/os_integration.dart';
import '../../state/reconnect.dart' show remoteUsesSignInProvider;
import '../../state/sync_source.dart';
import '../../state/transfer_options.dart';
import '../../state/transfer_service.dart';
import '../../state/window_tabs.dart';
import '../bisync_confirm.dart';
import '../two_way_off_dialog.dart';
import '../browser_transfer_actions.dart';
import '../change_failure.dart';
import '../checksum_dialog.dart';
import '../dedupe_dialog.dart';
import '../../state/delete_service.dart';
import '../../state/recycle_bin.dart';
import '../delete_action.dart';
import '../destination_picker.dart';
import '../file_op_dialogs.dart';
import '../op_failure.dart';
import '../layout_kit/side_order.dart' show pinFolders, unpinFolder;
import '../pane_drag.dart';
import '../paste_action.dart';
import '../public_link_dialog.dart';
import '../quick_look.dart';
import '../transfer_options_dialog.dart';
import 'entry_target.dart';
import 'window_scope.dart';

/// Quick Look [loc], navigable across the folder it lives in.
///
/// [ref] and [index] are here only so a delete made INSIDE the overlay re-lists
/// the pane behind it. Without that the file stays on screen until something
/// else happens to refresh, which reads as the delete having failed.
///
/// A file that was selected when it opened hands that on to the one it closes
/// on. Not in Airclone's own layout, where a selection is a list one collects.
Future<void> previewEntry(
  BuildContext context,
  BrowserState state,
  EntryLoc loc, {
  required WidgetRef ref,
  required int index,
}) async {
  if (!ref.read(engineControllerProvider).isReady) return;
  final remote = state.remote;
  if (remote == null) return;
  // Taken now: a delete can finish after the pane, its `ref` or the overlay
  // are gone, or with another tab in front.
  final ctrl = ref.read(paneProvider(index).notifier);
  final tab = ctrl.currentTab;
  final follows =
      ref.read(arrangedLayoutProvider) != AppLayout.airclone &&
      setEquals(_selectedPaths(ref.read(paneProvider(index))), {loc.path});
  RcloneFile? last;
  await showQuickLook(
    context,
    remote,
    loc.parentPath,
    loc.visibleSiblings,
    loc.visibleSiblings.indexOf(loc.file),
    // The unfiltered listing, for the subtitle files beside a video.
    allSiblings: loc.siblings,
    parentIncomplete:
        state.isBigFolderIncomplete && loc.parentPath == state.path,
    onChanged: () => ctrl.reloadFolders([loc.parentPath], tab: tab),
    onShows: (f) => last = f,
  );
  if (!follows || last == null || !context.mounted) return;
  if (!identical(ctrl.currentTab, tab)) return;
  final now = ref.read(paneProvider(index));
  // Picked or gone elsewhere meanwhile, such as with "Show in folder".
  if (now.path != state.path || now.remote != remote) return;
  if (_selectedPaths(now).any((p) => p != loc.path)) return;
  final to = joinPath(loc.parentPath, last!.name);
  if (now.search.inSubfolders) {
    if (now.search.hits.any((h) => h.absPath == to && !h.entry.isDir)) {
      ctrl.selectSearchHit(to, isDir: false);
    }
  } else if (now.viewMode.byPath) {
    // The tree takes any path. One that is gone must not stay selected.
    final there = now.childrenOf(loc.parentPath) ?? const [];
    if (there.any((f) => f.name == last!.name)) ctrl.selectTreeOnly(to);
  } else {
    ctrl.setSelection({last!.name});
  }
}

/// What a double-click on a file does in a layout that opens files as the system
/// does: one on this computer opens in the app the system has for it, and any
/// other in the preview, because the app would get a copy and lose what is
/// changed in it. So does one that no app is there for.
Future<void> openFileEntry(
  BuildContext context,
  BrowserState state,
  EntryLoc loc, {
  required WidgetRef ref,
  required int index,
}) async {
  if (HostPlatform.isDesktop && (state.remote?.isLocal ?? false)) {
    if (await openLocal(ref, state, loc)) return;
    if (!context.mounted) return;
    // Gone elsewhere while the system looked for an app.
    final now = ref.read(paneProvider(index));
    if (now.remote != state.remote || now.path != state.path) return;
  }
  await previewEntry(context, state, loc, ref: ref, index: index);
}

Set<String> _selectedPaths(BrowserState s) => s.search.inSubfolders
    ? {?s.search.selectedPath}
    : s.viewMode.byPath
    ? s.tree.selected
    : {for (final n in s.selected) joinPath(s.path, n)};

/// Leave the results for [loc]'s folder with [loc] selected and on screen —
/// what the old Search dialog did when a result was clicked.
Future<void> showInFolder(
  BuildContext context,
  WidgetRef ref,
  int index,
  EntryLoc loc, {
  required double rowHeight,
}) async {
  final i = await ref
      .read(paneProvider(index).notifier)
      .showEntry(loc.parentPath, loc.file.name);
  if (i < 0) return;
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!context.mounted) return;
    final sc = ref.read(paneScrollProvider(index));
    if (!sc.hasClients) return;
    sc.jumpTo((i * rowHeight).clamp(0.0, sc.position.maxScrollExtent));
  });
}

/// Move/copy [groups] into [destPath] through [transferSourcesInto]. Each group
/// is a different source folder, so each gets its own "N of M already exist"
/// answer. What is inside a folder that goes too is not sent a second time.
/// Returns true when anything actually ran.
Future<bool> transferGroups(
  BuildContext context,
  WidgetRef ref, {
  required Remote srcRemote,
  required List<EntryGroup> groups,
  required Remote destRemote,
  required String destPath,
  required JobType type,
  Iterable<String>? knownNames,
  bool destinationPartial = false,
}) => transferSourcesInto(
  context,
  ref,
  sources: [
    for (final g in outermostGroups(groups))
      (remote: srcRemote, parentPath: g.parentPath, names: g.names),
  ],
  destRemote: destRemote,
  destPath: destPath,
  type: type,
  knownNames: knownNames,
  destinationPartial: destinationPartial,
);

/// Stage [groups] on the clipboard for a later paste, each with the folder it is
/// in. What is inside a folder that is staged too goes along with that one, and
/// not a second time by itself.
void stageGroups(
  BuildContext context,
  WidgetRef ref,
  Remote remote,
  List<EntryGroup> groups,
  EntryLoc? clicked, {
  required bool cut,
}) {
  final own = outermostGroups(groups);
  if (own.isEmpty) return;
  final first = clicked == null ? own.first : clickedGroup(own, clicked);
  final clip = ref.read(clipboardControllerProvider.notifier);
  (cut ? clip.cut : clip.copy)(
    remote,
    first.parentPath,
    first.files,
    more: [
      for (final g in own)
        if (!identical(g, first)) (parentPath: g.parentPath, files: g.files),
    ],
  );
}

/// Delete every entry in [groups], each from its own folder, then re-list the
/// folders touched. See [confirmAndDelete] for the bin, the question and
/// [forGood].
Future<void> deleteGroups(
  BuildContext context,
  WidgetRef ref,
  int index,
  Remote remote,
  List<EntryGroup> groups, {
  required FolderListing listing,
  bool forGood = false,
}) async {
  // Taken now: before a long delete ends the pane may be closed, and its `ref`
  // with it, or another tab may be in front.
  final ctrl = ref.read(paneProvider(index).notifier);
  final tab = ctrl.currentTab;
  final outcome = ref.read(folderOutcomeProvider.notifier);
  final result = await confirmAndDelete(
    context,
    ref,
    remote,
    [
      for (final g in groups)
        for (final f in g.files) (parentPath: g.parentPath, file: f),
    ],
    listing: listing,
    forGood: forGood,
  );
  if (!result.ran) return;
  for (final g in groups) {
    outcome.state = FolderOutcome.deleted(remote.fs, g.parentPath, {
      for (final f in g.files) f.name,
    });
  }
  await ctrl.reloadFolders(groups.map((g) => g.parentPath), tab: tab);
}

/// [file] in [folder] when it is not on screen because it is hidden, else null.
RcloneFile? hiddenOf(BrowserState state, String folder, RcloneFile file) =>
    hiddenAmong(state, folder, [file]).firstOrNull;

/// Those of [files] in [folder] that are not on screen because they are hidden.
List<RcloneFile> hiddenAmong(
  BrowserState state,
  String folder,
  List<RcloneFile> files,
) {
  final shown = state.shownIn(folder, files);
  if (identical(shown, files)) return const [];
  final there = Set.of(shown);
  return [
    for (final f in files)
      if (!there.contains(f)) f,
  ];
}

/// Rename [loc] in place, then re-list its folder. [endOf] is the part of a name
/// that the layout does not show, which is not up for a change; see
/// `hiddenEnd`.
Future<void> renameEntry(
  BuildContext context,
  WidgetRef ref,
  int index,
  Remote remote,
  EntryLoc loc, {
  String Function(RcloneFile file)? endOf,
}) async {
  final f = loc.file;
  final state = ref.read(paneProvider(index));
  // Taken now: another tab may be in front before the remote has answered.
  final ctrl = ref.read(paneProvider(index).notifier);
  final tab = ctrl.currentTab;
  final name = await showRenameDialog(
    context,
    f.name,
    isFolder: f.isDir,
    taken: {
      for (final e in loc.siblings)
        if (e.name != f.name) e.name,
    },
    hidden: hiddenAmong(state, loc.parentPath, loc.siblings),
    end: endOf?.call(f) ?? '',
  );
  if (name == null || name == f.name || !context.mounted) return;
  final plain = ref.read(arrangedLayoutProvider) != AppLayout.airclone;
  final usesSignIn = ref.read(remoteUsesSignInProvider(remote.type));
  await runOrReport(
    context,
    "Couldn't rename ${displayName(f.name)}",
    () => ref
        .read(fileOpsProvider)
        .rename(
          remote,
          loc.path,
          name,
          isDir: f.isDir,
          recordUndo: true,
          folderPartial:
              state.isBigFolderIncomplete && loc.parentPath == state.path,
        ),
    reason: !plain
        ? null
        : (e) => name.contains('/')
              ? 'A name cannot contain "/".'
              : changeFailureReason(
                  '$e',
                  remote: remote.name,
                  isLocal: remote.isLocal,
                  usesSignIn: usesSignIn,
                  names: [f.name, name, ...loc.parentPath.split('/')],
                ),
  );
  // Also after a failure: what was in the way may not be on screen yet.
  await ctrl.reloadFolders([loc.parentPath], tab: tab);
}

Future<void> deleteSelection(
  BuildContext context,
  WidgetRef ref,
  int index, {
  bool forGood = false,
}) async {
  final state = ref.read(paneProvider(index));
  if (state.remote == null) return;
  await deleteGroups(
    context,
    ref,
    index,
    state.remote!,
    selectionGroups(state),
    listing: state.childrenOf,
    forGood: forGood,
  );
}

/// F2 / the Rename button: exactly one selected entry, wherever it lives.
Future<void> renameSelection(
  BuildContext context,
  WidgetRef ref,
  int index, {
  String Function(RcloneFile file)? endOf,
}) async {
  final state = ref.read(paneProvider(index));
  if (state.remote == null) return;
  final groups = selectionGroups(state);
  final files = [for (final g in groups) ...g.files];
  if (files.length != 1) return;
  final g = groups.single;
  final loc = EntryLoc(
    parentPath: g.parentPath,
    file: files.single,
    siblings: state.childrenOf(g.parentPath) ?? const [],
    visibleSiblings: const [],
  );
  await renameEntry(context, ref, index, state.remote!, loc, endOf: endOf);
}

void stageSelection(
  BuildContext context,
  WidgetRef ref,
  int index, {
  required bool cut,
}) {
  final state = ref.read(paneProvider(index));
  if (state.remote == null) return;
  stageGroups(
    context,
    ref,
    state.remote!,
    selectionGroups(state),
    null,
    cut: cut,
  );
}

/// "Copy / Move to other pane": the selection, or [groups], one
/// conflict-checked transfer per source folder, into the other pane's folder.
Future<void> transferSelectionToOther(
  BuildContext context,
  WidgetRef ref,
  int index,
  JobType type, {
  List<EntryGroup>? groups,
}) async {
  final from = ref.read(paneProvider(index));
  final to = ref.read(paneProvider(index == 0 ? 1 : 0));
  if (from.remote == null || to.remote == null) return;
  // Taken now: another tab may be in front once a question is answered.
  final ctrl = ref.read(paneProvider(index).notifier);
  final tab = ctrl.currentTab;
  final ran = await transferGroups(
    context,
    ref,
    srcRemote: from.remote!,
    groups: groups ?? selectionGroups(from),
    destRemote: to.remote!,
    destPath: to.openFolder,
    type: type,
    knownNames: to.knownNamesIn(to.openFolder),
    destinationPartial: to.isBigFolderIncomplete && to.openFolder == to.path,
  );
  // Only on a real dispatch: a cancelled conflict prompt should leave the
  // selection alone so the user can retry without re-selecting. The panes
  // re-list through the jobs-done auto-refresh, as before.
  if (ran && identical(ctrl.currentTab, tab)) ctrl.clearSelection();
}

/// Copy or move [groups] into [destPath], the way "Copy to…" and "Move to…" do:
/// through [transferNamesIntoFolder], the same path paste and drag-drop use, so
/// a name that already exists at the destination prompts (Skip / Replace / Keep
/// both) instead of being overwritten without a word. It also inherits the
/// fail-closed behaviour: a destination we cannot list transfers nothing rather
/// than assuming empty.
Future<void> sendGroupsTo(
  BuildContext context,
  WidgetRef ref,
  int index, {
  required Remote srcRemote,
  required List<EntryGroup> groups,
  required Remote destRemote,
  required String destPath,
  required bool move,
}) async {
  final ctrl = ref.read(paneProvider(index).notifier);
  final tab = ctrl.currentTab;
  final ran = await transferGroups(
    context,
    ref,
    srcRemote: srcRemote,
    groups: groups,
    destRemote: destRemote,
    destPath: destPath,
    type: move ? JobType.move : JobType.copy,
  );
  // The source folder loses the entry on a move, so it has to re-list - and
  // only after the transfer is actually dispatched. In the tree that is the
  // row's own folder, not necessarily the root the helper would refresh.
  if (ran && move) {
    await ctrl.reloadFolders(groups.map((g) => g.parentPath), tab: tab);
  }
}

/// "Copy to…" and "Move to…": ask where, then [sendGroupsTo] there.
Future<void> sendGroupsToPicked(
  BuildContext context,
  WidgetRef ref,
  int index, {
  required Remote srcRemote,
  required List<EntryGroup> groups,
  required bool move,
}) async {
  final w = windowOf(context, ref);
  final dst = await showDestinationPicker(
    w.context,
    title: move ? 'Move to…' : 'Copy to…',
  );
  if (dst == null || !w.context.mounted) return;
  await sendGroupsTo(
    w.context,
    w.ref,
    index,
    srcRemote: srcRemote,
    groups: groups,
    destRemote: dst.remote,
    destPath: dst.path,
    move: move,
  );
}

/// Download [groups]: into this browser on the web, else into the download
/// folder.
Future<void> downloadGroups(
  BuildContext context,
  WidgetRef ref,
  BrowserState state,
  List<EntryGroup> groups,
) async {
  if (state.remote == null || groups.isEmpty) return;
  // In a browser there is no folder to download INTO — the browser's own
  // download handling is the destination, and it is the only one the page is
  // allowed to reach. So "Download" means "send it to this browser" here,
  // rather than "copy it to a folder on the host", which is what it means
  // everywhere else and would be a surprising thing to do remotely.
  if (HostPlatform.isWeb) {
    await downloadToBrowser(
      context,
      ref,
      state.remote!,
      outermostGroups(groups),
    );
    return;
  }
  final dir = await resolveDownloadDir(ref); // prompts / uses saved default
  if (dir == null || !context.mounted) return; // cancelled
  final local = Remote(
    name: 'Download',
    type: 'local',
    fs: '$dir/',
    isLocal: true,
  );
  // Through the conflict-aware helper, not straight at the service: rclone
  // overwrites by default, so downloading a file you already have used to
  // destroy the local copy without asking. destPath is empty because the
  // local Remote's fs already points AT the chosen download folder.
  await transferGroups(
    context,
    ref,
    srcRemote: state.remote!,
    groups: groups,
    destRemote: local,
    destPath: '',
    type: JobType.copy,
  );
}

/// Copy every entry in [groups] into the folder it is in, but not once more what
/// is inside a folder that is copied. The copy gets a name that nothing there has.
Future<void> duplicateGroups(
  BuildContext context,
  WidgetRef ref,
  int index,
  Remote remote,
  List<EntryGroup> groups,
) async {
  final w = windowOf(context, ref);
  // Taken now: another tab may be in front before the remote has answered.
  final ctrl = w.ref.read(paneProvider(index).notifier);
  final tab = ctrl.currentTab;
  final pane = w.ref.read(paneProvider(index));
  final partial = pane.isBigFolderIncomplete && pane.remote == remote;
  for (final g in outermostGroups(groups)) {
    if (!w.context.mounted) return;
    final ran = await transferNamesIntoFolder(
      w.context,
      w.ref,
      srcRemote: remote,
      srcParentPath: g.parentPath,
      names: g.names,
      destRemote: remote,
      destPath: g.parentPath,
      type: JobType.copy,
      destinationPartial: partial && g.parentPath == pane.path,
    );
    if (ran) await ctrl.reloadFolders([g.parentPath], tab: tab);
  }
}

/// Paste the clipboard into [dstPath] on the remote pane [index] shows. With
/// [move] the originals go away, as after a cut.
Future<void> pasteInto(
  BuildContext context,
  WidgetRef ref,
  int index,
  BrowserState state,
  Remote dstRemote,
  String dstPath, {
  bool move = false,
}) async {
  // The pasted-into folder is re-listed afterwards — in the tree that is the one
  // folder, not the whole forest.
  final w = windowOf(context, ref);
  final clip = w.ref.read(clipboardControllerProvider);
  if (clip.isEmpty || clip.remote == null) return;
  final moves = move || clip.isCut;
  final ctrl = w.ref.read(paneProvider(index).notifier);
  final tab = ctrl.currentTab;
  final ran = await transferSourcesInto(
    w.context,
    w.ref,
    sources: clipboardSources(clip),
    destRemote: dstRemote,
    destPath: dstPath,
    type: moves ? JobType.move : JobType.copy,
    knownNames: state.knownNamesIn(dstPath),
    destinationPartial: state.isBigFolderIncomplete && dstPath == state.path,
  );
  if (!ran || !w.context.mounted) return;
  final touched = [dstPath];
  if (moves) {
    w.ref.read(clipboardControllerProvider.notifier).clear();
    // A cut from this pane's remote emptied its source folder too.
    if (clip.remote == state.remote) {
      touched.addAll(clip.folders.map((g) => g.parentPath));
    }
  }
  await ctrl.reloadFolders(touched, tab: tab);
}

/// Open [path] on [remote] in the pane beside [index] and make it active.
/// Opens [path] of [remote] in the pane beside [index] and makes that the one in
/// use. What was open there is a step back, or the tab before: the pane may have
/// been out of sight until now.
Future<void> openInOtherPane(
  WidgetRef ref,
  int index,
  Remote remote,
  String path,
) async {
  final other = index == 0 ? 1 : 0;
  final otherCtrl = ref.read(paneProvider(other).notifier);
  // A console tab shows no folder.
  if (ref.read(paneProvider(other)).activeIsConsole) otherCtrl.newTab();
  // At once, not when the folder is in: by then the user may be back in this
  // pane with a file selected, and Delete would act on the other one.
  ref.read(activePaneProvider.notifier).state = other;
  // Only where This PC is a step of the history, Back returns to that as well.
  await (ref.read(windowTabsProvider).enabled ||
          ref.read(paneProvider(other)).remote != null
      ? otherCtrl.goTo(remote, path)
      : otherCtrl.open(remote, path: path));
}

Future<void> publicLinkFor(
  BuildContext context,
  WidgetRef ref,
  BrowserState state,
  EntryLoc loc,
) async {
  final client = ref.read(engineControllerProvider).client;
  if (client == null || state.remote == null) return;
  await showPublicLinkDialog(
    context,
    client,
    fs: state.remote!.fs,
    remote: loc.path,
    name: loc.file.name,
  );
}

Future<void> checksumsOf(
  BuildContext context,
  WidgetRef ref,
  BrowserState state,
  EntryLoc loc,
) async {
  final client = ref.read(engineControllerProvider).client;
  if (client == null || state.remote == null) return;
  await showChecksumDialog(
    context,
    client,
    remoteInfo: state.remote!,
    fs: state.remote!.fs,
    remote: loc.path,
    name: loc.file.name,
    entry: loc.file,
    // Local files are hashed by reading them — restrict to the common types
    // so the stat doesn't compute ~13 hashes over the whole file.
    hashTypes: state.remote!.isLocal ? localHashTypes : null,
  );
}

/// The real on-disk path of [path] on a local-disk [remote] (else null).
String? localOsPath(Remote? remote, String path) =>
    remote == null || !remote.isLocal ? null : '${remote.fs}$path';

/// False when nothing opened, such as when the system has no app for [loc]. For
/// who has another way to show it then: [openInDefaultApp] says so.
Future<bool> openLocal(WidgetRef ref, BrowserState state, EntryLoc loc) async {
  final p = localOsPath(state.remote, loc.path);
  return p != null &&
      await ref.read(osIntegrationProvider).openWithDefaultApp(p);
}

/// "Open with default app" for the file at [osPath] on this computer.
Future<void> openInDefaultApp(
  BuildContext context,
  WidgetRef ref,
  String osPath,
) => _orSay(
  context,
  ref,
  (os) => os.openWithDefaultApp(osPath),
  'Could not open the file.',
);

/// "Show in Explorer", or what the file manager is called, for [osPath].
Future<void> revealInFiles(
  BuildContext context,
  WidgetRef ref,
  String osPath,
) => _orSay(
  context,
  ref,
  (os) => os.revealInFileManager(osPath),
  'Could not open the file manager.',
);

/// A menu item that does nothing and says nothing looks broken.
Future<void> _orSay(
  BuildContext context,
  WidgetRef ref,
  Future<bool> Function(OsIntegration os) run,
  String failed,
) async {
  // The menu or panel it was picked in may be gone by then.
  final w = windowOf(context, ref);
  if (await run(ref.read(osIntegrationProvider)) || !w.context.mounted) return;
  ScaffoldMessenger.maybeOf(
    w.context,
  )?.showSnackBar(SnackBar(content: Text(failed)));
}

/// Put [paths] on the system clipboard as text, one a line.
Future<void> copyPaths(WidgetRef ref, Remote remote, List<String> paths) => ref
    .read(osIntegrationProvider)
    .copyToClipboard([for (final p in paths) pathText(remote, p)].join('\n'));

/// Local: the OS path; cloud: the rclone `remote:path` form.
String pathText(Remote remote, String path) =>
    localOsPath(remote, path) ?? '${remote.name}:$path';

/// Record [path] on [remote] as the source of the next sync, and say so. A
/// mark that produces no visible change is indistinguishable from a menu item
/// that did nothing — and this one arms a destructive action several clicks
/// later, so it has to be obvious that it took.
void markSyncSource(
  BuildContext context,
  WidgetRef ref,
  Remote remote,
  String path,
) {
  ref.read(syncSourceProvider.notifier).mark(remote, path);
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
    SnackBar(
      content: Text(
        'Sync source: ${displayName(remote.name)}:${displayName(path)}',
      ),
      action: SnackBarAction(
        label: 'Clear',
        onPressed: () => ref.read(syncSourceProvider.notifier).clear(),
      ),
    ),
  );
}

/// Copy what was dragged inside the app into [dstPath] on [dstRemote].
Future<void> dropOnto(
  BuildContext context,
  WidgetRef ref,
  int index,
  PaneDragData data,
  Remote dstRemote,
  String dstPath, {
  Iterable<String>? knownNames,
  bool destinationPartial = false,
}) async {
  if (!ref.read(engineControllerProvider).isReady) return;
  final sameRemote = data.remote == dstRemote;
  // No-op: dropping items back into the folder they already live in
  // (e.g. releasing a drag over the current pane) — avoids a copy-to-self.
  final sources = <TransferSource>[];
  for (final g in data.folders) {
    if (sameRemote && g.parentPath == dstPath) continue;
    final names = <String>[];
    for (final f in g.files) {
      final srcPath = joinPath(g.parentPath, f.name);
      // No-op: dropping a folder onto itself or into its own subtree.
      if (sameRemote &&
          (dstPath == srcPath || dstPath.startsWith('$srcPath/'))) {
        continue;
      }
      names.add(f.name);
    }
    sources.add((remote: data.remote, parentPath: g.parentPath, names: names));
  }
  // Same conflict-aware core as paste: prompt Skip/Replace/Keep-both on any
  // name that already exists at the target.
  await transferSourcesInto(
    context,
    ref,
    sources: sources,
    destRemote: dstRemote,
    destPath: dstPath,
    type: JobType.copy,
    refreshPaneIndex: index,
    knownNames: knownNames,
    destinationPartial: destinationPartial,
  );
}

/// Copy files dragged in from the OS into [dstPath] on [dst].
Future<void> uploadLocal(
  BuildContext context,
  WidgetRef ref,
  List<String> paths,
  Remote dst,
  String dstPath, {
  bool destinationPartial = false,
}) async {
  if (!ref.read(engineControllerProvider).isReady) return;
  // One drop can carry paths from several folders, and each gets its own
  // question. The ordinary case, a drag out of a single Explorer window, is one
  // folder and therefore one prompt.
  final byDir = <String, List<String>>{};
  var disk = false;
  for (final p in paths) {
    // macOS ends the path of a folder in a slash. Left there it would have no
    // name, and its files would go loose into the destination, unasked.
    final norm = p.replaceAll('\\', '/').replaceFirst(RegExp(r'/+$'), '');
    if (norm.isEmpty || RegExp(r'^[A-Za-z]:$').hasMatch(norm)) {
      disk = true;
      continue;
    }
    final slash = norm.lastIndexOf('/');
    final dir = slash >= 0 ? norm.substring(0, slash) : '.';
    final name = slash >= 0 ? norm.substring(slash + 1) : norm;
    (byDir[dir] ??= <String>[]).add(name);
  }
  if (disk) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      const SnackBar(
        content: Text(
          'A whole disk has no name to copy it under. Drop what is on it '
          'instead.',
        ),
      ),
    );
  }
  await transferSourcesInto(
    context,
    ref,
    sources: [
      for (final MapEntry(key: dir, value: names) in byDir.entries)
        (
          remote: Remote(
            name: 'local',
            type: 'local',
            fs: '$dir/',
            isLocal: true,
          ),
          parentPath: '',
          names: names,
        ),
    ],
    destRemote: dst,
    destPath: dstPath,
    type: JobType.copy,
    destinationPartial: destinationPartial,
  );
}

/// Opens the advanced Copy/Move/Sync (and Two-way) options dialog for pane
/// [index] and runs it. With a selection it transfers the selected entries;
/// with NO selection it transfers the whole current folder → destination (the
/// natural target for Sync / Two-way). Destination is the OTHER pane when it has
/// a remote open, otherwise the user picks one — so this works in single-pane
/// mode too.
///
/// [groups] names what to transfer instead of the selection; empty is the whole
/// folder.
Future<void> runAdvancedTransfer(
  BuildContext context,
  WidgetRef ref,
  int index, {
  List<EntryGroup>? groups,
}) async {
  final from = ref.read(paneProvider(index));
  if (from.remote == null) return;
  final ctrl = ref.read(paneProvider(index).notifier);
  final tab = ctrl.currentTab;
  void done() {
    if (identical(ctrl.currentTab, tab)) ctrl.clearSelection();
  }

  final other = ref.read(paneProvider(index == 0 ? 1 : 0));
  Remote dstRemote;
  String dstPath;
  if (other.remote != null) {
    dstRemote = other.remote!;
    dstPath = other.openFolder;
  } else {
    final dst = await showDestinationPicker(context, title: 'Transfer to…');
    if (dst == null) return;
    dstRemote = dst.remote;
    dstPath = dst.path;
  }
  if (!context.mounted) return;

  // The selection as (folder, entry) pairs — one folder in the flat views, and
  // in the tree whichever folders the selected rows live in.
  final selected = [
    for (final g in outermostGroups(groups ?? selectionGroups(from)))
      for (final f in g.files) (parent: g.parentPath, file: f),
  ];
  // From two folders, two entries can have one name. They would end up in one
  // place, the second over the first, and a Sync or Move would lose files.
  final names = [for (final s in selected) s.file.name];
  var twice = collidingNames(names, const []);
  final alike = collidingNames(names, const [], ignoreCase: true);
  if (alike.length > twice.length &&
      await ref.read(fileOpsProvider).ignoresCase(dstRemote)) {
    twice = alike;
  }
  if (!context.mounted) return;
  if (twice.isNotEmpty) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(
          'More than one of the selected items is called "${twice.first}". '
          'Transfer them one at a time, each into its own folder.',
        ),
      ),
    );
    return;
  }
  final whole = selected.isEmpty; // no selection ⇒ whole-folder (Sync) transfer
  final options = await showTransferOptionsDialog(
    context,
    fromLabel: whole
        ? '${displayName(from.remote!.name)}:${displayName(from.openFolder)}  (whole folder)'
        : '${displayName(from.remote!.name)}:${displayName(from.openFolder)}  (${selected.length} selected)',
    toLabel: '${displayName(dstRemote.name)}:${displayName(dstPath)}',
    // Run dispatches immediately here, so the destructive-Sync confirm
    // applies (task definition passes false and confirms nothing).
    isRunNow: true,
    filesOnly: !whole && selected.every((s) => !s.file.isDir),
    note: sizeOnlyNote(
      ref.read(engineControllerProvider).client,
      '${from.remote!.fs}${from.openFolder}',
      '${dstRemote.fs}$dstPath',
      ref.read(fileTimesProvider),
    ),
    noDetails: (
      from: refusesDetails(
        '${from.remote!.fs}${from.openFolder}',
        ref.read(fileTimesProvider),
      ),
      to: refusesDetails(
        '${dstRemote.fs}$dstPath',
        ref.read(fileTimesProvider),
      ),
    ),
    fromPhone:
        ref.read(fileTimesProvider) != null &&
        '${from.remote!.fs}${from.openFolder}'.startsWith('/'),
    // One command for each thing that Run sends.
    command: (o) {
      String at(Remote r, String path) => '${r.fs}$path';
      if (whole || o.mode == TransferMode.bisync) {
        return rcloneCmdPreview(
          o,
          at(from.remote!, from.openFolder),
          at(dstRemote, dstPath),
        );
      }
      return [
        for (final s in selected)
          s.file.isDir
              ? rcloneCmdPreview(
                  o,
                  at(from.remote!, joinPath(s.parent, s.file.name)),
                  at(dstRemote, joinPath(dstPath, s.file.name)),
                )
              : rcloneCmdPreview(
                  oneFileOnly(o, s.file.name),
                  at(from.remote!, s.parent),
                  at(dstRemote, dstPath),
                ),
      ].join('\n');
    },
  );
  if (options == null) return;
  final svc = ref.read(transferServiceProvider);

  // Two-way sync (bisync) is a folder-pair operation, never per-file, and an
  // ad-hoc run has no saved baseline — so transferAdvancedRaw would auto-fire
  // a DESTRUCTIVE --resync. Run it exactly once on the current-folder ↔
  // destination-folder pair, behind a baseline confirm.
  if (options.mode == TransferMode.bisync) {
    if (!context.mounted) return;
    final dry = await askTwoWayOff(
      context,
      ref.read(engineControllerProvider).client,
      options,
    );
    if (!context.mounted || dry == false) return;
    final choice = dry == true
        ? (dryRun: true)
        : await showBisyncBaselineConfirm(
            context,
            path1Label:
                '${displayName(from.remote!.name)}:${displayName(from.openFolder)}',
            path2Label:
                '${displayName(dstRemote.name)}:${displayName(dstPath)}',
          );
    if (choice == null) return;
    await svc.transferAdvanced(
      srcRemote: from.remote!,
      srcPath: from.openFolder,
      dstRemote: dstRemote,
      dstPath: dstPath,
      options: options.copyWith(dryRun: choice.dryRun || options.dryRun),
    );
    done();
    return;
  }

  if (whole) {
    await svc.transferAdvanced(
      srcRemote: from.remote!,
      srcPath: from.openFolder,
      dstRemote: dstRemote,
      dstPath: dstPath,
      options: options,
    );
  } else {
    for (final s in selected) {
      await svc.transferAdvanced(
        srcRemote: from.remote!,
        srcPath: joinPath(s.parent, s.file.name),
        dstRemote: dstRemote,
        dstPath: joinPath(dstPath, s.file.name),
        options: options,
        isFile: !s.file.isDir,
      );
    }
    done();
  }
}

/// Icon-size presets for the View menu (label → grid `maxCrossAxisExtent`).
const List<(String, double)> kIconSizePresets = [
  ('Extra large icons', 168.0),
  ('Large icons', 128.0),
  ('Medium icons', 96.0),
  ('Small icons', 72.0),
];

double nearestIconSize(double size) {
  var best = kIconSizePresets.first.$2;
  for (final (_, s) in kIconSizePresets) {
    if ((s - size).abs() < (best - size).abs()) best = s;
  }
  return best;
}

/// Look for files with the same content in pane [index]'s folder, and let the
/// user delete the spare copies.
void findDuplicates(BuildContext context, WidgetRef ref, int index) {
  final st = ref.read(paneProvider(index));
  final remote = st.remote;
  final folder = st.openFolder;
  final client = ref.read(engineControllerProvider).client;
  if (remote == null || client == null) return;
  final service = ref.read(deleteServiceProvider);
  showDedupeDialog(
    context,
    client: client,
    remote: remote,
    fs: remote.fs,
    label: folder.isEmpty
        ? remote.name
        : '${displayName(remote.name)}/${displayName(folder)}',
    basePath: folder,
    onChanged: () => ref.read(paneProvider(index).notifier).refresh(),
    deleteLocal: usesBin(remote) && ref.read(recycleBinProvider) is! NoBin
        ? (context, copies) => deleteAsking(
            context,
            service,
            remote,
            copies,
            listing: (_) => null,
          )
        : null,
  );
}

/// Pin [path] on [remote] to Favorites, or take it off.
void toggleFavorite(WidgetRef ref, Remote remote, String path) {
  // A pin is there after a restart, and the server would not be.
  if (remote.temporary) return;
  if (ref.read(bookmarksProvider.notifier).isPinned(remote.fs, path)) {
    return unpinFolder(ref, remote, path);
  }
  pinFolders(ref, [
    Bookmark(
      name: remote.name,
      type: remote.type,
      fs: remote.fs,
      path: path,
      isLocal: remote.isLocal,
    ),
  ]);
}

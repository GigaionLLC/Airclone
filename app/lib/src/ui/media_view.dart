/// Linux Style's photos-by-date view: the one old view still needed by a
/// style, kept in its own file with only what it uses.
library;

import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../state/advanced_mode.dart';
import 'big_folder_notice.dart';
import 'browser_transfer_actions.dart';
import 'folder_size_cell.dart';
import 'new_folder_action.dart';
import 'open_external_action.dart';
import 'sync_here_action.dart';
import 'undo_action.dart';
import '../state/archive_command.dart';
import '../state/browser_controller.dart';
import '../state/clipboard_controller.dart';
import '../state/cloud_placeholder.dart';
import '../state/engine_controller.dart';
import '../state/file_undo.dart';
import '../state/folder_sizes.dart';
import '../state/open_external.dart' show ExternalOpenMode;
import '../state/remote_features.dart';
import '../state/sync_source.dart';
import '../state/thumbnail_prefs.dart';
import '../state/thumbnail_service.dart';
import 'archive_dialogs.dart';
import 'commands/archive_actions.dart';
import 'commands/entry_target.dart';
import 'commands/file_actions.dart';
import 'commands/open_terminal_action.dart';
import 'commands/split_commands.dart' show openOnOtherSide;
import 'commands/thumbnail_commands.dart';
import 'context_menu.dart';
import 'listing_notices.dart';
import 'media_gallery.dart';
import 'native_drag.dart';
import 'pane_drag.dart';
import 'pane_search_box.dart';
import 'thumb_request.dart';
import 'theme/tokens.dart';
import 'touch.dart';
import 'with_console.dart';

class MediaView extends ConsumerWidget {
  const MediaView({super.key, required this.index});
  final int index;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AircloneTheme.of(context);
    final state = ref.watch(paneProvider(index));
    final remote = state.remote;
    if (remote == null) return const SizedBox.expand();
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => ref.read(activePaneProvider.notifier).state = index,
      child: Container(
        color: c.surface,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: WithConsole(
                pane: index,
                files: NativePaneDropRegion(
                  onDrop: (data) => dropOnto(
                    context,
                    ref,
                    index,
                    data,
                    remote,
                    state.path,
                    knownNames: state.knownNames,
                    destinationPartial: state.isBigFolderIncomplete,
                  ),
                  onOsDrop: () => (
                    paths: (paths) => uploadLocal(
                      context,
                      ref,
                      paths,
                      remote,
                      state.path,
                      destinationPartial: state.isBigFolderIncomplete,
                    ),
                    data: (file) => uploadDroppedBytes(
                      context,
                      ref,
                      file,
                      remote,
                      state.path,
                    ),
                  ),
                  scrollController: ref.watch(paneScrollProvider(index)),
                  highlightColor: c.primary,
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onSecondaryTapUp: (d) =>
                        _showEmptyMenu(context, ref, state, d.globalPosition),
                    onLongPressStart: (d) =>
                        _showEmptyMenu(context, ref, state, d.globalPosition),
                    child: _body(context, ref, state),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _body(BuildContext context, WidgetRef ref, BrowserState state) {
    final c = AircloneTheme.of(context);
    final ctrl = ref.read(paneProvider(index).notifier);
    final search = state.search;
    final inResults = search.inSubfolders;
    final physics = isTouchPrimary
        ? const AlwaysScrollableScrollPhysics()
        : null;
    final nothingToShow = state.visibleEntries.isEmpty;
    final initialLoad = state.loading && nothingToShow;
    final failed = state.error != null && !state.isStale;
    Widget content;
    if (initialLoad) {
      content = const Center(
        child: SizedBox(
          height: 22,
          width: 22,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
      );
    } else if (failed) {
      content = _pullableMessage(
        physics,
        listingFailedMessage(context, ref, index, state),
      );
    } else if (nothingToShow) {
      content = _pullableMessage(
        physics,
        state.isBigFolderIncomplete
            ? Text(
                state.filter.isEmpty
                    ? 'No loaded files yet'
                    : 'No loaded files match',
                style: TextStyle(color: c.textFaint, fontSize: 13),
              )
            : state.hiddenUndecryptable > 0 && state.filter.isEmpty
            ? hiddenNamesMessage(c, state.hiddenUndecryptable)
            : Text(
                state.filter.isEmpty ? 'Empty folder' : 'No matches',
                style: TextStyle(color: c.textFaint, fontSize: 13),
              ),
      );
    } else {
      final visible = state.visibleEntries;
      final thumbsOn = thumbnailsOn(
        state.remote!,
        ref.watch(thumbnailPrefsProvider),
      );
      final client = ref.read(engineControllerProvider).client;
      ThumbRequest? thumbReqFor(RcloneFile f) {
        if (!thumbsOn) return null;
        final request = buildThumbRequest(
          state,
          client,
          f,
          hydrationAllowed: ref.watch(thumbnailOptInProvider),
        );
        final source = request?.source;
        return source != null && source.onlineOnly && !source.asked
            ? null
            : request;
      }

      EntryLoc flatLoc(RcloneFile f) => EntryLoc(
        parentPath: state.path,
        file: f,
        siblings: state.entries,
        visibleSiblings: state.beside(f),
      );
      void quickLook(RcloneFile f) =>
          previewEntry(context, state, flatLoc(f), ref: ref, index: index);
      content = MediaGallery(
        entries: visible,
        state: state,
        remote: state.remote!,
        gridSize: state.gridSize,
        onOpen: (f) => ctrl.enterDir(f),
        onToggle: (f) => ctrl.toggleSelect(f.name),
        onSwitchToList: () => ctrl.setViewMode(ViewMode.list),
        onPreview: quickLook,
        onContextMenu: (f, pos) =>
            _showFileMenu(context, ref, state, flatLoc(f), pos),
        onDropInto: (f, data) => dropOnto(
          context,
          ref,
          index,
          data,
          state.remote!,
          joinPath(state.path, f.name),
        ),
        thumbRequestFor: thumbReqFor,
        physics: physics,
      );
    }
    final body = isTouchPrimary && !initialLoad
        ? RefreshIndicator(
            onRefresh: () => refreshPane(ref, index),
            child: content,
          )
        : content;
    final showStrip = inResults || search.open || state.filter.isNotEmpty;
    final offerSubfolders = !inResults && state.filter.trim().isNotEmpty;
    return Column(
      children: [
        if (showStrip) SearchStrip(index: index, state: state),
        if (!inResults &&
            state.hiddenUndecryptable > 0 &&
            state.visibleEntries.isNotEmpty)
          hiddenNamesBanner(c, state.hiddenUndecryptable),
        if (!inResults) ?quickConnectBar(context, ref, state.remote),
        if (!inResults && state.isStale)
          staleListingBar(context, ref, index, state),
        if (!inResults) BigFolderNotice(pane: index),
        Expanded(child: body),
        ?googleSignInBar(context, ref, state.remote),
        if (offerSubfolders)
          SearchSubfoldersRow(
            query: state.filter,
            onTap: () => ctrl.setSearchScope(SearchScope.subfolders),
          ),
      ],
    );
  }

  /// A centered [child] that is ALSO scrollable on touch (via [physics]), so
  /// pull-to-refresh works over an empty folder or an error message — desktop
  /// (physics == null) just centers it as before.
  Widget _pullableMessage(ScrollPhysics? physics, Widget child) {
    if (physics == null) return Center(child: child);
    return LayoutBuilder(
      builder: (_, cons) => SingleChildScrollView(
        physics: physics,
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: cons.maxHeight),
          child: Center(child: child),
        ),
      ),
    );
  }

  /// [searchResult] marks a Subfolders result: it cannot join the flat
  /// selection (it is not in this folder), and it can be shown in its folder.
  Future<void> _showFileMenu(
    BuildContext context,
    WidgetRef ref,
    BrowserState state,
    EntryLoc loc,
    Offset pos, {
    bool searchResult = false,
  }) async {
    if (state.remote == null) return;
    final rowHeight = AircloneTheme.rowHeightOf(context);
    final file = loc.file;
    final clip = ref.read(clipboardControllerProvider);
    // Read the cached backend capability synchronously — never block the menu on
    // an fsinfo RC call. Reading the provider also warms it for next time, so the
    // "Get public link" item appears once the capability is known.
    final feats = ref
        .read(remoteFeaturesProvider(state.remote!.fs))
        .valueOrNull;
    final action = await showFileContextMenu(
      context,
      pos,
      isDir: file.isDir,
      folderSizeLabel: !file.isDir
          ? null
          : ref.read(folderSizeBusyProvider).contains((
              remote: state.remote!,
              path: loc.path,
            ))
          ? 'Stop calculating size'
          : 'Calculate size',
      canPaste: clip.isNotEmpty,
      canPublicLink: feats?['PublicLink'] == true,
      isLocal: state.remote!.isLocal,
      isArchive: !file.isDir && looksLikeArchive(file.name),
      canOpenTerminal:
          file.isDir &&
          canOpenTerminal(ref, (remote: state.remote!, path: loc.path)),
      showThumbnailLabel: showThumbnailLabel(ref, state.remote!, loc),
      canSelect: isTouchPrimary && !searchResult,
      showInFolder: searchResult,
      advanced: ref.read(advancedModeProvider),
      syncSourceLabel: ref.read(syncSourceProvider).isSet
          ? ref.read(syncSourceProvider).label
          : '',
    );
    if (action == null || state.remote == null) return;
    final groups = targetGroups(state, loc);
    final ctrl = ref.read(paneProvider(index).notifier);
    switch (action) {
      case FileMenuAction.folderSize:
        if (context.mounted) {
          ref.read(folderSizesProvider.notifier).calculate((
            remote: state.remote!,
            path: loc.path,
          ));
        }
      case FileMenuAction.showInFolder:
        if (context.mounted) {
          await showInFolder(context, ref, index, loc, rowHeight: rowHeight);
        }
      case FileMenuAction.select:
        // Enter multi-select on touch: pick this item; the phone selection bar
        // takes over and tapping other rows toggles them.
        if (state.viewMode.byPath) {
          ctrl.toggleTreeSelect(loc.path);
        } else {
          ctrl.toggleSelect(file.name);
        }
      case FileMenuAction.open:
        // A folder opens as the pane's folder — in the tree that re-roots the
        // tree at it (expanding is the arrow, double-click, or Right).
        if (file.isDir) await ctrl.navigateTo(loc.path);
      case FileMenuAction.preview:
        if (!file.isDir && context.mounted) {
          await previewEntry(context, state, loc, ref: ref, index: index);
        }
      case FileMenuAction.share:
        if (!file.isDir && context.mounted) {
          await openFileInAnotherApp(
            context,
            ref,
            state.remote!,
            loc.parentPath,
            file,
            mode: ExternalOpenMode.share,
          );
        }
      case FileMenuAction.openExternal:
        if (!file.isDir && context.mounted) {
          await openFileInAnotherApp(
            context,
            ref,
            state.remote!,
            loc.parentPath,
            file,
          );
        }
      case FileMenuAction.openWith:
        final path = localOsPath(state.remote, loc.path);
        if (path != null && context.mounted) {
          await openInDefaultApp(context, ref, path);
        }
      case FileMenuAction.revealInFolder:
        final path = localOsPath(state.remote, loc.path);
        if (path != null && context.mounted) {
          await revealInFiles(context, ref, path);
        }
      case FileMenuAction.openTerminal:
        if (context.mounted) {
          await openTerminalAt(context, ref, (
            remote: state.remote!,
            path: loc.path,
          ));
        }
      case FileMenuAction.copyPath:
        await copyPaths(ref, state.remote!, [loc.path]);
      case FileMenuAction.showThumbnail:
        // Remembered for this session only — see thumbnailOptInProvider.
        ref
            .read(thumbnailOptInProvider.notifier)
            .allow(state.remote!.fs, loc.path);
      case FileMenuAction.checksums:
        if (context.mounted) await checksumsOf(context, ref, state, loc);
      case FileMenuAction.download:
        if (context.mounted) await downloadGroups(context, ref, state, groups);
      case FileMenuAction.copy:
        if (context.mounted) {
          stageGroups(context, ref, state.remote!, groups, loc, cut: false);
        }
      case FileMenuAction.cut:
        if (context.mounted) {
          stageGroups(context, ref, state.remote!, groups, loc, cut: true);
        }
      case FileMenuAction.paste:
        if (context.mounted) {
          await pasteInto(
            context,
            ref,
            index,
            state,
            state.remote!,
            file.isDir ? loc.path : loc.parentPath,
          );
        }
      case FileMenuAction.copyTo:
        if (context.mounted) {
          await sendGroupsToPicked(
            context,
            ref,
            index,
            srcRemote: state.remote!,
            groups: groups,
            move: false,
          );
        }
      case FileMenuAction.moveTo:
        if (context.mounted) {
          await sendGroupsToPicked(
            context,
            ref,
            index,
            srcRemote: state.remote!,
            groups: groups,
            move: true,
          );
        }
      case FileMenuAction.openInOtherPane:
        if (context.mounted) {
          await openOnOtherSide(
            context,
            ref,
            index,
            state.remote!,
            file.isDir ? loc.path : loc.parentPath,
          );
        }
      case FileMenuAction.rename:
        if (context.mounted) await _rename(context, ref, state, loc);
      case FileMenuAction.delete:
        if (context.mounted) await _delete(context, ref, state, loc, groups);
      case FileMenuAction.publicLink:
        if (context.mounted) await publicLinkFor(context, ref, state, loc);
      case FileMenuAction.compress:
        if (context.mounted) {
          await compressGroup(context, ref, state, clickedGroup(groups, loc));
        }
      case FileMenuAction.extractHere:
        if (context.mounted) {
          await extractArchiveHere(context, ref, state, loc);
        }
      case FileMenuAction.extractTo:
        if (context.mounted) await extractArchiveTo(context, ref, state, loc);
      case FileMenuAction.listArchive:
        if (context.mounted) {
          await showArchiveContentsDialog(
            context,
            ref,
            archivePath: '${state.remote!.fs}${loc.path}',
          );
        }
      // Both are offered on folder rows only (see showFileContextMenu), so the
      // target is this row's subfolder rather than the pane's current folder.
      case FileMenuAction.setSyncSource:
        if (context.mounted) {
          markSyncSource(context, ref, state.remote!, loc.path);
        }
      case FileMenuAction.syncToHere:
        if (context.mounted) {
          await runMarkedSyncInto(
            context,
            ref,
            destRemote: state.remote!,
            destPath: loc.path,
            paneIndex: index,
          );
        }
    }
  }

  Future<void> _showEmptyMenu(
    BuildContext context,
    WidgetRef ref,
    BrowserState state,
    Offset pos,
  ) async {
    if (state.remote == null) return;
    final ctrl = ref.read(paneProvider(index).notifier);
    final clip = ref.read(clipboardControllerProvider);
    final src = ref.read(syncSourceProvider);
    final undo = ref.read(undoRunningProvider)
        ? null
        : ref.read(undoHistoryProvider).firstOrNull;
    final folders = shownFolders(state);
    final parent = (remote: state.remote!, path: state.openFolder);
    final action = await showEmptyContextMenu(
      context,
      pos,
      canPaste: clip.isNotEmpty,
      undoLabel: undo?.label,
      sizesLabel: folders.isEmpty
          ? null
          : ref.read(folderSizeBatchesProvider).containsKey(parent)
          ? 'Stop calculating folder sizes'
          : 'Calculate sizes in this folder',
      canOpenTerminal: canOpenTerminal(ref, (
        remote: state.remote!,
        path: state.path,
      )),
      advanced: ref.read(advancedModeProvider),
      // Offered whenever a source is marked, even when it overlaps this folder:
      // runMarkedSyncInto refuses those and SAYS WHY. A row that silently is not
      // there teaches nothing.
      syncSourceLabel: src.isSet ? src.label : '',
    );
    if (action == null) return;
    switch (action) {
      case EmptyMenuAction.calculateSizes:
        if (context.mounted) {
          await ref
              .read(folderSizesProvider.notifier)
              .calculateAll(parent, folders);
        }
      case EmptyMenuAction.undo:
        if (context.mounted && undo != null) {
          await undoFileAction(context, ref, expected: undo);
        }
      case EmptyMenuAction.paste:
        if (context.mounted) {
          await pasteInto(
            context,
            ref,
            index,
            state,
            state.remote!,
            state.path,
          );
        }
      case EmptyMenuAction.setSyncSource:
        if (context.mounted) {
          markSyncSource(context, ref, state.remote!, state.path);
        }
      case EmptyMenuAction.syncToHere:
        if (context.mounted) {
          await runMarkedSyncInto(
            context,
            ref,
            destRemote: state.remote!,
            destPath: state.path,
            paneIndex: index,
          );
        }
      case EmptyMenuAction.newFolder:
        if (context.mounted) await createFolderIn(context, ref, index);
      case EmptyMenuAction.refresh:
        await refreshPane(ref, index);
      case EmptyMenuAction.selectAll:
        ctrl.selectAll();
      case EmptyMenuAction.openTerminal:
        if (context.mounted) {
          await openTerminalAt(context, ref, (
            remote: state.remote!,
            path: state.path,
          ));
        }
    }
  }

  // ── handlers ─────────────────────────────────────────────────────────────────

  Future<void> _rename(
    BuildContext context,
    WidgetRef ref,
    BrowserState state,
    EntryLoc loc,
  ) async {
    if (state.remote == null) return;
    await renameEntry(context, ref, index, state.remote!, loc);
  }

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    BrowserState state,
    EntryLoc loc,
    List<EntryGroup> groups,
  ) async {
    if (state.remote == null) return;
    await deleteGroups(
      context,
      ref,
      index,
      state.remote!,
      groups,
      listing: (folder) =>
          folder == loc.parentPath ? loc.siblings : state.childrenOf(folder),
    );
  }
}

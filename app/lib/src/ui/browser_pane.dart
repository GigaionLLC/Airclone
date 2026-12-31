import '../state/thumbnail_disk.dart' show kNotOnDisk;
import 'browser_transfer_actions.dart';
import 'network_stream_dialog.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../rclone/models/job.dart';
import '../rclone/models/remote.dart';

import 'package:airclone_rc/airclone_rc.dart';

import '../state/open_external.dart' show ExternalOpenMode;
import '../state/advanced_mode.dart';
import '../state/archive_command.dart';
import '../state/browser_controller.dart';
import '../state/clipboard_controller.dart';
import '../state/cloud_placeholder.dart';
import '../state/engine_controller.dart';
import '../state/file_undo.dart';
import '../state/folder_sizes.dart';
import 'folder_size_cell.dart';
import 'undo_action.dart';
import '../state/host_platform.dart';
import '../state/remote_features.dart';
import '../state/remotes_provider.dart';
import '../state/sync_source.dart';
import '../state/thumbnail_prefs.dart';
import '../state/thumbnail_reload.dart';
import '../state/thumbnail_rule.dart';
import '../state/thumbnail_service.dart';
import 'add_remote_dialog.dart';
import 'archive_dialogs.dart';
import 'column_header.dart';
import 'commands/archive_actions.dart';
import 'commands/entry_target.dart';
import 'commands/file_actions.dart';
import 'commands/open_terminal_action.dart';
import 'commands/split_commands.dart' show openOnOtherSide;
import 'commands/thumbnail_commands.dart';
import 'context_menu.dart';
import 'file_grid.dart';
import 'file_icon.dart';
import 'file_row.dart';
import 'folder_tools.dart';
import 'inspector_panel.dart';
import 'big_folder_notice.dart';
import 'big_folder_scroll.dart';
import 'listing_notices.dart';
import 'media_gallery.dart';
import 'native_drag.dart';
import 'new_folder_action.dart';
import 'open_external_action.dart';
import 'pane_drag.dart';
import 'pane_search_box.dart';
import 'paste_action.dart';
import 'path_bar.dart';
import 'storage_breakdown.dart';
import 'sync_here_action.dart';
import 'home_view.dart';
import 'console_pane.dart';
import 'tab_strip.dart';
import 'layout_kit/text_size.dart';
import 'shell/pane_sides.dart';
import 'theme/tokens.dart';
import 'touch.dart';
import 'tree_view.dart';
import 'with_console.dart';

export 'commands/file_actions.dart' show runAdvancedTransfer;

/// Builds the [ThumbRequest] for a single file, or null when it isn't
/// thumbnailable (a directory, an unsupported kind, or no engine/remote).
/// Shared by the per-tile builder and "Load all" so both derive the identical
/// URL + cache key. Whether it may be downloaded is for [ThumbRule] to say, which
/// the thumbnail service asks before it reads anything.
ThumbRequest? buildThumbRequest(
  BrowserState state,
  RcloneClient? client,
  RcloneFile f, {
  int size = kThumbPx,

  /// Paths the user has explicitly allowed to hydrate — see
  /// [thumbnailOptInProvider]. Passed in rather than read here so this stays a
  /// plain function the callers can test.
  Set<String> hydrationAllowed = const {},
}) {
  final remote = state.remote;
  if (remote == null || client == null || f.isDir || !isThumbnailable(f)) {
    return null;
  }
  final within = joinPath(state.path, f.name);
  final oref = client.objectRef(remote.fs, within);
  String key(int px) => thumbCacheKey(remote.fs, f.path, f.modTime, f.size, px);
  return ThumbRequest(
    url: oref.url,
    headers: oref.headers,
    cacheKey: key(size),
    twinKey: key(size == kThumbPx ? kLargeThumbPx : kThumbPx),
    cacheSecret: remote.temporary ? kNotOnDisk : remote.name,
    size: size,
    isVideo: isVideoThumbnailable(f),
    source: thumbSourceOf(
      remote,
      within,
      f,
      asked: hydrationAllowed.contains(
        ThumbnailOptIn.keyFor(remote.fs, within),
      ),
    ),
  );
}

/// What the rule needs to know about [f], which is at [path] in [remote].
///
/// Online-only matters most: fetching the bytes of a cloud placeholder silently
/// downloads the whole file from Proton/OneDrive/iCloud "Files On-Demand". See
/// cloud_placeholder.dart.
ThumbSource thumbSourceOf(
  Remote remote,
  String path,
  RcloneFile f, {
  bool asked = false,
}) => ThumbSource(
  place: thumbPlaceOf(remote),
  local: isOnThisMachine(remote),
  video: isVideoThumbnailable(f),
  kind: thumbKindOf(f),
  size: f.size,
  onlineOnly: wouldHydrateOnRead(remote, path, entry: f),
  asked: asked,
);

/// One of the two dual-pane browsers. [index] 0 = A (left), 1 = B (right).
///
/// When [showToolbar] is false the address/command bar is omitted — the OS
/// skins hoist it to a full-width band above the sidebar (see [PaneToolbar]),
/// so the pane renders content only.
///
/// When [showTabs] is false the pane's own multi-tab strip is suppressed — the
/// phone shell renders a touch-sized [PaneTabStrip] in its slim header instead,
/// so it must not be drawn twice.
class BrowserPane extends ConsumerWidget {
  const BrowserPane({
    super.key,
    required this.index,
    this.showToolbar = true,
    this.showTabs = true,
  });
  final int index;
  final bool showToolbar;
  final bool showTabs;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AircloneTheme.of(context);
    final state = ref.watch(paneProvider(index));
    final active = ref.watch(activePaneProvider) == index;

    // A console tab renders the command console instead of the folder view (and
    // hides the folder toolbar). Guard the index — tabs can be mid-rebuild.
    final tabs = state.tabs;
    final activeTab = (state.activeTab >= 0 && state.activeTab < tabs.length)
        ? tabs[state.activeTab]
        : null;
    final isConsole = activeTab != null && activeTab.kind == PaneKind.console;

    // On pointer DOWN, and not a tap: a row or a button wins the tap for itself,
    // and the pane would stay inactive while its file is selected. Delete, cut
    // and rename act on the active pane, so they would hit the other side.
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => ref.read(activePaneProvider.notifier).state = index,
      child: Container(
        color: c.surface,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Keep the strip when the SOLE tab is a console — otherwise there's
            // no on-screen affordance to switch back to (or add) a browser tab.
            if (showTabs && (state.tabs.length > 1 || isConsole))
              PaneTabStrip(index: index),
            if (isConsole && paneHasClose(context))
              _HeadLine(paneHeadLine(context, ref, index)),
            if (isConsole)
              Expanded(
                // Key by console id so switching console tabs gets a fresh state
                // (draft input) instead of reusing the previous tab's.
                child: ConsolePane(
                  key: ValueKey(activeTab.consoleId),
                  consoleId: activeTab.consoleId,
                ),
              )
            else ...[
              if (showToolbar) ...[
                _PaneToolbar(index: index, active: active, state: state),
                _HeadLine(paneHeadLine(context, ref, index)),
              ],
              Expanded(
                child: WithConsole(
                  pane: index,
                  files: state.remote == null
                      ? Column(
                          children: [
                            PaneNote(index: index),
                            Expanded(child: _empty(context, ref, c)),
                          ],
                        )
                      : NativePaneDropRegion(
                          // In-app drag → copy into this pane (its listing is
                          // loaded, so collisions are detected without a re-list).
                          onDrop: (data) => dropOnto(
                            context,
                            ref,
                            index,
                            data,
                            state.remote!,
                            state.path,
                            knownNames: state.knownNames,
                            destinationPartial: state.isBigFolderIncomplete,
                          ),
                          // OS files dragged in from Explorer/Finder → upload.
                          onOsDrop: () => (
                            paths: (paths) => uploadLocal(
                              context,
                              ref,
                              paths,
                              state.remote!,
                              state.path,
                              destinationPartial: state.isBigFolderIncomplete,
                            ),
                            // A browser drop carries bytes and never a path, and
                            // used to vanish after showing a copy badge.
                            data: (file) => uploadDroppedBytes(
                              context,
                              ref,
                              file,
                              state.remote!,
                              state.path,
                            ),
                          ),
                          // Auto-scroll the list while dragging near its edges.
                          scrollController: ref.watch(
                            paneScrollProvider(index),
                          ),
                          highlightColor: c.primary,
                          child: GestureDetector(
                            behavior: HitTestBehavior.translucent,
                            onSecondaryTapUp: (d) => _showEmptyMenu(
                              context,
                              ref,
                              state,
                              d.globalPosition,
                            ),
                            // Touch: long-press on empty space = the folder menu
                            // (rows win the gesture arena with their own handler).
                            onLongPressStart: (d) => _showEmptyMenu(
                              context,
                              ref,
                              state,
                              d.globalPosition,
                            ),
                            child: _body(context, ref, state, highlight: false),
                          ),
                        ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _empty(BuildContext context, WidgetRef ref, AircloneColors c) {
    // Only show first-run onboarding once we KNOW there are zero configured
    // remotes (loaded + empty) — never flash it while the list is still loading.
    final remotesAsync = ref.watch(remotesProvider);
    final engineReady = ref.watch(
      engineControllerProvider.select((e) => e.phase == EnginePhase.ready),
    );
    final noRemotes =
        engineReady &&
        // Not the empty list from before the engine ran.
        !remotesAsync.isReloading &&
        remotesAsync.hasValue &&
        (remotesAsync.value?.isEmpty ?? true);
    if (!noRemotes) {
      // The pane's Home (Explorer Home / Finder Recents): favorites, recents,
      // drives, and cloud remotes as quick-access tiles.
      return HomeView(
        index: index,
        onOpen: (remote, path) =>
            ref.read(paneProvider(index).notifier).open(remote, path: path),
      );
    }
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: Padding(
          padding: const EdgeInsets.all(Space.x5),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.cloud_sync_outlined, size: 44, color: c.primary),
              const SizedBox(height: Space.x3),
              Text(
                'Connect your first remote',
                style: TextStyle(
                  color: c.text,
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: Space.x2),
              Text(
                'Link a cloud storage — Google Drive, S3, Dropbox, OneDrive and '
                '70+ more — to browse and sync it here. Your local drives are '
                'already listed in the sidebar.',
                textAlign: TextAlign.center,
                style: TextStyle(color: c.textMuted, fontSize: 13, height: 1.4),
              ),
              const SizedBox(height: Space.x4),
              FilledButton.icon(
                onPressed: () => showAddRemoteDialog(context),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Add a remote'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _body(
    BuildContext context,
    WidgetRef ref,
    BrowserState state, {
    required bool highlight,
  }) {
    final c = AircloneTheme.of(context);
    final ctrl = ref.read(paneProvider(index).notifier);
    final search = state.search;
    final inResults = search.inSubfolders;
    // Pull-to-refresh (touch only): make the scrollables always-scrollable so a
    // short/empty listing still pulls, and turn the error/empty message into a
    // scrollable so it can be pulled to retry too. Desktop keeps its defaults.
    final physics = isTouchPrimary
        ? const AlwaysScrollableScrollPhysics()
        : null;
    // The tree's rows, flattened once per build. Under a filter an expanded
    // folder with a matching descendant stays even when its own name does not
    // match, so "nothing to show" is judged on the rows, not on the root.
    final isTree = state.viewMode.byPath;
    final treeRows = isTree
        ? flattenTree(
            rootPath: state.path,
            rootEntries: state.entries,
            tree: state.tree,
            filter: state.filter,
          )
        : const <TreeRow>[];
    final nothingToShow = isTree
        ? treeRows.isEmpty
        : state.visibleEntries.isEmpty;
    // Full-screen spinner only when there is nothing to show yet. A
    // pull-to-refresh over an existing listing keeps the list on screen (state
    // retains the old entries until the reload lands), so the RefreshIndicator's
    // own inline spinner stays mounted instead of the content blanking out.
    final initialLoad = state.loading && nothingToShow;
    // Nothing was listed, so the error is all there is to show. A refresh that
    // failed over a listing keeps the rows, under [staleListingBar].
    final failed = state.error != null && !state.isStale;
    Widget content;
    if (inResults) {
      content = SearchResultsList(
        state: state,
        physics: physics,
        onOpen: (h) => h.entry.isDir
            ? ctrl.navigateTo(h.absPath)
            : previewEntry(
                context,
                state,
                searchHitLoc(ref, index, h),
                ref: ref,
                index: index,
              ),
        onPreview: (h) => h.entry.isDir
            ? ctrl.navigateTo(h.absPath)
            : previewEntry(
                context,
                state,
                searchHitLoc(ref, index, h),
                ref: ref,
                index: index,
              ),
        onSelect: (h) => ctrl.selectHit(search.isSelected(h) ? null : h),
        onRestoreSelected: ctrl.selectHit,
        onContextMenu: (h, pos) => _showFileMenu(
          context,
          ref,
          state,
          searchHitLoc(ref, index, h),
          pos,
          searchResult: true,
        ),
      );
    } else if (initialLoad) {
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
        // "Empty folder" is a claim, and over a crypt remote holding the wrong
        // key it is a false one: rclone returned an empty list because it could
        // not decrypt a single name, not because there is nothing there. Say
        // which of the two happened.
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

      // Build a thumbnail request for an image OR video when thumbnails are on
      // for this remote — shared by the grid and media views.
      ThumbRequest? thumbReqFor(RcloneFile f) {
        if (!thumbsOn) return null;
        final request = buildThumbRequest(
          state,
          client,
          f,
          hydrationAllowed: ref.watch(thumbnailOptInProvider),
        );
        // An online-only file is marked by its icon here, so it keeps that.
        final source = request?.source;
        return source != null && source.onlineOnly && !source.asked
            ? null
            : request;
      }

      // Where an entry of the FLAT listing lives: the pane's folder.
      EntryLoc flatLoc(RcloneFile f) => EntryLoc(
        parentPath: state.path,
        file: f,
        siblings: state.entries,
        visibleSiblings: state.beside(f),
      );

      // Open the immersive Quick Look on [f], navigable across the listing.
      void quickLook(RcloneFile f) =>
          previewEntry(context, state, flatLoc(f), ref: ref, index: index);

      switch (state.viewMode) {
        case ViewMode.grid || ViewMode.gallery:
          content = FileGrid(
            entries: visible,
            state: state,
            remote: state.remote!,
            gridSize: state.gridSize,
            onOpen: (f) => ctrl.enterDir(f),
            onToggle: (f) => ctrl.toggleSelect(f.name),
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
            folderPreviews: ref
                .watch(thumbnailPrefsProvider)
                .showsFolderPictures(state.remote!),
            physics: physics,
          );
        case ViewMode.media:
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
        case ViewMode.list:
          final selectionMode = isTouchPrimary && state.selected.isNotEmpty;
          final widths = ref.watch(columnWidthsProvider);
          content = LayoutBuilder(
            builder: (_, box) {
              final fits = detailColumnsIn(box.maxWidth, widths);
              return ListView.builder(
                controller: ref.watch(paneScrollProvider(index)),
                physics: physics,
                itemCount: visible.length,
                itemBuilder: (_, i) {
                  final f = visible[i];
                  final selected = state.isSelected(f.name);
                  return FileRow(
                    showDetails: fits.size,
                    showModified: fits.modified,
                    file: f,
                    selected: selected,
                    selectionMode: selectionMode,
                    // Marked in the LIST, not discovered on click. The same probe
                    // buildThumbRequest already runs per row, so this costs nothing
                    // extra - it was simply never surfaced.
                    // Folders too: a cloud provider marks a whole directory
                    // dataless when its contents are not on this device, and a
                    // folder that would pull down gigabytes on entry is exactly
                    // what a user wants to see before clicking it.
                    onlineOnly:
                        state.remote != null &&
                        wouldHydrateOnRead(
                          state.remote!,
                          state.path.isEmpty
                              ? f.name
                              : '${state.path}/${f.name}',
                          entry: f,
                        ),
                    // Dragging a selected row carries the whole selection.
                    dragData: PaneDragData(
                      state.remote!,
                      state.path,
                      selected ? state.selectedEntries : <RcloneFile>[f],
                    ),
                    onOpen: () => ctrl.enterDir(f),
                    onToggle: () => ctrl.toggleSelect(f.name),
                    onPreview: () => quickLook(f),
                    onContextMenu: (pos) =>
                        _showFileMenu(context, ref, state, flatLoc(f), pos),
                    onDropInto: (data) => dropOnto(
                      context,
                      ref,
                      index,
                      data,
                      state.remote!,
                      joinPath(state.path, f.name),
                    ),
                  );
                },
              );
            },
          );
        // No layout that draws its files here offers the columns or the gallery.
        case ViewMode.tree || ViewMode.columns:
          // Every callback resolves the row's folder from the ROW — the tree
          // holds many folders' listings at once and `state.path` is only the
          // root, so building from it would recreate the v0.5.0 stale-path
          // bug three levels down.
          content = TreeView(
            index: index,
            state: state,
            rows: treeRows,
            paneRemote: state.remote!,
            scrollController: ref.watch(paneScrollProvider(index)),
            physics: physics,
            onPreview: (row) => previewEntry(
              context,
              state,
              treeLoc(state, row),
              ref: ref,
              index: index,
            ),
            onContextMenu: (row, pos) =>
                _showFileMenu(context, ref, state, treeLoc(state, row), pos),
            onDropInto: (row, data) =>
                dropOnto(context, ref, index, data, state.remote!, row.path),
            onDeleteKey: ({required forGood}) =>
                deleteSelection(context, ref, index, forGood: forGood),
            onRenameKey: () => renameSelection(context, ref, index),
            onClipKey: ({required bool cut}) =>
                stageSelection(context, ref, index, cut: cut),
          );
      }
    }
    // On touch, wrap the listing in a pull-to-refresh — except while the initial
    // spinner is up (nothing to pull yet; a refresh over content stays wrapped so
    // its inline spinner shows).
    final body = isTouchPrimary && (inResults || !initialLoad)
        ? RefreshIndicator(
            onRefresh: () => refreshPane(ref, index),
            child: content,
          )
        : content;
    // The search line shows while the search is engaged in any way; the
    // "Search subfolders for ..." row while This folder has a query.
    final showStrip = inResults || search.open || state.filter.isNotEmpty;
    final offerSubfolders = !inResults && state.filter.trim().isNotEmpty;
    return Container(
      decoration: highlight
          ? BoxDecoration(
              border: Border.all(color: c.primary, width: 2),
              color: c.primary.withValues(alpha: 0.04),
            )
          : null,
      child: Column(
        children: [
          if (showStrip) SearchStrip(index: index, state: state),
          if (!inResults &&
              !initialLoad &&
              !failed &&
              (state.viewMode == ViewMode.list || state.viewMode.byPath))
            ColumnHeader(
              sortKey: state.sortKey,
              ascending: state.ascending,
              onSort: ctrl.setSort,
              detailsFrom: state.viewMode.byPath ? kTreeDetailsMinWidth : 0,
            ),
          // Partial hiding is the quieter half of the same failure: the folder
          // lists, nothing looks wrong, and some entries are simply absent.
          if (!inResults &&
              state.hiddenUndecryptable > 0 &&
              state.visibleEntries.isNotEmpty)
            hiddenNamesBanner(c, state.hiddenUndecryptable),
          if (!inResults) ?quickConnectBar(context, ref, state.remote),
          if (!inResults && state.isStale)
            staleListingBar(context, ref, index, state),
          if (!inResults) BigFolderNotice(pane: index),
          Expanded(
            child: BigFolderScroll(pane: index, child: body),
          ),
          ?googleSignInBar(context, ref, state.remote),
          if (offerSubfolders)
            SearchSubfoldersRow(
              query: state.filter,
              onTap: () => ctrl.setSearchScope(SearchScope.subfolders),
            ),
        ],
      ),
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

  // ── context-menu dispatch ────────────────────────────────────────────────────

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

// ── where an entry lives, and what a selection is ────────────────────────────

// ── selection-driven verbs (toolbar, keyboard) ───────────────────────────────

/// Width for a toolbar search/filter field in a row [avail] px wide. The OS
/// skins dock a wide search that shrinks (but stays usable) as the pane
/// narrows so it never crowds out the breadcrumb; Airclone keeps its fixed
/// compact filter box (its look is unchanged).
double _searchWidth(double avail, {required bool alwaysVisible}) =>
    alwaysVisible ? (avail * 0.28).clamp(120.0, 220.0) : 150.0;

/// The line under the toolbar of a pane.
class _HeadLine extends StatelessWidget {
  const _HeadLine(this.line);
  final BorderSide line;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: line.color,
    child: SizedBox(height: line.width),
  );
}

/// A Finder/Adwaita-style segmented view switcher — three icon cells
/// (List · Icons · Gallery) with the active one highlighted. Pure presentation:
/// the caller passes its own pane's [mode] + [onChanged] so it stays
/// dual-pane-safe (no Riverpod reads inside). Grid icon-size stays in the
/// "View" menu — tapping Icons just switches mode, preserving the saved size.
class _ViewSegmented extends StatelessWidget {
  const _ViewSegmented({
    required this.mode,
    required this.onChanged,
    required this.c,
  });
  final ViewMode mode;
  final ValueChanged<ViewMode> onChanged;
  final AircloneColors c;

  // Not const: the touch gate is a runtime value. Desktop only for the tree —
  // the controller never enters tree mode on touch, so a segment there would
  // be a button that does nothing visible.
  static final _segments = <(ViewMode, IconData, String)>[
    (ViewMode.list, Icons.format_list_bulleted, 'List'),
    (ViewMode.grid, Icons.grid_view_rounded, 'Icons'),
    (ViewMode.media, Icons.photo_library_outlined, 'Gallery'),
    if (!isTouchPrimary) (ViewMode.tree, Icons.account_tree_outlined, 'Tree'),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 28,
      margin: const EdgeInsets.symmetric(horizontal: Space.x1),
      decoration: BoxDecoration(
        border: Border.all(color: c.border),
        borderRadius: BorderRadius.circular(Radii.md),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < _segments.length; i++) ...[
            if (i > 0) Container(width: 1, height: 28, color: c.border),
            Tooltip(
              message: _segments[i].$3,
              child: InkWell(
                onTap: () => onChanged(_segments[i].$1),
                child: Container(
                  color: mode == _segments[i].$1
                      ? c.primary.withValues(alpha: 0.14)
                      : null,
                  padding: const EdgeInsets.symmetric(
                    horizontal: Space.x2,
                    vertical: 4,
                  ),
                  child: Icon(
                    _segments[i].$2,
                    size: 15,
                    color: mode == _segments[i].$1 ? c.primary : c.textMuted,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The active pane's toolbar hoisted to a full-width band, for the OS skins
/// that put their toolbar across the top above the sidebar (Explorer/Finder)
/// rather than beside it. Reads the same pane state [BrowserPane] does, so the
/// hoisted bar and the (toolbar-less) pane below it stay in lock-step.
class PaneToolbar extends ConsumerWidget {
  const PaneToolbar({super.key, required this.index});
  final int index;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AircloneTheme.of(context);
    final state = ref.watch(paneProvider(index));
    final active = ref.watch(activePaneProvider) == index;
    // A console tab has no folder toolbar — the hoisted OS-skin band must hide
    // too (BrowserPane hides its own inline toolbar for consoles), or a dead
    // path bar + disabled verbs float above the console.
    final tabs = state.tabs;
    final isConsole =
        state.activeTab >= 0 &&
        state.activeTab < tabs.length &&
        tabs[state.activeTab].kind == PaneKind.console;
    if (isConsole) return const SizedBox.shrink();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _PaneToolbar(index: index, active: active, state: state, hoisted: true),
        Divider(height: 1, color: c.border),
      ],
    );
  }
}

/// The per-pane header — two Explorer-style rows: an **address row** (nav +
/// breadcrumb path + filter) and a **command bar** (New · Cut/Copy/Paste ·
/// Rename · Delete · Sort ▾ · View ▾).
class _PaneToolbar extends ConsumerWidget {
  const _PaneToolbar({
    required this.index,
    required this.active,
    required this.state,
    this.hoisted = false,
  });
  final int index;
  final bool active;
  final BrowserState state;

  /// True only for the full-width band hoisted above the sidebar (the public
  /// [PaneToolbar] wrapper). The Finder single-row layout is gated on this so a
  /// narrow per-pane toolbar (dual-pane) never collapses to one row.
  final bool hoisted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AircloneTheme.of(context);
    final chrome = AircloneTheme.chromeOf(context);
    final unified = chrome.unifiedToolbar && hoisted;
    return Container(
      // Finder's unified bar reads as one flat surface, not a raised band.
      color: unified ? c.surface : (active ? c.surfaceRaised : c.surface),
      child: unified
          ? _unifiedRow(context, ref, c)
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _addressRow(context, ref, c),
                Divider(height: 1, color: c.border),
                _commandRow(context, ref, c),
              ],
            ),
    );
  }

  /// Narrower than this the second row has its commands in a menu, and with that
  /// the room for the search.
  static const double _narrow = 600;

  /// Narrower than this Forward and Refresh are only keys.
  static const double _tight = 420;

  // ── Row 1: nav + breadcrumb path + filter ────────────────────────────────
  Widget _addressRow(BuildContext context, WidgetRef ref, AircloneColors c) {
    final ctrl = ref.read(paneProvider(index).notifier);
    final chrome = AircloneTheme.chromeOf(context);
    final segs = state.segments;
    return SizedBox(
      height: 38,
      child: LayoutBuilder(
        builder: (context, cons) {
          final tight = cons.maxWidth < _tight;
          final searchW = _searchWidth(
            cons.maxWidth,
            alwaysVisible: chrome.searchAlwaysVisible,
          );
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.x2),
            child: Row(
              children: [
                IconButton(
                  onPressed: ctrl.canBack ? ctrl.back : null,
                  icon: const Icon(Icons.arrow_back, size: 15),
                  tooltip: 'Back (Alt+←)',
                  visualDensity: VisualDensity.compact,
                ),
                if (!tight)
                  IconButton(
                    onPressed: ctrl.canForward ? ctrl.forward : null,
                    icon: const Icon(Icons.arrow_forward, size: 15),
                    tooltip: 'Forward (Alt+→)',
                    visualDensity: VisualDensity.compact,
                  ),
                IconButton(
                  onPressed: segs.isEmpty ? null : ctrl.up,
                  icon: const Icon(Icons.arrow_upward, size: 15),
                  tooltip: 'Up (Alt+↑)',
                  visualDensity: VisualDensity.compact,
                ),
                if (!tight)
                  IconButton(
                    onPressed: state.remote == null
                        ? null
                        : () => refreshPane(ref, index),
                    icon: const Icon(Icons.refresh, size: 15),
                    tooltip: 'Refresh',
                    visualDensity: VisualDensity.compact,
                  ),
                IconButton(
                  onPressed: ctrl.newTab,
                  icon: const Icon(Icons.add, size: 15),
                  tooltip: 'New tab (Ctrl+T)',
                  visualDensity: VisualDensity.compact,
                ),
                Expanded(
                  child: _splitAndPath(
                    context,
                    ref,
                    ctrl,
                    home: state.remote != null && cons.maxWidth < _narrow,
                  ),
                ),
                if (state.remote != null && cons.maxWidth >= _narrow)
                  SizedBox(
                    width: searchW,
                    child: PaneSearchBox(index: index),
                  ),
                // Beside the search; without that it is beside the path.
                if (state.remote != null && cons.maxWidth >= _narrow)
                  _homeButton(ctrl),
                if (paneHasClose(context)) PaneCloseButton(index: index),
              ],
            ),
          );
        },
      ),
    );
  }

  /// How wide the button for Home is, and the one for Split without its word.
  static double get _button => isTouchPrimary ? 40 : 32;

  Widget _homeButton(BrowserController ctrl) => IconButton(
    tooltip: 'Home',
    onPressed: ctrl.clear,
    icon: const Icon(Icons.home_outlined, size: 16),
    visualDensity: VisualDensity.compact,
  );

  /// Split and the path. For the name of the place to be there whole, the word
  /// goes, and Home, which the menu has too. The pencil in the path goes before.
  Widget _splitAndPath(
    BuildContext context,
    WidgetRef ref,
    BrowserController ctrl, {
    required bool home,
  }) => LayoutBuilder(
    builder: (context, box) {
      final split = paneHasSplitButton(context, ref, index);
      final least = PathBar.leastWidth(context, state.remote, state.path);
      var room = box.maxWidth - Space.x1;
      final word = PaneSplitButton.widthOf(context);
      final named = split && room - word - (home ? _button : 0) >= least;
      if (split) room -= named ? word : _button;
      return Row(
        children: [
          if (split) PaneSplitButton(word: named),
          const SizedBox(width: Space.x1),
          Expanded(
            child: PathBar(
              remote: state.remote,
              path: state.path,
              onSegment: ctrl.goToSegment,
              onNavigate: ctrl.navigateTo,
              editRequestTick: ref.watch(pathEditRequestProvider(index)),
              muted: paneInUse(context, ref, index) == false,
            ),
          ),
          if (home && room - _button >= least) _homeButton(ctrl),
        ],
      );
    },
  );

  // ── Row 2: command bar (file verbs + Sort/View menus) ────────────────────
  Widget _commandRow(BuildContext context, WidgetRef ref, AircloneColors c) {
    final ctrl = ref.read(paneProvider(index).notifier);
    final ready = ref.watch(
      engineControllerProvider.select((e) => e.phase == EnginePhase.ready),
    );
    final hasRemote = ready && state.remote != null;
    final hasSel = ready && state.hasSelection;
    final oneSel = ready && state.selectionCount == 1;
    final clipFull = ready && ref.watch(clipboardControllerProvider).isNotEmpty;
    final other = ref.watch(paneProvider(index == 0 ? 1 : 0));
    final chrome = AircloneTheme.chromeOf(context);

    return SizedBox(
      height: 38,
      child: LayoutBuilder(
        builder: (context, cons) {
          // Collapse the file verbs into a ⋯ overflow when the bar is too narrow
          // to show them inline — otherwise they hide behind a non-obvious
          // horizontal scroll and read as "missing".
          if (cons.maxWidth < _narrow) {
            return _compactCommandBar(
              context,
              ref,
              c,
              hasRemote: hasRemote,
              hasSel: hasSel,
              oneSel: oneSel,
              clipFull: clipFull,
              other: other,
              counts: cons.maxWidth >= _tight,
            );
          }
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.x1),
            child: Row(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        if (chrome.newButtonLabel != null)
                          _cmdLabeled(
                            c,
                            Icons.add,
                            chrome.newButtonLabel!,
                            enabled: hasRemote,
                            onTap: () => _newFolder(context, ref),
                          )
                        else
                          _cmd(
                            c,
                            Icons.create_new_folder_outlined,
                            'New folder',
                            enabled: hasRemote,
                            onTap: () => _newFolder(context, ref),
                          ),
                        _sep(c),
                        _cmd(
                          c,
                          Icons.content_cut,
                          'Cut',
                          enabled: hasSel,
                          onTap: () => _clip(context, ref, cut: true),
                        ),
                        _cmd(
                          c,
                          Icons.copy_outlined,
                          'Copy',
                          enabled: hasSel,
                          onTap: () => _clip(context, ref, cut: false),
                        ),
                        _cmd(
                          c,
                          Icons.content_paste,
                          'Paste',
                          enabled: clipFull && hasRemote,
                          onTap: () => _paste(context, ref),
                        ),
                        _sep(c),
                        _cmd(
                          c,
                          Icons.drive_file_rename_outline,
                          'Rename',
                          enabled: oneSel,
                          onTap: () => _rename(context, ref),
                        ),
                        _cmd(
                          c,
                          Icons.delete_outline,
                          'Delete',
                          enabled: hasSel,
                          danger: true,
                          onTap: () => _delete(context, ref),
                        ),
                        // WEB ONLY, and next to the commands rather than in
                        // the Tools menu. "Upload file..." already existed
                        // three clicks deep, and a user who cannot drag and
                        // drop had no way to find it; download had no button
                        // at all outside the details panel. Everywhere else
                        // these words mean a copy between two remotes the host
                        // can already see, which is what Copy and Paste are.
                        if (HostPlatform.isWeb) ...[
                          _sep(c),
                          _cmd(
                            c,
                            Icons.upload_file_outlined,
                            'Upload',
                            enabled: hasRemote,
                            onTap: () => uploadFromBrowser(
                              context,
                              ref,
                              state.remote!,
                              state.path,
                            ),
                          ),
                          _cmd(
                            c,
                            Icons.download_outlined,
                            'Download',
                            enabled: hasSel,
                            onTap: () => _downloadSelected(context, ref, state),
                          ),
                        ],
                        _sep(c),
                        _sortMenu(context, ref, c),
                        // OS skins get the segmented List·Icons·Gallery switcher; the
                        // "View" menu stays alongside for icon-size + Thumbnails.
                        if (chrome.segmentedViewSwitcher) ...[
                          _ViewSegmented(
                            mode: state.viewMode,
                            onChanged: ctrl.setViewMode,
                            c: c,
                          ),
                          _viewMenu(context, ref, c),
                        ] else
                          _viewMenu(context, ref, c),
                        _sep(c),
                        _toolsMenu(context, ref, c),
                      ],
                    ),
                  ),
                ),
                if (hasSel) ...[
                  Text(
                    '${state.selectionCount} selected',
                    style: TextStyle(
                      color: c.primary,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  _cmd(
                    c,
                    Icons.copy_all,
                    'Copy to the other side',
                    enabled: other.remote != null,
                    onTap: () => _transferToOther(context, ref, JobType.copy),
                  ),
                  _cmd(
                    c,
                    Icons.drive_file_move_outline,
                    'Move to the other side',
                    enabled: other.remote != null,
                    onTap: () => _transferToOther(context, ref, JobType.move),
                  ),
                  _cmd(
                    c,
                    Icons.sync,
                    'Copy / Move / Sync selection… (filters · dry-run)',
                    enabled: hasSel,
                    onTap: () => runAdvancedTransfer(context, ref, index),
                  ),
                  _cmd(
                    c,
                    Icons.close,
                    'Clear selection',
                    enabled: true,
                    onTap: ctrl.clearSelection,
                  ),
                ],
                // Explorer pins a "Details" pane toggle at the far right.
                if (chrome.showDetailsToggle)
                  _cmdLabeled(
                    c,
                    Icons.view_sidebar_outlined,
                    'Details',
                    enabled: true,
                    onTap: () => ref
                        .read(inspectorVisibleProvider.notifier)
                        .update((v) => !v),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  /// The narrow-pane command bar: a couple of inline essentials (New + the view
  /// switcher) plus a ⋯ overflow holding every remaining verb, so nothing is
  /// hidden behind a side-scroll when the pane is too small.
  Widget _compactCommandBar(
    BuildContext context,
    WidgetRef ref,
    AircloneColors c, {
    required bool hasRemote,
    required bool hasSel,
    required bool oneSel,
    required bool clipFull,
    required BrowserState other,
    required bool counts,
  }) {
    final ctrl = ref.read(paneProvider(index).notifier);
    final chrome = AircloneTheme.chromeOf(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.x1),
      child: Row(
        children: [
          if (chrome.newButtonLabel != null)
            _cmdLabeled(
              c,
              Icons.add,
              chrome.newButtonLabel!,
              enabled: hasRemote,
              onTap: () => _newFolder(context, ref),
            )
          else
            _cmd(
              c,
              Icons.create_new_folder_outlined,
              'New folder',
              enabled: hasRemote,
              onTap: () => _newFolder(context, ref),
            ),
          if (chrome.segmentedViewSwitcher) ...[
            _ViewSegmented(
              mode: state.viewMode,
              onChanged: ctrl.setViewMode,
              c: c,
            ),
            _viewMenu(context, ref, c),
          ] else
            _viewMenu(context, ref, c),
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) => !hasRemote || box.maxWidth < 80
                  ? const SizedBox()
                  : Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 220),
                        child: PaneSearchBox(index: index),
                      ),
                    ),
            ),
          ),
          if (hasSel && counts)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.x1),
              child: Text(
                '${state.selectionCount} selected',
                style: TextStyle(
                  color: c.primary,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          _overflowMenu(
            context,
            ref,
            c,
            hasRemote: hasRemote,
            hasSel: hasSel,
            oneSel: oneSel,
            clipFull: clipFull,
            other: other,
          ),
          if (chrome.showDetailsToggle)
            _cmdLabeled(
              c,
              Icons.view_sidebar_outlined,
              'Details',
              enabled: true,
              onTap: () =>
                  ref.read(inspectorVisibleProvider.notifier).update((v) => !v),
            ),
        ],
      ),
    );
  }

  // ── Finder unified toolbar: a single row (hoisted full-width band only) ──
  // Back/Fwd · breadcrumb title · view switcher · size/sort menus · ⋯ overflow
  // (file verbs) · search. Only built when chrome.unifiedToolbar && hoisted, so
  // a narrow dual-pane never renders it.
  Widget _unifiedRow(BuildContext context, WidgetRef ref, AircloneColors c) {
    final ctrl = ref.read(paneProvider(index).notifier);
    final hasRemote = state.remote != null;
    final hasSel = state.hasSelection;
    final oneSel = state.selectionCount == 1;
    final clipFull = ref.watch(clipboardControllerProvider).isNotEmpty;
    final other = ref.watch(paneProvider(index == 0 ? 1 : 0));
    return SizedBox(
      height: 44,
      child: LayoutBuilder(
        builder: (context, cons) {
          final searchW = _searchWidth(cons.maxWidth, alwaysVisible: true);
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.x2),
            child: Row(
              children: [
                IconButton(
                  onPressed: ctrl.canBack ? ctrl.back : null,
                  icon: const Icon(Icons.arrow_back, size: 15),
                  tooltip: 'Back (Alt+←)',
                  visualDensity: VisualDensity.compact,
                ),
                IconButton(
                  onPressed: ctrl.canForward ? ctrl.forward : null,
                  icon: const Icon(Icons.arrow_forward, size: 15),
                  tooltip: 'Forward (Alt+→)',
                  visualDensity: VisualDensity.compact,
                ),
                const SizedBox(width: Space.x1),
                Expanded(
                  child: PathBar(
                    remote: state.remote,
                    path: state.path,
                    onSegment: ctrl.goToSegment,
                    onNavigate: ctrl.navigateTo,
                    editRequestTick: ref.watch(pathEditRequestProvider(index)),
                  ),
                ),
                const SizedBox(width: Space.x1),
                _ViewSegmented(
                  mode: state.viewMode,
                  onChanged: ctrl.setViewMode,
                  c: c,
                ),
                _viewMenu(context, ref, c),
                _sortMenu(context, ref, c),
                _overflowMenu(
                  context,
                  ref,
                  c,
                  hasRemote: hasRemote,
                  hasSel: hasSel,
                  oneSel: oneSel,
                  clipFull: clipFull,
                  other: other,
                ),
                PaneSplitButton(
                  word: cons.maxWidth >= 700 * textScaleOf(context),
                ),
                if (hasRemote)
                  SizedBox(
                    width: searchW,
                    child: PaneSearchBox(index: index),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  /// The unified toolbar's overflow (⋯) menu — relocates every command-bar verb
  /// here, reusing the same handlers + enable predicates (no logic fork).
  Widget _overflowMenu(
    BuildContext context,
    WidgetRef ref,
    AircloneColors c, {
    required bool hasRemote,
    required bool hasSel,
    required bool oneSel,
    required bool clipFull,
    required BrowserState other,
  }) {
    final ctrl = ref.read(paneProvider(index).notifier);
    MenuItemButton item(IconData icon, String label, VoidCallback? onPressed) =>
        MenuItemButton(
          leadingIcon: Icon(icon, size: 16, color: c.textMuted),
          onPressed: onPressed,
          child: Text(label),
        );
    final toOther = hasSel && other.remote != null;
    return MenuAnchor(
      menuChildren: [
        _undoItem(context, ref, c),
        item(Icons.home_outlined, 'Home', hasRemote ? ctrl.clear : null),
        const Divider(height: 8),
        item(
          Icons.create_new_folder_outlined,
          'New folder',
          hasRemote ? () => _newFolder(context, ref) : null,
        ),
        item(
          Icons.content_cut,
          'Cut',
          hasSel ? () => _clip(context, ref, cut: true) : null,
        ),
        item(
          Icons.copy_outlined,
          'Copy',
          hasSel ? () => _clip(context, ref, cut: false) : null,
        ),
        item(
          Icons.content_paste,
          'Paste',
          (clipFull && hasRemote) ? () => _paste(context, ref) : null,
        ),
        const Divider(height: 8),
        item(
          Icons.drive_file_rename_outline,
          'Rename',
          oneSel ? () => _rename(context, ref) : null,
        ),
        item(
          Icons.delete_outline,
          'Delete',
          hasSel ? () => _delete(context, ref) : null,
        ),
        const Divider(height: 8),
        item(
          Icons.copy_all,
          'Copy to the other side',
          toOther ? () => _transferToOther(context, ref, JobType.copy) : null,
        ),
        item(
          Icons.drive_file_move_outline,
          'Move to the other side',
          toOther ? () => _transferToOther(context, ref, JobType.move) : null,
        ),
        item(
          Icons.sync,
          hasSel
              ? 'Copy / Move / Sync selection…'
              : 'Copy / Move / Sync this folder…',
          hasRemote ? () => runAdvancedTransfer(context, ref, index) : null,
        ),
        const Divider(height: 8),
        // Sort stays reachable here (the inline Sort menu is dropped when the
        // bar collapses / in the unified Finder row's overflow).
        SubmenuButton(
          leadingIcon: Icon(Icons.swap_vert, size: 16, color: c.textMuted),
          menuChildren: [
            for (final (key, label) in const [
              (SortKey.name, 'Name'),
              (SortKey.size, 'Size'),
              (SortKey.modified, 'Modified'),
            ])
              MenuItemButton(
                leadingIcon: _check(c, state.sortKey == key),
                trailingIcon: state.sortKey == key
                    ? Icon(
                        state.ascending
                            ? Icons.arrow_upward
                            : Icons.arrow_downward,
                        size: 14,
                        color: c.textMuted,
                      )
                    : null,
                onPressed: () => ctrl.setSort(key),
                child: Text(label),
              ),
          ],
          child: const Text('Sort by'),
        ),
        const Divider(height: 8),
        // RC-powered folder/remote tools (also available via the Tools menu in
        // the roomy command bar).
        item(
          Icons.compare_arrows,
          'Compare with the other side',
          () => showCompareDialog(context, ref),
        ),
        // Web only: everywhere else the host's own file dialogs are reachable
        // and "upload" is just a copy between two remotes it can already see.
        if (HostPlatform.isWeb)
          item(
            Icons.upload_file,
            'Upload file…',
            hasRemote
                ? () => uploadFromBrowser(
                    context,
                    ref,
                    ref.read(paneProvider(index)).remote!,
                    ref.read(paneProvider(index)).path,
                  )
                : null,
          ),
        item(
          Icons.cloud_download_outlined,
          'Upload from URL…',
          hasRemote ? () => showCopyUrlDialog(context, ref, index) : null,
        ),
        // No hasRemote guard, unlike its neighbours: a network stream is not
        // ON a remote. That independence is the feature.
        item(
          Icons.sensors,
          'Open network stream…',
          () => showNetworkStreamDialog(context),
        ),
        item(
          Icons.straighten,
          'Folder size',
          hasRemote ? () => showFolderSizeDialog(context, ref, index) : null,
        ),
        item(
          Icons.delete_sweep_outlined,
          'Empty trash…',
          hasRemote ? () => confirmEmptyTrash(context, ref, index) : null,
        ),
        const Divider(height: 8),
        item(Icons.refresh, 'Refresh', hasRemote ? ctrl.refresh : null),
        item(Icons.add, 'New tab', ctrl.newTab),
        _terminalItem(context, ref, c),
        item(
          Icons.view_sidebar_outlined,
          'Details',
          () => ref.read(inspectorVisibleProvider.notifier).update((v) => !v),
        ),
      ],
      builder: (context, controller, _) => IconButton(
        onPressed: () =>
            controller.isOpen ? controller.close() : controller.open(),
        icon: const Icon(Icons.more_horiz, size: 18),
        tooltip: 'More actions',
        color: c.textMuted,
        visualDensity: VisualDensity.compact,
      ),
    );
  }

  /// For the open folder. Looked up when the menu opens: a remote can have been
  /// mounted since the toolbar was drawn.
  Widget _terminalItem(BuildContext context, WidgetRef ref, AircloneColors c) =>
      Consumer(
        builder: (_, inMenu, _) {
          final remote = state.remote;
          if (remote == null) return const SizedBox.shrink();
          final folder = (remote: remote, path: state.openFolder);
          if (!canOpenTerminal(inMenu, folder)) return const SizedBox.shrink();
          return MenuItemButton(
            leadingIcon: Icon(Icons.terminal, size: 16, color: c.textMuted),
            // Not with what is in the menu: that is gone by then.
            onPressed: () => openTerminalAt(context, ref, folder),
            child: const Text('Open in Terminal'),
          );
        },
      );

  /// A labelled toolbar button (Explorer's "New", "Details"). Icon + text.
  Widget _cmdLabeled(
    AircloneColors c,
    IconData icon,
    String label, {
    required bool enabled,
    required VoidCallback onTap,
  }) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 1),
    child: TextButton.icon(
      onPressed: enabled ? onTap : null,
      icon: Icon(icon, size: 15),
      label: Text(label, style: const TextStyle(fontSize: 12)),
      style: TextButton.styleFrom(
        foregroundColor: c.textMuted,
        disabledForegroundColor: c.textFaint,
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: Space.x2),
      ),
    ),
  );

  Widget _cmd(
    AircloneColors c,
    IconData icon,
    String tip, {
    required bool enabled,
    required VoidCallback onTap,
    bool danger = false,
  }) => IconButton(
    onPressed: enabled ? onTap : null,
    icon: Icon(icon, size: 16),
    color: danger ? c.error : c.textMuted,
    tooltip: tip,
    visualDensity: VisualDensity.compact,
  );

  Widget _sep(AircloneColors c) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: Space.x1),
    child: Container(width: 1, height: 18, color: c.border),
  );

  Widget _menuButton(
    AircloneColors c,
    String label,
    IconData icon,
    MenuController controller,
  ) => InkWell(
    borderRadius: BorderRadius.circular(Radii.sm),
    onTap: () => controller.isOpen ? controller.close() : controller.open(),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.x2, vertical: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: c.textMuted),
          const SizedBox(width: 4),
          Text(label, style: TextStyle(color: c.text, fontSize: 12)),
          Icon(Icons.arrow_drop_down, size: 16, color: c.textMuted),
        ],
      ),
    ),
  );

  Widget _check(AircloneColors c, bool on) => on
      ? Icon(Icons.check, size: 16, color: c.primary)
      : const SizedBox(width: 16);

  /// Nothing while there is nothing to undo. For a remote control, which cannot
  /// get to the button in the message after a rename or a move.
  Widget _undoItem(BuildContext context, WidgetRef ref, AircloneColors c) =>
      Consumer(
        builder: (_, inMenu, _) {
          final undo = inMenu.watch(undoHistoryProvider).firstOrNull;
          if (undo == null || inMenu.watch(undoRunningProvider)) {
            return const SizedBox.shrink();
          }
          return MenuItemButton(
            leadingIcon: Icon(Icons.undo, size: 16, color: c.textMuted),
            onPressed: () => undoFileAction(context, ref, expected: undo),
            child: Text(undo.label),
          );
        },
      );

  /// RC-powered folder/remote tools (compare · upload-from-URL · size · trash).
  Widget _toolsMenu(BuildContext context, WidgetRef ref, AircloneColors c) {
    final hasRemote = state.remote != null;
    return MenuAnchor(
      menuChildren: [
        _undoItem(context, ref, c),
        MenuItemButton(
          leadingIcon: Icon(Icons.sync, size: 16, color: c.textMuted),
          onPressed: hasRemote
              ? () => runAdvancedTransfer(context, ref, index)
              : null,
          child: const Text('Copy / Move / Sync this folder…'),
        ),
        const Divider(height: 8),
        MenuItemButton(
          leadingIcon: Icon(Icons.compare_arrows, size: 16, color: c.textMuted),
          onPressed: () => showCompareDialog(context, ref),
          child: const Text('Compare with the other side'),
        ),
        MenuItemButton(
          leadingIcon: Icon(
            Icons.cloud_download_outlined,
            size: 16,
            color: c.textMuted,
          ),
          onPressed: hasRemote
              ? () => showCopyUrlDialog(context, ref, index)
              : null,
          child: const Text('Upload from URL…'),
        ),
        MenuItemButton(
          leadingIcon: Icon(Icons.sensors, size: 16, color: c.textMuted),
          onPressed: () => showNetworkStreamDialog(context),
          child: const Text('Open network stream…'),
        ),
        MenuItemButton(
          leadingIcon: Icon(Icons.straighten, size: 16, color: c.textMuted),
          onPressed: hasRemote
              ? () => showFolderSizeDialog(context, ref, index)
              : null,
          child: const Text('Folder size'),
        ),
        MenuItemButton(
          leadingIcon: Icon(Icons.donut_small, size: 16, color: c.textMuted),
          onPressed: hasRemote
              ? () => showStorageBreakdown(context, ref, index)
              : null,
          child: const Text('Storage breakdown…'),
        ),
        MenuItemButton(
          leadingIcon: Icon(
            Icons.delete_sweep_outlined,
            size: 16,
            color: c.textMuted,
          ),
          onPressed: hasRemote
              ? () => confirmEmptyTrash(context, ref, index)
              : null,
          child: const Text('Empty trash…'),
        ),
        _terminalItem(context, ref, c),
      ],
      builder: (context, controller, _) =>
          _menuButton(c, 'Tools', Icons.build_outlined, controller),
    );
  }

  Widget _sortMenu(BuildContext context, WidgetRef ref, AircloneColors c) {
    final ctrl = ref.read(paneProvider(index).notifier);
    return MenuAnchor(
      menuChildren: [
        for (final (key, label) in const [
          (SortKey.name, 'Name'),
          (SortKey.size, 'Size'),
          (SortKey.modified, 'Modified'),
        ])
          MenuItemButton(
            leadingIcon: _check(c, state.sortKey == key),
            trailingIcon: state.sortKey == key
                ? Icon(
                    state.ascending ? Icons.arrow_upward : Icons.arrow_downward,
                    size: 14,
                    color: c.textMuted,
                  )
                : null,
            onPressed: () => ctrl.setSort(key),
            child: Text(label),
          ),
      ],
      builder: (context, controller, _) =>
          _menuButton(c, 'Sort', Icons.swap_vert, controller),
    );
  }

  Widget _viewMenu(BuildContext context, WidgetRef ref, AircloneColors c) {
    final ctrl = ref.read(paneProvider(index).notifier);
    final remote = state.remote;
    final isGrid = state.viewMode == ViewMode.grid;
    final near = nearestIconSize(state.gridSize);
    final prefs = ref.watch(thumbnailPrefsProvider);
    final thumbsOn = remote != null && thumbnailsOn(remote, prefs);

    return MenuAnchor(
      menuChildren: [
        for (final (label, size) in kIconSizePresets)
          MenuItemButton(
            leadingIcon: _check(c, isGrid && near == size),
            onPressed: () {
              ctrl.setViewMode(ViewMode.grid);
              ctrl.setGridSize(size);
            },
            child: Text(label),
          ),
        MenuItemButton(
          leadingIcon: _check(c, state.viewMode == ViewMode.list),
          onPressed: () => ctrl.setViewMode(ViewMode.list),
          child: const Text('List'),
        ),
        MenuItemButton(
          leadingIcon: _check(c, state.viewMode == ViewMode.media),
          onPressed: () => ctrl.setViewMode(ViewMode.media),
          child: const Text('Media gallery'),
        ),
        MenuItemButton(
          leadingIcon: _check(c, state.viewMode == ViewMode.tree),
          onPressed: () => ctrl.setViewMode(ViewMode.tree),
          child: const Text('Tree'),
        ),
        const Divider(height: 8),
        MenuItemButton(
          leadingIcon: _check(c, thumbsOn),
          onPressed: (remote == null || prefs.never)
              ? null
              : () => ref
                    .read(thumbnailPrefsProvider.notifier)
                    .toggle(thumbPlaceOf(remote)),
          child: Text(
            prefs.never
                ? 'Thumbnails (off everywhere in Settings)'
                : 'Thumbnails',
          ),
        ),
        if (thumbsOn) ...[
          const Divider(height: 8),
          MenuItemButton(
            leadingIcon: Icon(Icons.refresh, size: 16, color: c.textMuted),
            onPressed: () =>
                ref.read(thumbnailReloadProvider.notifier).reload(),
            child: const Text('Reload thumbnails'),
          ),
          MenuItemButton(
            leadingIcon: Icon(
              Icons.download_for_offline_outlined,
              size: 16,
              color: c.textMuted,
            ),
            onPressed: () => loadAllThumbnails(context, ref, index),
            child: const Text('Load all in this folder'),
          ),
          MenuItemButton(
            leadingIcon: Icon(
              Icons.delete_sweep_outlined,
              size: 16,
              color: c.textMuted,
            ),
            onPressed: () =>
                ref.read(thumbnailReloadProvider.notifier).rebuild(),
            child: const Text('Rebuild (clear cache)'),
          ),
        ],
      ],
      builder: (context, controller, _) =>
          _menuButton(c, 'View', Icons.grid_view_rounded, controller),
    );
  }

  // ── handlers ─────────────────────────────────────────────────────────────
  Future<void> _newFolder(BuildContext context, WidgetRef ref) =>
      createFolderIn(context, ref, index);

  // The selection verbs are the shared, tree-aware routines: in the tree the
  // selection may span folders and each entry resolves from its own parent.
  void _clip(BuildContext context, WidgetRef ref, {required bool cut}) =>
      stageSelection(context, ref, index, cut: cut);

  Future<void> _paste(BuildContext context, WidgetRef ref) async {
    await pasteClipboardInto(context, ref, dest: state, paneIndex: index);
  }

  Future<void> _rename(BuildContext context, WidgetRef ref) =>
      renameSelection(context, ref, index);

  Future<void> _delete(BuildContext context, WidgetRef ref) =>
      deleteSelection(context, ref, index);

  /// Web only: hand the selected files to the browser to save.
  ///
  /// Not the Inspector's `_downloadSelection`, which copies to a folder on the
  /// HOST - the right meaning on a desktop and the wrong one in a browser,
  /// where the host is somebody else's machine and "download" means "into this
  /// tab's downloads".
  Future<void> _downloadSelected(
    BuildContext context,
    WidgetRef ref,
    BrowserState state,
  ) async {
    if (state.remote == null) return;
    await downloadToBrowser(
      context,
      ref,
      state.remote!,
      selectionGroups(state),
    );
  }

  Future<void> _transferToOther(
    BuildContext context,
    WidgetRef ref,
    JobType type,
  ) => transferSelectionToOther(context, ref, index, type);
}

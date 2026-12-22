import 'browser_transfer_actions.dart';
import 'network_stream_dialog.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../rclone/models/job.dart';

import 'package:airclone_rc/airclone_rc.dart';

import '../state/open_external.dart' show ExternalOpenMode;
import '../state/advanced_mode.dart';
import '../state/archive_command.dart';
import '../state/browser_controller.dart';
import '../state/clipboard_controller.dart';
import '../state/cloud_placeholder.dart';
import '../state/diagnostics.dart' show redactSensitive;
import '../state/engine_controller.dart';
import '../state/host_platform.dart';
import '../state/reconnect.dart';
import '../state/remote_features.dart';
import '../state/remotes_provider.dart';
import '../state/sync_source.dart';
import '../state/thumbnail_prefs.dart';
import '../state/thumbnail_reload.dart';
import '../state/thumbnail_service.dart';
import 'add_remote_dialog.dart';
import 'archive_dialogs.dart';
import 'column_header.dart';
import 'commands/archive_actions.dart';
import 'commands/entry_target.dart';
import 'commands/file_actions.dart';
import 'context_menu.dart';
import 'file_grid.dart';
import 'file_icon.dart';
import 'file_row.dart';
import 'folder_tools.dart';
import 'inspector_panel.dart';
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
import 'theme/tokens.dart';
import 'touch.dart';
import 'tree_view.dart';

export 'commands/file_actions.dart' show runAdvancedTransfer;

/// Builds the [ThumbRequest] for a single file, or null when it isn't
/// thumbnailable (a directory, an unsupported kind, or no engine/remote).
/// Shared by the per-tile builder and the whole-folder pre-warm so both derive
/// the identical URL + cache key.
ThumbRequest? buildThumbRequest(
  BrowserState state,
  RcloneClient? client,
  RcloneFile f, {
  int size = 256,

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
  // Never fetch an online-only cloud placeholder's bytes just to preview it —
  // that silently hydrates (downloads) the whole file from Proton/OneDrive/
  // iCloud "Files On-Demand". Show the kind icon instead. (Windows Cloud Files
  // API; a no-op on other platforms — see cloud_placeholder.dart.)
  // ...unless the user asked for this one by name. See thumbnailOptInProvider:
  // the refusal is a default, not a rule.
  if (wouldHydrateOnRead(remote, within, entry: f) &&
      !hydrationAllowed.contains(ThumbnailOptIn.keyFor(remote.fs, within))) {
    return null;
  }
  // Cross-platform net: skip an absurdly large IMAGE original (videos stream a
  // keyframe, so they're gated by the placeholder check above, not by size).
  if (!isVideoThumbnailable(f) && f.size > kMaxPreviewImageBytes) return null;
  final oref = client.objectRef(remote.fs, within);
  return ThumbRequest(
    url: oref.url,
    headers: oref.headers,
    cacheKey: thumbCacheKey(remote.fs, f.path, f.modTime, f.size, size),
    cacheSecret: remote.name,
    isVideo: isVideoThumbnailable(f),
    switchFs: remote.isLocal ? null : remote.fs,
  );
}

/// Warm the thumbnail cache for EVERY image/video in pane [index]'s current
/// listing — not just the tiles on screen — so scrolling is instant.
///
/// Top-level so the phone's actions sheet fires the identical action as the
/// desktop View menu.
Future<void> prewarmFolderThumbnails(
  BuildContext context,
  WidgetRef ref,
  int index,
) async {
  final state = ref.read(paneProvider(index));
  final client = ref.read(engineControllerProvider).client;
  final reqs = <ThumbRequest>[
    for (final f in state.visibleEntries)
      ?buildThumbRequest(
        state,
        client,
        f,
        hydrationAllowed: ref.read(thumbnailOptInProvider),
      ),
  ];
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (reqs.isEmpty) {
    messenger?.showSnackBar(
      const SnackBar(content: Text('No images or videos to load here')),
    );
    return;
  }
  messenger?.showSnackBar(
    SnackBar(content: Text('Loading ${reqs.length} thumbnails…')),
  );
  await ref.read(thumbnailReloadProvider.notifier).prewarm(reqs);
}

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

  int get _other => index == 0 ? 1 : 0;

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
                Divider(height: 1, color: c.border),
              ],
              Expanded(
                child: state.remote == null
                    ? _empty(context, ref, c)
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
                        ),
                        // OS files dragged in from Explorer/Finder → upload.
                        onOsFiles: (paths) => uploadLocal(
                          context,
                          ref,
                          paths,
                          state.remote!,
                          state.path,
                        ),
                        // A browser drop carries bytes and never a path, so
                        // onOsFiles above finds nothing and the drop used to
                        // vanish after showing a copy badge.
                        onOsFileData: (file) => uploadDroppedBytes(
                          context,
                          ref,
                          file,
                          state.remote!,
                          state.path,
                        ),
                        // Auto-scroll the list while dragging near its edges.
                        scrollController: ref.watch(paneScrollProvider(index)),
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
    final noRemotes =
        remotesAsync.hasValue && (remotesAsync.value?.isEmpty ?? true);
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
    final isTree = state.viewMode == ViewMode.tree;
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
    // failed over a listing keeps the rows, under [_staleBar].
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
        onSelect: (h) => ctrl.selectSearchHit(
          search.selectedPath == h.absPath ? null : h.absPath,
        ),
        onRestoreSelected: ctrl.selectSearchHit,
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
      final signInAgain = _signInAgain(context, ref, state);
      content = _pullableMessage(
        physics,
        Padding(
          padding: const EdgeInsets.all(Space.x6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                redactSensitive(state.error!),
                textAlign: TextAlign.center,
                style: TextStyle(color: c.error, fontSize: 13),
              ),
              const SizedBox(height: Space.x4),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: Space.x2,
                runSpacing: Space.x2,
                children: [
                  if (signInAgain != null)
                    FilledButton.icon(
                      onPressed: signInAgain,
                      icon: const Icon(Icons.login, size: 18),
                      label: const Text('Sign in again'),
                    ),
                  OutlinedButton.icon(
                    onPressed: ctrl.refresh,
                    icon: const Icon(Icons.refresh, size: 18),
                    label: const Text('Try again'),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    } else if (nothingToShow) {
      content = _pullableMessage(
        physics,
        // "Empty folder" is a claim, and over a crypt remote holding the wrong
        // key it is a false one: rclone returned an empty list because it could
        // not decrypt a single name, not because there is nothing there. Say
        // which of the two happened.
        state.hiddenUndecryptable > 0 && state.filter.isEmpty
            ? _hiddenNamesMessage(c, state.hiddenUndecryptable)
            : Text(
                state.filter.isEmpty ? 'Empty folder' : 'No matches',
                style: TextStyle(color: c.textFaint, fontSize: 13),
              ),
      );
    } else {
      final visible = state.visibleEntries;
      final thumbsOn = thumbnailsOn(
        state.remote!,
        ref.watch(thumbnailsDisabledProvider),
      );
      final client = ref.read(engineControllerProvider).client;

      // Build a thumbnail request for an image OR video when thumbnails are on
      // for this remote — shared by the grid and media views.
      ThumbRequest? thumbReqFor(RcloneFile f) => thumbsOn
          ? buildThumbRequest(
              state,
              client,
              f,
              hydrationAllowed: ref.watch(thumbnailOptInProvider),
            )
          : null;

      // Where an entry of the FLAT listing lives: the pane's folder.
      EntryLoc flatLoc(RcloneFile f) => EntryLoc(
        parentPath: state.path,
        file: f,
        siblings: state.entries,
        visibleSiblings: visible,
      );

      // Open the immersive Quick Look on [f], navigable across the listing.
      void quickLook(RcloneFile f) =>
          previewEntry(context, state, flatLoc(f), ref: ref, index: index);

      switch (state.viewMode) {
        case ViewMode.grid:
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
            folderPreviews: thumbsOn,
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
          content = ListView.builder(
            controller: ref.watch(paneScrollProvider(index)),
            physics: physics,
            itemCount: visible.length,
            itemBuilder: (_, i) {
              final f = visible[i];
              final selected = state.isSelected(f.name);
              return FileRow(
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
                      state.path.isEmpty ? f.name : '${state.path}/${f.name}',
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
        case ViewMode.tree:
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
            onDeleteKey: () => deleteSelection(context, ref, index),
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
        ? RefreshIndicator(onRefresh: ctrl.refresh, child: content)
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
              (state.viewMode == ViewMode.list ||
                  state.viewMode == ViewMode.tree))
            ColumnHeader(
              sortKey: state.sortKey,
              ascending: state.ascending,
              onSort: ctrl.setSort,
            ),
          // Partial hiding is the quieter half of the same failure: the folder
          // lists, nothing looks wrong, and some entries are simply absent.
          if (!inResults &&
              state.hiddenUndecryptable > 0 &&
              state.visibleEntries.isNotEmpty)
            _hiddenNamesBanner(c, state.hiddenUndecryptable),
          if (!inResults && state.isStale) _staleBar(context, ref, state),
          Expanded(child: body),
          if (offerSubfolders)
            SearchSubfoldersRow(
              query: state.filter,
              onTap: () => ctrl.setSearchScope(SearchScope.subfolders),
            ),
        ],
      ),
    );
  }

  /// Opens "Sign in again" for a listing that failed because the sign-in
  /// stopped working, the one listing error with a one-press fix. Null for
  /// every other failure.
  VoidCallback? _signInAgain(
    BuildContext context,
    WidgetRef ref,
    BrowserState state,
  ) {
    final remote = state.remote;
    final offer =
        remote != null &&
        looksLikeExpiredSignIn(state.error) &&
        ref.watch(remoteUsesSignInProvider(remote.type));
    if (!offer) return null;
    return () async {
      await showReconnectRemoteDialog(context, remote);
      // Signed in or not, only a new listing can say so.
      if (!context.mounted) return;
      if (ref.read(paneProvider(index)).error != null) {
        await ref.read(paneProvider(index).notifier).refresh();
      }
    };
  }

  /// Above rows that a failed refresh could not replace: they may be out of
  /// date, why, and what to do about it. Stays up while trying again, so the
  /// rows are never unmarked and the list does not jump.
  Widget _staleBar(BuildContext context, WidgetRef ref, BrowserState state) {
    final c = AircloneTheme.of(context);
    final signInAgain = _signInAgain(context, ref, state);
    final why = redactSensitive(state.error!);
    final message = Row(
      children: [
        Icon(Icons.sync_problem, size: 16, color: c.warning),
        const SizedBox(width: Space.x2),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                "Couldn't refresh this folder. What you see may be out of date.",
                style: TextStyle(color: c.text, fontSize: 12),
              ),
              Tooltip(
                message: why,
                child: Text(
                  why,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: c.textMuted, fontSize: 11),
                ),
              ),
            ],
          ),
        ),
      ],
    );
    final actions = Wrap(
      alignment: WrapAlignment.end,
      children: [
        if (signInAgain != null)
          TextButton(
            onPressed: signInAgain,
            child: const Text('Sign in again'),
          ),
        TextButton(
          // Never disabled: that would take a TV remote's focus off it.
          onPressed: ref.read(paneProvider(index).notifier).refresh,
          child: Text(state.loading ? 'Trying again…' : 'Try again'),
        ),
      ],
    );
    return Container(
      color: c.warningBg,
      padding: const EdgeInsets.symmetric(
        horizontal: Space.x3,
        vertical: Space.x1,
      ),
      child: LayoutBuilder(
        // A phone or a narrow pane has no room for the buttons beside the text.
        builder: (_, box) => box.maxWidth < 480
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  message,
                  Align(alignment: Alignment.centerRight, child: actions),
                ],
              )
            : Row(
                children: [
                  Expanded(child: message),
                  const SizedBox(width: Space.x2),
                  actions,
                ],
              ),
      ),
    );
  }

  /// `1 item` / `N items` — used in both hidden-name surfaces below.
  static String _items(int n) => n == 1 ? '1 item' : '$n items';

  /// The empty-pane message for a listing rclone returned NOTHING from because
  /// it could not decrypt the names. Replaces "Empty folder", which is the wrong
  /// answer here and the expensive one: it sends the user looking for missing
  /// data instead of a mismatched key.
  Widget _hiddenNamesMessage(AircloneColors c, int n) => Padding(
    padding: const EdgeInsets.all(Space.x6),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.lock_outline, size: 28, color: c.warning),
        const SizedBox(height: Space.x3),
        Text(
          '${_items(n)} hidden',
          style: TextStyle(
            color: c.text,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: Space.x2),
        Text(
          'rclone could not decrypt their names, so it returned none of them. '
          "This folder is not empty — the crypt remote's password or salt "
          'probably does not match the data it wraps.',
          textAlign: TextAlign.center,
          style: TextStyle(color: c.textMuted, fontSize: 12, height: 1.4),
        ),
      ],
    ),
  );

  /// The same fact as a strip above a listing that DID return entries — some of
  /// them were still withheld.
  Widget _hiddenNamesBanner(AircloneColors c, int n) => Container(
    padding: const EdgeInsets.symmetric(
      horizontal: Space.x3,
      vertical: Space.x2,
    ),
    color: c.warningBg,
    child: Row(
      children: [
        Icon(Icons.lock_outline, size: 16, color: c.warning),
        const SizedBox(width: Space.x2),
        Expanded(
          child: Text(
            '${_items(n)} hidden here: rclone could not decrypt the names. '
            "The crypt remote's password or salt may not match this data.",
            style: TextStyle(color: c.textMuted, fontSize: 11),
          ),
        ),
      ],
    ),
  );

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
    final rowHeight = AircloneTheme.tokensOf(context).rowHeight;
    final file = loc.file;
    final clip = ref.read(clipboardControllerProvider);
    final hasOther = ref.read(paneProvider(_other)).remote != null;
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
      canPaste: clip.isNotEmpty,
      hasOtherPane: hasOther,
      canPublicLink: feats?['PublicLink'] == true,
      isLocal: state.remote!.isLocal,
      isArchive: !file.isDir && looksLikeArchive(file.name),
      onlineOnly:
          !file.isDir &&
          isThumbnailable(file) &&
          wouldHydrateOnRead(state.remote!, loc.path, entry: file),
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
      case FileMenuAction.showInFolder:
        if (context.mounted) {
          await showInFolder(context, ref, index, loc, rowHeight: rowHeight);
        }
      case FileMenuAction.select:
        // Enter multi-select on touch: pick this item; the phone selection bar
        // takes over and tapping other rows toggles them.
        if (state.viewMode == ViewMode.tree) {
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
        await openLocal(ref, state, loc);
      case FileMenuAction.revealInFolder:
        await revealLocal(ref, state, loc);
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
            groups: [
              EntryGroup(loc.parentPath, [loc.file]),
            ],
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
            groups: [
              EntryGroup(loc.parentPath, [loc.file]),
            ],
            move: true,
          );
        }
      case FileMenuAction.openInOtherPane:
        await openInOtherPane(
          ref,
          index,
          state.remote!,
          file.isDir ? loc.path : loc.parentPath,
        );
      case FileMenuAction.rename:
        if (context.mounted) await _rename(context, ref, state, loc);
      case FileMenuAction.delete:
        if (context.mounted) await _delete(context, ref, state, loc);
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
    final action = await showEmptyContextMenu(
      context,
      pos,
      canPaste: clip.isNotEmpty,
      advanced: ref.read(advancedModeProvider),
      // Offered whenever a source is marked, even when it overlaps this folder:
      // runMarkedSyncInto refuses those and SAYS WHY. A row that silently is not
      // there teaches nothing.
      syncSourceLabel: src.isSet ? src.label : '',
    );
    if (action == null) return;
    switch (action) {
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
        await ctrl.refresh();
      case EmptyMenuAction.selectAll:
        ctrl.selectAll();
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
  ) async {
    if (state.remote == null) return;
    await deleteGroups(context, ref, index, state.remote!, [
      EntryGroup(loc.parentPath, [loc.file]),
    ], listing: (_) => loc.siblings);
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

  // ── Row 1: nav + breadcrumb path + filter ────────────────────────────────
  Widget _addressRow(BuildContext context, WidgetRef ref, AircloneColors c) {
    final ctrl = ref.read(paneProvider(index).notifier);
    final chrome = AircloneTheme.chromeOf(context);
    final segs = state.segments;
    return SizedBox(
      height: 38,
      child: LayoutBuilder(
        builder: (context, cons) {
          final searchW = _searchWidth(
            cons.maxWidth,
            alwaysVisible: chrome.searchAlwaysVisible,
          );
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.x2),
            child: Row(
              children: [
                if (chrome.showActivePaneDot)
                  Container(
                    width: 6,
                    height: 6,
                    margin: const EdgeInsets.only(right: Space.x2),
                    decoration: BoxDecoration(
                      color: active ? c.primary : c.border,
                      shape: BoxShape.circle,
                    ),
                  ),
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
                IconButton(
                  onPressed: segs.isEmpty ? null : ctrl.up,
                  icon: const Icon(Icons.arrow_upward, size: 15),
                  tooltip: 'Up (Alt+↑)',
                  visualDensity: VisualDensity.compact,
                ),
                IconButton(
                  onPressed: state.remote == null ? null : ctrl.refresh,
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
                // Advanced, desktop-only: open the rclone command console. Also
                // reachable from the tab strip + Ctrl+K, but the strip is hidden
                // with a single tab — so surface it here where it's discoverable.
                if ((HostPlatform.isWindows ||
                        HostPlatform.isMacOS ||
                        HostPlatform.isLinux) &&
                    ref.watch(advancedModeProvider))
                  IconButton(
                    onPressed: ctrl.newConsoleTab,
                    icon: const Icon(Icons.terminal, size: 15),
                    tooltip: 'New console tab (run rclone commands)',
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
                if (state.remote != null)
                  SizedBox(
                    width: searchW,
                    child: PaneSearchBox(index: index),
                  ),
                if (state.remote != null)
                  IconButton(
                    tooltip: 'Close pane (deselect remote)',
                    onPressed: ctrl.clear,
                    icon: const Icon(Icons.cancel_outlined, size: 15),
                    visualDensity: VisualDensity.compact,
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  // ── Row 2: command bar (file verbs + Sort/View menus) ────────────────────
  Widget _commandRow(BuildContext context, WidgetRef ref, AircloneColors c) {
    final ctrl = ref.read(paneProvider(index).notifier);
    final hasRemote = state.remote != null;
    final hasSel = state.hasSelection;
    final oneSel = state.selectionCount == 1;
    final clipFull = ref.watch(clipboardControllerProvider).isNotEmpty;
    final other = ref.watch(paneProvider(index == 0 ? 1 : 0));
    final chrome = AircloneTheme.chromeOf(context);

    return SizedBox(
      height: 38,
      child: LayoutBuilder(
        builder: (context, cons) {
          // Collapse the file verbs into a ⋯ overflow when the bar is too narrow
          // to show them inline — otherwise they hide behind a non-obvious
          // horizontal scroll and read as "missing".
          if (cons.maxWidth < 600) {
            return _compactCommandBar(
              context,
              ref,
              c,
              hasRemote: hasRemote,
              hasSel: hasSel,
              oneSel: oneSel,
              clipFull: clipFull,
              other: other,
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
                    'Copy to other pane',
                    enabled: other.remote != null,
                    onTap: () => _transferToOther(context, ref, JobType.copy),
                  ),
                  _cmd(
                    c,
                    Icons.drive_file_move_outline,
                    'Move to other pane',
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
          const Spacer(),
          if (hasSel)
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
          'Copy to other pane',
          toOther ? () => _transferToOther(context, ref, JobType.copy) : null,
        ),
        item(
          Icons.drive_file_move_outline,
          'Move to other pane',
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
          'Compare with other pane',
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

  /// RC-powered folder/remote tools (compare · upload-from-URL · size · trash).
  Widget _toolsMenu(BuildContext context, WidgetRef ref, AircloneColors c) {
    final hasRemote = state.remote != null;
    return MenuAnchor(
      menuChildren: [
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
          child: const Text('Compare with other pane'),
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
    final disabled = ref.watch(thumbnailsDisabledProvider);
    final thumbsOn = remote != null && thumbnailsOn(remote, disabled);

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
          onPressed: (remote == null || remote.isLocal)
              ? null
              : () => ref
                    .read(thumbnailsDisabledProvider.notifier)
                    .toggle(remote.fs),
          child: Text(
            remote != null && remote.isLocal
                ? 'Thumbnails (always on)'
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
            onPressed: () => prewarmFolderThumbnails(context, ref, index),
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

import 'browser_transfer_actions.dart';
import 'network_stream_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../rclone/models/job.dart';
import 'package:airclone_rc/airclone_rc.dart';
import '../rclone/models/remote.dart';
import '../state/open_external.dart' show ExternalOpenMode;
import '../state/advanced_mode.dart';
import '../state/archive_command.dart';
import '../state/archive_service.dart';
import '../state/browser_controller.dart';
import '../state/clipboard_controller.dart';
import '../state/cloud_placeholder.dart';
import '../state/download_settings.dart';
import '../state/engine_controller.dart';
import '../state/file_ops.dart';
import '../state/host_platform.dart';
import '../state/os_integration.dart';
import '../state/reconnect.dart';
import '../state/remote_features.dart';
import '../state/remotes_provider.dart';
import '../state/sync_source.dart';
import '../state/thumbnail_prefs.dart';
import '../state/thumbnail_reload.dart';
import '../state/thumbnail_service.dart';
import '../state/transfer_options.dart';
import '../state/transfer_service.dart';
import 'add_remote_dialog.dart';
import 'archive_dialogs.dart';
import 'bisync_confirm.dart';
import 'checksum_dialog.dart';
import 'column_header.dart';
import 'context_menu.dart';
import 'destination_picker.dart';
import 'file_grid.dart';
import 'file_icon.dart';
import 'delete_action.dart';
import 'file_op_dialogs.dart';
import 'file_row.dart';
import 'folder_tools.dart';
import 'inspector_panel.dart';
import 'media_gallery.dart';
import 'native_drag.dart';
import 'op_failure.dart';
import 'open_external_action.dart';
import 'pane_drag.dart';
import 'pane_search_box.dart';
import 'paste_action.dart';
import 'path_bar.dart';
import 'public_link_dialog.dart';
import 'quick_look.dart';
import 'storage_breakdown.dart';
import 'sync_here_action.dart';
import 'home_view.dart';
import 'console_pane.dart';
import 'tab_strip.dart';
import 'theme/tokens.dart';
import 'touch.dart';
import 'transfer_options_dialog.dart';
import 'tree_view.dart';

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

    return GestureDetector(
      onTap: () => ref.read(activePaneProvider.notifier).state = index,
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
                        onDrop: (data) => _dropOnto(
                          context,
                          ref,
                          data,
                          state.remote!,
                          state.path,
                          knownNames: state.knownNames,
                        ),
                        // OS files dragged in from Explorer/Finder → upload.
                        onOsFiles: (paths) => _uploadLocal(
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
            : _preview(
                context,
                state,
                _hitLoc(ref, index, h),
                ref: ref,
                index: index,
              ),
        onPreview: (h) => h.entry.isDir
            ? ctrl.navigateTo(h.absPath)
            : _preview(
                context,
                state,
                _hitLoc(ref, index, h),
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
          _hitLoc(ref, index, h),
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
                state.error!,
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
      _EntryLoc flatLoc(RcloneFile f) => _EntryLoc(
        parentPath: state.path,
        file: f,
        siblings: state.entries,
        visibleSiblings: visible,
      );

      // Open the immersive Quick Look on [f], navigable across the listing.
      void quickLook(RcloneFile f) =>
          _preview(context, state, flatLoc(f), ref: ref, index: index);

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
            onDropInto: (f, data) => _dropOnto(
              context,
              ref,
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
            onDropInto: (f, data) => _dropOnto(
              context,
              ref,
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
                onDropInto: (data) => _dropOnto(
                  context,
                  ref,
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
            onPreview: (row) => _preview(
              context,
              state,
              _treeLoc(state, row),
              ref: ref,
              index: index,
            ),
            onContextMenu: (row, pos) =>
                _showFileMenu(context, ref, state, _treeLoc(state, row), pos),
            onDropInto: (row, data) =>
                _dropOnto(context, ref, data, state.remote!, row.path),
            onDeleteKey: () => _deleteSelection(context, ref, index),
            onRenameKey: () => _renameSelection(context, ref, index),
            onClipKey: ({required bool cut}) =>
                _stageSelection(context, ref, index, cut: cut),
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
                message: state.error!,
                child: Text(
                  state.error!,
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

  /// What a menu action acts on: the selection, grouped by source folder,
  /// when the clicked entry is part of it — else just the clicked entry, in
  /// its own folder. In the flat views that is one group; in the tree it may
  /// be several, and each carries its own parent.
  List<_Group> _targetGroups(BrowserState state, _EntryLoc loc) {
    final inSelection = state.viewMode == ViewMode.tree
        ? state.isTreeSelected(loc.path)
        : state.isSelected(loc.file.name);
    if (inSelection) {
      final groups = _selectionGroups(state);
      if (groups.isNotEmpty) return groups;
    }
    return [
      _Group(loc.parentPath, [loc.file]),
    ];
  }

  /// The group of [groups] the user actually clicked in, first — for the
  /// actions that can only take one source folder (clipboard, compress).
  _Group _clickedGroup(List<_Group> groups, _EntryLoc loc) => groups.firstWhere(
    (g) => g.parentPath == loc.parentPath,
    orElse: () => groups.first,
  );

  /// [searchResult] marks a Subfolders result: it cannot join the flat
  /// selection (it is not in this folder), and it can be shown in its folder.
  Future<void> _showFileMenu(
    BuildContext context,
    WidgetRef ref,
    BrowserState state,
    _EntryLoc loc,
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
    final groups = _targetGroups(state, loc);
    final ctrl = ref.read(paneProvider(index).notifier);
    switch (action) {
      case FileMenuAction.showInFolder:
        await _showInFolder(ref, index, loc, rowHeight: rowHeight);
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
          await _preview(context, state, loc, ref: ref, index: index);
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
        await _openLocal(ref, state, loc);
      case FileMenuAction.revealInFolder:
        await _revealLocal(ref, state, loc);
      case FileMenuAction.copyPath:
        await _copyPath(ref, state, loc);
      case FileMenuAction.showThumbnail:
        // Remembered for this session only — see thumbnailOptInProvider.
        ref
            .read(thumbnailOptInProvider.notifier)
            .allow(state.remote!.fs, loc.path);
      case FileMenuAction.checksums:
        if (context.mounted) await _checksums(context, ref, state, loc);
      case FileMenuAction.download:
        if (context.mounted) await _download(context, ref, state, groups);
      case FileMenuAction.copy:
        if (context.mounted) {
          _stageGroups(context, ref, state.remote!, groups, loc, cut: false);
        }
      case FileMenuAction.cut:
        if (context.mounted) {
          _stageGroups(context, ref, state.remote!, groups, loc, cut: true);
        }
      case FileMenuAction.paste:
        if (context.mounted) {
          await _paste(
            context,
            ref,
            state,
            state.remote!,
            file.isDir ? loc.path : loc.parentPath,
          );
        }
      case FileMenuAction.copyTo:
        if (context.mounted) await _copyToPicker(context, ref, state, loc);
      case FileMenuAction.moveTo:
        if (context.mounted) await _moveToPicker(context, ref, state, loc);
      case FileMenuAction.openInOtherPane:
        await _openInOtherPane(ref, state, loc);
      case FileMenuAction.rename:
        if (context.mounted) await _rename(context, ref, state, loc);
      case FileMenuAction.delete:
        if (context.mounted) await _delete(context, ref, state, loc);
      case FileMenuAction.publicLink:
        if (context.mounted) await _publicLink(context, ref, state, loc);
      case FileMenuAction.compress:
        if (context.mounted) {
          await _compress(context, ref, state, _clickedGroup(groups, loc), loc);
        }
      case FileMenuAction.extractHere:
        // Extract into a NEW subfolder named after the archive (not the current
        // folder) so members can never silently overwrite same-named files here.
        final dirPrefix = loc.parentPath.isEmpty ? '' : '${loc.parentPath}/';
        await _extract(
          ref,
          state,
          loc,
          dest: '${state.remote!.fs}$dirPrefix${_archiveLeaf(file)}',
        );
        if (context.mounted) _archiveStarted(context, 'Extracting…');
      case FileMenuAction.extractTo:
        if (context.mounted) await _extractTo(context, ref, state, loc);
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
          _markSyncSource(context, ref, state.remote!, loc.path);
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

  /// Compress the selection (or the clicked item) into a new archive. A single
  /// item archives directly; multiple items archive their folder scoped by
  /// `--include` filters for each selected name — which is why this takes ONE
  /// [group]: the filters are relative to one source folder.
  Future<void> _compress(
    BuildContext context,
    WidgetRef ref,
    BrowserState state,
    _Group group,
    _EntryLoc loc,
  ) async {
    final remote = state.remote!;
    final targets = group.files;
    final parent = group.parentPath;
    final single = targets.length == 1;
    final dirPrefix = parent.isEmpty ? '' : '$parent/';
    final leaf = single
        ? _archiveLeaf(targets.first)
        : (parent.isEmpty ? remote.name : parent.split('/').last);
    final choice = await showCompressDialog(
      context,
      initialDest: '${remote.fs}$dirPrefix$leaf${ArchiveFormat.zip.ext}',
      what: single
          ? 'Compressing "${targets.first.name}"'
          : 'Compressing ${targets.length} items',
      singleSource: single,
    );
    if (choice == null) return;
    final String source;
    final extraFlags = <String>[];
    if (single) {
      source = '${remote.fs}${joinPath(parent, targets.first.name)}';
    } else {
      source = '${remote.fs}$parent';
      for (final t in targets) {
        // The name is a literal, but --include is a GLOB — escape metacharacters
        // so e.g. `data[1].csv` archives itself, not `data1.csv`.
        final g = escapeRcloneGlob(t.name);
        extraFlags
          ..add('--include')
          ..add(t.isDir ? '/$g/**' : '/$g');
      }
    }
    final cmd = buildArchiveCommand(
      op: ArchiveOp.create,
      source: source,
      dest: choice.dest,
      format: choice.format,
      fullPath: single && choice.fullPath,
      extraFlags: extraFlags,
    );
    await ref.read(archiveServiceProvider).runJob(cmd);
    if (context.mounted) _archiveStarted(context, 'Compressing…');
  }

  Future<void> _extractTo(
    BuildContext context,
    WidgetRef ref,
    BrowserState state,
    _EntryLoc loc,
  ) async {
    final remote = state.remote!;
    final file = loc.file;
    final dirPrefix = loc.parentPath.isEmpty ? '' : '${loc.parentPath}/';
    final into = '${remote.fs}$dirPrefix${_archiveLeaf(file)}';
    final dest = await showExtractToDialog(
      context,
      initialDest: into,
      what: 'Extracting "${file.name}"',
    );
    if (dest == null) return;
    await _extract(ref, state, loc, dest: dest);
    if (context.mounted) _archiveStarted(context, 'Extracting…');
  }

  Future<void> _extract(
    WidgetRef ref,
    BrowserState state,
    _EntryLoc loc, {
    required String dest,
  }) async {
    final source = '${state.remote!.fs}${loc.path}';
    final cmd = buildArchiveCommand(
      op: ArchiveOp.extract,
      source: source,
      dest: dest,
    );
    await ref.read(archiveServiceProvider).runJob(cmd);
  }

  /// The archive base name for a browser entry — a file's name with its known
  /// archive extension stripped (`Photos.tar.gz` → `Photos`), else the name as-is.
  String _archiveLeaf(RcloneFile f) {
    final fmt = archiveFormatForName(f.name);
    if (fmt != null && f.name.length > fmt.ext.length) {
      return f.name.substring(0, f.name.length - fmt.ext.length);
    }
    final dot = f.name.lastIndexOf('.');
    return (!f.isDir && dot > 0) ? f.name.substring(0, dot) : f.name;
  }

  void _archiveStarted(BuildContext context, String label) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text('$label see the Transfers panel for progress.')),
    );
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
          await _paste(context, ref, state, state.remote!, state.path);
        }
      case EmptyMenuAction.setSyncSource:
        if (context.mounted) {
          _markSyncSource(context, ref, state.remote!, state.path);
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
        if (context.mounted) await _newFolder(context, ref, state);
      case EmptyMenuAction.refresh:
        await ctrl.refresh();
      case EmptyMenuAction.selectAll:
        ctrl.selectAll();
    }
  }

  // ── handlers ─────────────────────────────────────────────────────────────────

  /// Record [path] on [remote] as the source of the next sync, and say so. A
  /// mark that produces no visible change is indistinguishable from a menu item
  /// that did nothing — and this one arms a destructive action several clicks
  /// later, so it has to be obvious that it took.
  void _markSyncSource(
    BuildContext context,
    WidgetRef ref,
    Remote remote,
    String path,
  ) {
    ref.read(syncSourceProvider.notifier).mark(remote, path);
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text('Sync source: ${remote.name}:$path'),
        action: SnackBarAction(
          label: 'Clear',
          onPressed: () => ref.read(syncSourceProvider.notifier).clear(),
        ),
      ),
    );
  }

  Future<void> _newFolder(
    BuildContext context,
    WidgetRef ref,
    BrowserState state,
  ) async {
    final name = await showNewFolderDialog(
      context,
      taken: state.entries.map((e) => e.name).toSet(),
    );
    if (name == null || state.remote == null) return;
    await ref.read(fileOpsProvider).newFolder(state.remote!, state.path, name);
    await ref.read(paneProvider(index).notifier).refresh();
  }

  Future<void> _rename(
    BuildContext context,
    WidgetRef ref,
    BrowserState state,
    _EntryLoc loc,
  ) async {
    if (state.remote == null) return;
    await _renameEntry(context, ref, index, state.remote!, loc);
  }

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    BrowserState state,
    _EntryLoc loc,
  ) async {
    if (state.remote == null) return;
    await _deleteGroups(context, ref, index, state.remote!, [
      _Group(loc.parentPath, [loc.file]),
    ]);
  }

  /// "Copy to…" / "Move to…" both go through [transferNamesIntoFolder] — the
  /// same path paste and drag-drop use — so a name that already exists at the
  /// destination prompts (Skip / Replace / Keep both) instead of being
  /// overwritten without a word. It also inherits the fail-closed behaviour: a
  /// destination we cannot list transfers nothing rather than assuming empty.
  ///
  /// `knownNames: null` on purpose — the picker can land anywhere, so the
  /// destination listing has to be fetched rather than reused from a pane.
  Future<void> _copyToPicker(
    BuildContext context,
    WidgetRef ref,
    BrowserState state,
    _EntryLoc loc,
  ) async {
    final dst = await showDestinationPicker(context, title: 'Copy to…');
    if (dst == null || state.remote == null || !context.mounted) return;
    await transferNamesIntoFolder(
      context,
      ref,
      srcRemote: state.remote!,
      srcParentPath: loc.parentPath,
      names: [loc.file.name],
      destRemote: dst.remote,
      destPath: dst.path,
      type: JobType.copy,
    );
  }

  Future<void> _moveToPicker(
    BuildContext context,
    WidgetRef ref,
    BrowserState state,
    _EntryLoc loc,
  ) async {
    final dst = await showDestinationPicker(context, title: 'Move to…');
    if (dst == null || state.remote == null || !context.mounted) return;
    // The source folder loses the entry on a move, so it has to re-list — and
    // only after the transfer is actually dispatched. In the tree that is the
    // row's own folder, not necessarily the root the helper would refresh.
    final ran = await transferNamesIntoFolder(
      context,
      ref,
      srcRemote: state.remote!,
      srcParentPath: loc.parentPath,
      names: [loc.file.name],
      destRemote: dst.remote,
      destPath: dst.path,
      type: JobType.move,
    );
    if (ran) await _reloadFolders(ref, index, [loc.parentPath]);
  }

  Future<void> _download(
    BuildContext context,
    WidgetRef ref,
    BrowserState state,
    List<_Group> groups,
  ) async {
    if (state.remote == null || groups.isEmpty) return;
    // In a browser there is no folder to download INTO — the browser's own
    // download handling is the destination, and it is the only one the page is
    // allowed to reach. So "Download" means "send it to this browser" here,
    // rather than "copy it to a folder on the host", which is what it means
    // everywhere else and would be a surprising thing to do remotely.
    if (HostPlatform.isWeb) {
      await downloadToBrowser(context, ref, state.remote!, groups);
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
    await _transferGroups(
      context,
      ref,
      srcRemote: state.remote!,
      groups: groups,
      destRemote: local,
      destPath: '',
      type: JobType.copy,
    );
  }

  Future<void> _paste(
    BuildContext context,
    WidgetRef ref,
    BrowserState state,
    Remote dstRemote,
    String dstPath,
  ) async {
    // Pasting into a folder whose listing is loaded and up to date (the pane's
    // folder, or an expanded tree folder) reuses it to detect collisions;
    // anything else is listed by the helper. The pasted-into folder is
    // re-listed afterwards — in the tree that is the one folder, not the whole
    // forest.
    final known = state.knownNamesIn(dstPath);
    final clip = ref.read(clipboardControllerProvider);
    if (clip.isEmpty || clip.remote == null) return;
    final ran = await transferNamesIntoFolder(
      context,
      ref,
      srcRemote: clip.remote!,
      srcParentPath: clip.parentPath,
      names: clip.files.map((f) => f.name).toList(),
      destRemote: dstRemote,
      destPath: dstPath,
      type: clip.isCut ? JobType.move : JobType.copy,
      knownNames: known,
    );
    if (!ran) return;
    final touched = [dstPath];
    if (clip.isCut) {
      ref.read(clipboardControllerProvider.notifier).clear();
      // A cut from this pane's remote emptied its source folder too.
      if (clip.remote == state.remote) touched.add(clip.parentPath);
    }
    await _reloadFolders(ref, index, touched);
  }

  Future<void> _openInOtherPane(
    WidgetRef ref,
    BrowserState state,
    _EntryLoc loc,
  ) async {
    final otherCtrl = ref.read(paneProvider(_other).notifier);
    await otherCtrl.open(
      state.remote!,
      path: loc.file.isDir ? loc.path : loc.parentPath,
    );
    ref.read(activePaneProvider.notifier).state = _other;
  }

  Future<void> _publicLink(
    BuildContext context,
    WidgetRef ref,
    BrowserState state,
    _EntryLoc loc,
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

  Future<void> _checksums(
    BuildContext context,
    WidgetRef ref,
    BrowserState state,
    _EntryLoc loc,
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

  /// The real on-disk path for [loc] on a local-disk remote (else null).
  String? _localOsPath(BrowserState state, _EntryLoc loc) {
    final remote = state.remote;
    if (remote == null || !remote.isLocal) return null;
    return '${remote.fs}${loc.path}';
  }

  Future<void> _openLocal(
    WidgetRef ref,
    BrowserState state,
    _EntryLoc loc,
  ) async {
    final p = _localOsPath(state, loc);
    if (p == null) return;
    await ref.read(osIntegrationProvider).openWithDefaultApp(p);
  }

  Future<void> _revealLocal(
    WidgetRef ref,
    BrowserState state,
    _EntryLoc loc,
  ) async {
    final p = _localOsPath(state, loc);
    if (p == null) return;
    await ref.read(osIntegrationProvider).revealInFileManager(p);
  }

  Future<void> _copyPath(
    WidgetRef ref,
    BrowserState state,
    _EntryLoc loc,
  ) async {
    // Local → OS path; cloud → the rclone `remote:path` form.
    final p = _localOsPath(state, loc) ?? '${state.remote!.name}:${loc.path}';
    await ref.read(osIntegrationProvider).copyToClipboard(p);
  }

  Future<void> _dropOnto(
    BuildContext context,
    WidgetRef ref,
    PaneDragData data,
    Remote dstRemote,
    String dstPath, {
    Iterable<String>? knownNames,
  }) async {
    final sameRemote = data.remote == dstRemote;
    // No-op: dropping items back into the folder they already live in
    // (e.g. releasing a drag over the current pane) — avoids a copy-to-self.
    if (sameRemote && data.parentPath == dstPath) return;
    final names = <String>[];
    for (final f in data.files) {
      final srcPath = joinPath(data.parentPath, f.name);
      // No-op: dropping a folder onto itself or into its own subtree.
      if (sameRemote &&
          (dstPath == srcPath || dstPath.startsWith('$srcPath/'))) {
        continue;
      }
      names.add(f.name);
    }
    // Same conflict-aware core as paste: prompt Skip/Replace/Keep-both on any
    // name that already exists at the target (listing it when not already held).
    await transferNamesIntoFolder(
      context,
      ref,
      srcRemote: data.remote,
      srcParentPath: data.parentPath,
      names: names,
      destRemote: dstRemote,
      destPath: dstPath,
      type: JobType.copy,
      refreshPaneIndex: index,
      knownNames: knownNames,
    );
  }

  Future<void> _uploadLocal(
    BuildContext context,
    WidgetRef ref,
    List<String> paths,
    Remote dst,
    String dstPath,
  ) async {
    // One drop can carry paths from several source folders, and the helper
    // takes one source folder per call - so group by folder and run one
    // conflict-checked transfer per group. The ordinary case, a drag out of
    // a single Explorer window, is one group and therefore one prompt.
    final byDir = <String, List<String>>{};
    for (final p in paths) {
      final norm = p.replaceAll('\\', '/');
      final slash = norm.lastIndexOf('/');
      final dir = slash >= 0 ? norm.substring(0, slash) : '.';
      final name = slash >= 0 ? norm.substring(slash + 1) : norm;
      (byDir[dir] ??= <String>[]).add(name);
    }
    for (final group in byDir.entries) {
      if (!context.mounted) return;
      final local = Remote(
        name: 'local',
        type: 'local',
        fs: '${group.key}/',
        isLocal: true,
      );
      await transferNamesIntoFolder(
        context,
        ref,
        srcRemote: local,
        srcParentPath: '',
        names: group.value,
        destRemote: dst,
        destPath: dstPath,
        type: JobType.copy,
      );
    }
  }
}

// ── where an entry lives, and what a selection is ────────────────────────────

/// Where a clicked entry lives: the folder it was LISTED FROM. In the flat
/// views that is the pane's folder; in the tree it is the row's own parent —
/// which may be three levels below `state.path` (tree-view plan §2.2). Every
/// per-entry operation resolves its target from this, never from the pane.
class _EntryLoc {
  const _EntryLoc({
    required this.parentPath,
    required this.file,
    required this.siblings,
    required this.visibleSiblings,
  });

  final String parentPath;
  final RcloneFile file;

  /// The full loaded listing of [parentPath] (for "name already taken").
  final List<RcloneFile> siblings;

  /// The listing as shown (after the filter), for Quick Look navigation.
  final List<RcloneFile> visibleSiblings;

  String get path => joinPath(parentPath, file.name);
}

/// A tree row as an entry location: its parent is the folder it was flattened
/// out of, and its siblings are that folder's cached listing.
_EntryLoc _treeLoc(BrowserState state, TreeRow row) {
  final siblings = state.childrenOf(row.parentPath) ?? const <RcloneFile>[];
  return _EntryLoc(
    parentPath: row.parentPath,
    file: row.file,
    siblings: siblings,
    visibleSiblings: siblings,
  );
}

/// A Subfolders result as an entry location. Its folder-mates come from the
/// scan, which listed that folder along with everything else — so Rename can
/// check for a taken name and Quick Look can walk the folder without a listing.
_EntryLoc _hitLoc(WidgetRef ref, int index, SearchHit hit) {
  final ctrl = ref.read(paneProvider(index).notifier);
  final siblings = ctrl.searchSiblingsOf(hit.parentPath);
  final files = siblings.isEmpty ? <RcloneFile>[hit.entry] : siblings;
  final visible = [
    for (final f in files)
      if (!f.isDir) f,
  ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return _EntryLoc(
    parentPath: hit.parentPath,
    // Files only: a folder may share its name with a file beside it.
    file: hit.entry.isDir
        ? hit.entry
        : visible.firstWhere(
            (f) => f.name == hit.entry.name,
            orElse: () => hit.entry,
          ),
    siblings: files,
    visibleSiblings: visible.isEmpty ? [hit.entry] : visible,
  );
}

/// Leave the results for [loc]'s folder with [loc] selected and on screen —
/// what the old Search dialog did when a result was clicked.
Future<void> _showInFolder(
  WidgetRef ref,
  int index,
  _EntryLoc loc, {
  required double rowHeight,
}) async {
  final ctrl = ref.read(paneProvider(index).notifier);
  await ctrl.navigateTo(loc.parentPath);
  ctrl.selectOnly(loc.file.name);
  final st = ref.read(paneProvider(index));
  final i = st.visibleEntries.indexWhere((e) => e.name == loc.file.name);
  if (i < 0) return;
  WidgetsBinding.instance.addPostFrameCallback((_) {
    final sc = ref.read(paneScrollProvider(index));
    if (!sc.hasClients) return;
    sc.jumpTo((i * rowHeight).clamp(0.0, sc.position.maxScrollExtent));
  });
}

/// Some entries that share ONE source folder — the unit every transfer and
/// bulk operation takes. A selection spanning folders is a list of these.
class _Group {
  const _Group(this.parentPath, this.files);
  final String parentPath;
  final List<RcloneFile> files;
  List<String> get names => [for (final f in files) f.name];
}

/// The pane's selection as one group per source folder. Flat views yield one
/// group at the pane's folder; the tree yields one per folder its selected
/// rows live in (plan §4.D). Empty when nothing is selected.
List<_Group> _selectionGroups(BrowserState state) {
  if (state.viewMode == ViewMode.tree) {
    return [
      for (final e in groupByParent(state.selectedTreeRows).entries)
        _Group(e.key, e.value),
    ];
  }
  final files = state.selectedEntries;
  return files.isEmpty ? const [] : [_Group(state.path, files)];
}

/// Quick Look [loc], navigable across the folder it lives in.
///
/// [ref] and [index] are here only so a delete made INSIDE the overlay re-lists
/// the pane behind it. Without that the file stays on screen until something
/// else happens to refresh, which reads as the delete having failed.
Future<void> _preview(
  BuildContext context,
  BrowserState state,
  _EntryLoc loc, {
  required WidgetRef ref,
  required int index,
}) {
  final remote = state.remote;
  if (remote == null) return Future<void>.value();
  // Taken now: a delete can finish after the pane, its `ref` or the overlay
  // are gone, or with another tab in front.
  final ctrl = ref.read(paneProvider(index).notifier);
  final tab = ctrl.currentTab;
  return showQuickLook(
    context,
    remote,
    loc.parentPath,
    loc.visibleSiblings,
    loc.visibleSiblings.indexOf(loc.file),
    // The unfiltered listing, for the subtitle files beside a video.
    allSiblings: loc.siblings,
    onChanged: () => ctrl.reloadFolders([loc.parentPath], tab: tab),
  );
}

/// Re-list the folders an operation touched, in the pane's current tab.
Future<void> _reloadFolders(
  WidgetRef ref,
  int index,
  Iterable<String> folders,
) => ref.read(paneProvider(index).notifier).reloadFolders(folders);

/// Move/copy [groups] into [destPath] through the conflict preflight, once
/// per source folder — the same shape `_uploadLocal` uses for an OS drop
/// from several folders, and the honest one: each group is a different
/// source, so each gets its own "N of M already exist" answer.
///
/// With more than one group the destination is listed ONCE up front (fail
/// closed, like the helper) and the names each group dispatches are added to
/// that set before the next group is checked: the transfers run async, so a
/// re-list between groups could miss a file the previous group is still
/// writing — and a same-named file from the second folder would then land on
/// it without a word. Returns true when anything actually ran.
Future<bool> _transferGroups(
  BuildContext context,
  WidgetRef ref, {
  required Remote srcRemote,
  required List<_Group> groups,
  required Remote destRemote,
  required String destPath,
  required JobType type,
  Iterable<String>? knownNames,
}) async {
  if (groups.isEmpty) return false;
  if (groups.length == 1) {
    return transferNamesIntoFolder(
      context,
      ref,
      srcRemote: srcRemote,
      srcParentPath: groups.single.parentPath,
      names: groups.single.names,
      destRemote: destRemote,
      destPath: destPath,
      type: type,
      knownNames: knownNames,
    );
  }
  final Set<String> known;
  if (knownNames != null) {
    known = knownNames.toSet();
  } else {
    final client = ref.read(engineControllerProvider).client;
    if (client == null) return false;
    Set<String>? read;
    try {
      // listOrNull, not list: an answer with NO listing in it is not an empty
      // folder, and this set is what decides whether a file gets overwritten.
      final entries = await RcApi(
        client,
      ).operations.listOrNull(destRemote.listFs, destPath, opt: Remote.listOpt);
      if (entries != null) read = {for (final f in entries) f.name};
    } catch (_) {
      // Fall through to the same fail-closed path as an empty answer.
    }
    if (read == null) {
      if (!context.mounted) return false;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(
          content: Text(
            "Couldn't check the destination folder, so nothing was "
            'copied — check the connection and try again.',
          ),
        ),
      );
      return false;
    }
    known = read;
  }
  var ran = false;
  for (final g in groups) {
    if (!context.mounted) return ran;
    final r = await transferNamesIntoFolder(
      context,
      ref,
      srcRemote: srcRemote,
      srcParentPath: g.parentPath,
      names: g.names,
      destRemote: destRemote,
      destPath: destPath,
      type: type,
      knownNames: known,
    );
    if (r) {
      ran = true;
      known.addAll(g.names);
    }
  }
  return ran;
}

/// Stage [groups] on the clipboard for a later paste. The clipboard holds ONE
/// source folder (its names are joined to one parent on paste), so a
/// selection spanning folders stages the group the user clicked in and says
/// what was left out — rather than silently pairing the other names with the
/// wrong parent.
void _stageGroups(
  BuildContext context,
  WidgetRef ref,
  Remote remote,
  List<_Group> groups,
  _EntryLoc? clicked, {
  required bool cut,
}) {
  if (groups.isEmpty) return;
  final g = clicked == null
      ? groups.first
      : groups.firstWhere(
          (g) => g.parentPath == clicked.parentPath,
          orElse: () => groups.first,
        );
  final clip = ref.read(clipboardControllerProvider.notifier);
  cut
      ? clip.cut(remote, g.parentPath, g.files)
      : clip.copy(remote, g.parentPath, g.files);
  if (groups.length > 1) {
    final left =
        groups.fold<int>(0, (n, x) => n + x.files.length) - g.files.length;
    final where = g.parentPath.isEmpty ? remote.name : g.parentPath;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(
          '${cut ? 'Cut' : 'Copied'} ${g.files.length} from $where — the '
          'clipboard holds one folder at a time, so $left selected elsewhere '
          'were left out.',
        ),
      ),
    );
  }
}

/// Delete every entry in [groups] after one confirm, each from its own folder,
/// then re-list the folders touched.
Future<void> _deleteGroups(
  BuildContext context,
  WidgetRef ref,
  int index,
  Remote remote,
  List<_Group> groups,
) async {
  // Taken now: before a long delete ends the pane may be closed, and its `ref`
  // with it, or another tab may be in front.
  final ctrl = ref.read(paneProvider(index).notifier);
  final tab = ctrl.currentTab;
  final result = await confirmAndDelete(context, ref, remote, [
    for (final g in groups)
      for (final f in g.files) (parentPath: g.parentPath, file: f),
  ]);
  if (!result.ran) return;
  await ctrl.reloadFolders(groups.map((g) => g.parentPath), tab: tab);
}

/// Rename [loc] in place, then re-list its folder.
Future<void> _renameEntry(
  BuildContext context,
  WidgetRef ref,
  int index,
  Remote remote,
  _EntryLoc loc,
) async {
  final f = loc.file;
  // Taken now: another tab may be in front before the remote has answered.
  final ctrl = ref.read(paneProvider(index).notifier);
  final tab = ctrl.currentTab;
  final name = await showRenameDialog(
    context,
    f.name,
    taken: {
      for (final e in loc.siblings)
        if (e.name != f.name) e.name,
    },
  );
  if (name == null || name == f.name || !context.mounted) return;
  await runOrReport(
    context,
    "Couldn't rename ${f.name}",
    () => ref.read(fileOpsProvider).rename(remote, loc.path, name),
  );
  // Also after a failure: what was in the way may not be on screen yet.
  await ctrl.reloadFolders([loc.parentPath], tab: tab);
}

// ── selection-driven verbs (toolbar, keyboard) ───────────────────────────────

Future<void> _deleteSelection(
  BuildContext context,
  WidgetRef ref,
  int index,
) async {
  final state = ref.read(paneProvider(index));
  if (state.remote == null) return;
  await _deleteGroups(
    context,
    ref,
    index,
    state.remote!,
    _selectionGroups(state),
  );
}

/// F2 / the Rename button: exactly one selected entry, wherever it lives.
Future<void> _renameSelection(
  BuildContext context,
  WidgetRef ref,
  int index,
) async {
  final state = ref.read(paneProvider(index));
  if (state.remote == null) return;
  final groups = _selectionGroups(state);
  final files = [for (final g in groups) ...g.files];
  if (files.length != 1) return;
  final g = groups.single;
  final loc = _EntryLoc(
    parentPath: g.parentPath,
    file: files.single,
    siblings: state.childrenOf(g.parentPath) ?? const [],
    visibleSiblings: const [],
  );
  await _renameEntry(context, ref, index, state.remote!, loc);
}

void _stageSelection(
  BuildContext context,
  WidgetRef ref,
  int index, {
  required bool cut,
}) {
  final state = ref.read(paneProvider(index));
  if (state.remote == null) return;
  _stageGroups(
    context,
    ref,
    state.remote!,
    _selectionGroups(state),
    null,
    cut: cut,
  );
}

/// "Copy / Move to other pane": the selection, one conflict-checked transfer
/// per source folder, into the other pane's folder.
Future<void> _transferSelectionToOther(
  BuildContext context,
  WidgetRef ref,
  int index,
  JobType type,
) async {
  final from = ref.read(paneProvider(index));
  final to = ref.read(paneProvider(index == 0 ? 1 : 0));
  if (from.remote == null || to.remote == null) return;
  final groups = _selectionGroups(from);
  final ran = await _transferGroups(
    context,
    ref,
    srcRemote: from.remote!,
    groups: groups,
    destRemote: to.remote!,
    destPath: to.path,
    type: type,
    // The other pane's listing is already loaded - collision-check for free.
    knownNames: to.knownNames,
  );
  // Only on a real dispatch: a cancelled conflict prompt should leave the
  // selection alone so the user can retry without re-selecting. The panes
  // re-list through the jobs-done auto-refresh, as before.
  if (ran) ref.read(paneProvider(index).notifier).clearSelection();
}

/// Toolbar above a pane: nav buttons + editable path bar + selection actions.
/// Icon-size presets for the View menu (label → grid `maxCrossAxisExtent`).
const List<(String, double)> _viewSizePresets = [
  ('Extra large icons', 168.0),
  ('Large icons', 128.0),
  ('Medium icons', 96.0),
  ('Small icons', 72.0),
];

double _nearestPreset(double size) {
  var best = _viewSizePresets.first.$2;
  for (final (_, s) in _viewSizePresets) {
    if ((s - size).abs() < (best - size).abs()) best = s;
  }
  return best;
}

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
    final near = _nearestPreset(state.gridSize);
    final disabled = ref.watch(thumbnailsDisabledProvider);
    final thumbsOn = remote != null && thumbnailsOn(remote, disabled);

    return MenuAnchor(
      menuChildren: [
        for (final (label, size) in _viewSizePresets)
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
  Future<void> _newFolder(BuildContext context, WidgetRef ref) async {
    final name = await showNewFolderDialog(
      context,
      taken: state.entries.map((e) => e.name).toSet(),
    );
    if (name == null || state.remote == null) return;
    await ref.read(fileOpsProvider).newFolder(state.remote!, state.path, name);
    await ref.read(paneProvider(index).notifier).refresh();
  }

  // The selection verbs are the shared, tree-aware routines: in the tree the
  // selection may span folders and each entry resolves from its own parent.
  void _clip(BuildContext context, WidgetRef ref, {required bool cut}) =>
      _stageSelection(context, ref, index, cut: cut);

  Future<void> _paste(BuildContext context, WidgetRef ref) async {
    await pasteClipboardInto(context, ref, dest: state, paneIndex: index);
  }

  Future<void> _rename(BuildContext context, WidgetRef ref) =>
      _renameSelection(context, ref, index);

  Future<void> _delete(BuildContext context, WidgetRef ref) =>
      _deleteSelection(context, ref, index);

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
      _selectionGroups(state),
    );
  }

  Future<void> _transferToOther(
    BuildContext context,
    WidgetRef ref,
    JobType type,
  ) => _transferSelectionToOther(context, ref, index, type);
}

/// Opens the advanced Copy/Move/Sync (and Two-way) options dialog for pane
/// [index] and runs it. With a selection it transfers the selected entries;
/// with NO selection it transfers the whole current folder → destination (the
/// natural target for Sync / Two-way). Destination is the OTHER pane when it has
/// a remote open, otherwise the user picks one — so this works in single-pane
/// mode too.
///
/// Top-level so the phone's actions sheet fires the identical action as the
/// desktop Tools menu.
Future<void> runAdvancedTransfer(
  BuildContext context,
  WidgetRef ref,
  int index,
) async {
  final from = ref.read(paneProvider(index));
  if (from.remote == null) return;

  final other = ref.read(paneProvider(index == 0 ? 1 : 0));
  Remote dstRemote;
  String dstPath;
  if (other.remote != null) {
    dstRemote = other.remote!;
    dstPath = other.path;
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
    for (final g in _selectionGroups(from))
      for (final f in g.files) (parent: g.parentPath, file: f),
  ];
  final whole = selected.isEmpty; // no selection ⇒ whole-folder (Sync) transfer
  final options = await showTransferOptionsDialog(
    context,
    fromLabel: whole
        ? '${from.remote!.name}:${from.path}  (whole folder)'
        : '${from.remote!.name}:${from.path}  (${selected.length} selected)',
    toLabel: '${dstRemote.name}:$dstPath',
    // Run dispatches immediately here, so the destructive-Sync confirm
    // applies (task definition passes false and confirms nothing).
    isRunNow: true,
  );
  if (options == null) return;
  final svc = ref.read(transferServiceProvider);

  // Two-way sync (bisync) is a folder-pair operation, never per-file, and an
  // ad-hoc run has no saved baseline — so transferAdvancedRaw would auto-fire
  // a DESTRUCTIVE --resync. Run it exactly once on the current-folder ↔
  // destination-folder pair, behind a baseline confirm.
  if (options.mode == TransferMode.bisync) {
    if (!context.mounted) return;
    final choice = await showBisyncBaselineConfirm(
      context,
      path1Label: '${from.remote!.name}:${from.path}',
      path2Label: '${dstRemote.name}:$dstPath',
    );
    if (choice == null) return;
    await svc.transferAdvanced(
      srcRemote: from.remote!,
      srcPath: from.path,
      dstRemote: dstRemote,
      dstPath: dstPath,
      options: options.copyWith(dryRun: choice.dryRun || options.dryRun),
    );
    ref.read(paneProvider(index).notifier).clearSelection();
    return;
  }

  if (whole) {
    await svc.transferAdvanced(
      srcRemote: from.remote!,
      srcPath: from.path,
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
      );
    }
    ref.read(paneProvider(index).notifier).clearSelection();
  }
}

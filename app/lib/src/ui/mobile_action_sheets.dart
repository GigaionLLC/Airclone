import 'dart:async';

import 'quick_connect_dialog.dart';
import '../state/display_name.dart';
import '../state/quick/quick_connections.dart';
import 'network_stream_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../rclone/models/remote.dart';
import '../state/cloud_folders.dart';
import '../state/browser_controller.dart';
import '../state/clipboard_controller.dart';
import '../state/engine_controller.dart';
import '../state/file_undo.dart';
import '../state/folder_sizes.dart';
import 'folder_size_cell.dart';
import 'undo_action.dart';
import '../state/pane_layout.dart';
import '../state/reconnect.dart';
import '../state/remotes_provider.dart';
import '../state/thumbnail_prefs.dart';
import '../state/thumbnail_reload.dart';
import 'add_remote_dialog.dart';
import 'browser_pane.dart';
import 'column_header.dart';
import 'commands/app_commands.dart' show CommandScope;
import 'commands/open_terminal_action.dart';
import 'commands/split_commands.dart';
import 'commands/thumbnail_commands.dart' show loadAllThumbnails, refreshPane;
import 'connection_test_dialog.dart';
import 'encrypt_remote_dialog.dart';
import 'folder_tools.dart';
import 'icons/app_glyph.dart';
import 'layout_kit/menu_panel.dart';
import 'layout_kit/places.dart';
import 'layout_kit/side_order.dart';
import 'new_folder_action.dart';
import 'paste_action.dart';
import 'scan_from_desktop_sheet.dart';
import 'shell/remote_actions.dart' show askDeleteRemote;
import 'shell/sidebar_side.dart';
import 'storage_breakdown.dart';
import 'theme/tokens.dart';
import 'overflow_name.dart';

/// Phone action surfaces, all as modal BOTTOM SHEETS (big touch targets, a drag
/// handle, one tap to reach) rather than the desktop's small anchored dropdowns:
///
///  • [showMobileCreateSheet] — the browser's `+` FAB: add content (new folder,
///    upload from URL, paste).
///  • [showMobileActionsSheet] — the header `⋯`: everything else about the current
///    view (refresh, sort, view mode, thumbnails, split, folder tools). Flattened
///    — no more `⋯ → "All features…" →` second hop.
///  • [showMobileAddRemoteSheet] — the Cloud `+`: add / encrypt / import a remote.
///  • [showMobileRemoteSheet] — a remote row's `⋯`: test / edit / delete.
///
/// Every action reuses the exact desktop handler. Sheets that only fire-and-close
/// read state once; the actions sheet wraps its body in a [Consumer] so the sort
/// and view toggles update in place.

// ── shared building blocks ───────────────────────────────────────────────────

Widget _tile(
  AircloneColors c,
  IconData icon,
  String text,
  VoidCallback? onTap, {
  Widget? trailing,
  Color? tint,
}) => ListTile(
  enabled: onTap != null,
  leading: Icon(
    icon,
    size: 22,
    color: onTap == null ? c.textFaint : (tint ?? c.textMuted),
  ),
  title: Text(
    text,
    style: TextStyle(
      color: onTap == null ? c.textFaint : (tint ?? c.text),
      fontSize: 15,
    ),
  ),
  trailing: trailing,
  onTap: onTap,
);

Widget _sectionLabel(AircloneColors c, String text) => Padding(
  padding: const EdgeInsets.fromLTRB(Space.x4, Space.x3, Space.x4, Space.x1),
  child: Text(
    text.toUpperCase(),
    style: TextStyle(
      color: c.textFaint,
      fontSize: 11,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.6,
    ),
  ),
);

Future<T?> _sheet<T>(BuildContext context, WidgetBuilder body) =>
    showModalBottomSheet<T>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              body(ctx),
              const SizedBox(height: Space.x2),
            ],
          ),
        ),
      ),
    );

// ── + FAB: add content ───────────────────────────────────────────────────────

/// The browser FAB sheet — the "add something here" actions for pane [index]:
/// new folder, upload from a URL, and (only when the clipboard holds something)
/// paste. Fires against the CALLER's still-mounted [context]/[ref] after the
/// sheet pops.
Future<void> showMobileCreateSheet(
  BuildContext context,
  WidgetRef ref,
  int index,
) => _sheet<void>(context, (sheetCtx) {
  final c = AircloneTheme.of(sheetCtx);
  final state = ref.read(paneProvider(index));
  final remote = state.remote;
  final clipEmpty = ref.read(clipboardControllerProvider).isEmpty;
  void close() => Navigator.pop(sheetCtx);
  return Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _tile(
        c,
        Icons.create_new_folder_outlined,
        'New folder',
        remote == null
            ? null
            : () {
                close();
                createFolderIn(context, ref, index);
              },
      ),
      _tile(
        c,
        Icons.cloud_download_outlined,
        'Upload from URL',
        remote == null
            ? null
            : () {
                close();
                showCopyUrlDialog(context, ref, index);
              },
      ),
      // Unconditional, unlike the row above: a network stream is not on a
      // remote, so there is nothing to require one for.
      _tile(c, Icons.sensors, 'Open network stream', () {
        close();
        showNetworkStreamDialog(context);
      }),
      if (!clipEmpty)
        _tile(c, Icons.content_paste, 'Paste here', () async {
          close();
          await pasteClipboardInto(
            context,
            ref,
            dest: ref.read(paneProvider(index)),
            paneIndex: index,
          );
        }),
    ],
  );
});

// ── ⋯ header overflow: everything about the current view ─────────────────────

/// The flattened header-overflow sheet for pane [index]: refresh, sort, view
/// mode, thumbnails, the split-view controls, and the folder tools — in ONE
/// sheet. [search] and [home] are for a header that has no room for those two.
Future<void> showMobileActionsSheet(
  BuildContext context,
  WidgetRef ref,
  int index, {
  bool search = false,
  bool home = false,
}) => showModalBottomSheet<void>(
  context: context,
  showDragHandle: true,
  builder: (sheetCtx) => Consumer(
    builder: (_, wref, _) {
      final c = AircloneTheme.of(sheetCtx);
      final undo = wref.watch(undoHistoryProvider).firstOrNull;
      final undoRunning = wref.watch(undoRunningProvider);
      final state = wref.watch(paneProvider(index));
      final ctrl = wref.read(paneProvider(index).notifier);
      final remote = state.remote;
      final hasRemote = remote != null;
      final split = !wref.watch(singlePaneProvider);
      final blocked = splitBlocked(CommandScope(context, ref));
      final orientation = wref.watch(paneSplitOrientationProvider);
      final prefs = wref.watch(thumbnailPrefsProvider);
      final thumbsToggleable = hasRemote && !prefs.never;
      final thumbsOn = hasRemote && thumbnailsOn(remote, prefs);
      void close() => Navigator.pop(sheetCtx);

      Widget viewItem(String name, IconData icon, ViewMode mode) => _tile(
        c,
        icon,
        name,
        () => ctrl.setViewMode(mode), // stays open so you can compare
        trailing: state.viewMode == mode
            ? Icon(Icons.check, size: 18, color: c.primary)
            : null,
      );
      Widget sortItem(String name, SortKey key) => _tile(
        c,
        state.sortKey == key
            ? (state.ascending ? Icons.arrow_upward : Icons.arrow_downward)
            : Icons.swap_vert,
        name,
        () => ctrl.setSort(key), // stays open so you can flip direction
        trailing: state.sortKey == key
            ? Icon(Icons.check, size: 18, color: c.primary)
            : null,
      );
      Widget orientItem(String name, PaneSplitOrientation mode) => _tile(
        c,
        _orientationIcon(mode),
        name,
        () => wref.read(paneSplitOrientationProvider.notifier).set(mode),
        trailing: orientation == mode
            ? Icon(Icons.check, size: 18, color: c.primary)
            : null,
      );

      return SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (undo != null && !undoRunning)
                _tile(c, Icons.undo, undo.label, () {
                  close();
                  undoFileAction(context, ref, expected: undo);
                }),
              if (hasRemote) ...[
                _tile(c, Icons.refresh, 'Refresh', () {
                  close();
                  refreshPane(ref, index);
                }),
                if (home)
                  _tile(c, Icons.home_outlined, 'All locations', () {
                    close();
                    ctrl.clear();
                  }),
                if (search)
                  _tile(c, Icons.search, 'Search', () {
                    close();
                    ctrl.openSearchBox();
                  }),
                _sectionLabel(c, 'Sort by'),
                sortItem('Name', SortKey.name),
                sortItem('Size', SortKey.size),
                sortItem('Modified', SortKey.modified),
                _sectionLabel(c, 'View'),
                viewItem('List', Icons.view_list_outlined, ViewMode.list),
                viewItem('Grid', Icons.grid_view_outlined, ViewMode.grid),
                viewItem(
                  'Gallery',
                  Icons.photo_library_outlined,
                  ViewMode.media,
                ),
                _tile(
                  c,
                  Icons.image_outlined,
                  'Thumbnails',
                  thumbsToggleable
                      ? () => wref
                            .read(thumbnailPrefsProvider.notifier)
                            .toggle(thumbPlaceOf(remote))
                      : null,
                  trailing: Switch(
                    value: thumbsOn,
                    onChanged: thumbsToggleable
                        ? (_) => wref
                              .read(thumbnailPrefsProvider.notifier)
                              .toggle(thumbPlaceOf(remote))
                        : null,
                  ),
                ),
              ],
              _sectionLabel(c, 'Layout'),
              if (split && state.tabs.length < 2)
                _tile(c, Icons.add, 'New tab', () {
                  close();
                  ctrl.newTab();
                }),
              ListTile(
                leading: AppGlyph(
                  Glyph.splitView,
                  size: 22,
                  color: split ? c.primary : c.textMuted,
                  style: GlyphStyle.soft,
                ),
                title: Text(
                  split ? 'Close the split' : 'Split',
                  style: TextStyle(color: c.text, fontSize: 15),
                ),
                subtitle: blocked == null
                    ? null
                    : Text(
                        blocked,
                        style: TextStyle(color: c.textMuted, fontSize: 12),
                      ),
                onTap: () {
                  close();
                  toggleSplit(CommandScope(context, ref));
                },
              ),
              if (split) ...[
                _tile(c, Icons.close, 'Close this side', () {
                  close();
                  closeSplitSide(context, ref, index);
                }),
                orientItem('Adaptive', PaneSplitOrientation.adaptive),
                orientItem('Side by side', PaneSplitOrientation.sideBySide),
                orientItem('Stacked', PaneSplitOrientation.stacked),
              ],
              if (hasRemote) ...[
                _sectionLabel(c, 'Tools'),
                if (shownFolders(state).isNotEmpty)
                  _tile(
                    c,
                    Icons.straighten,
                    wref.watch(folderSizeBatchesProvider).containsKey((
                          remote: remote,
                          path: state.openFolder,
                        ))
                        ? 'Stop calculating folder sizes'
                        : 'Calculate sizes in this folder',
                    () {
                      close();
                      unawaited(
                        ref.read(folderSizesProvider.notifier).calculateAll((
                          remote: remote,
                          path: state.openFolder,
                        ), shownFolders(state)),
                      );
                    },
                  ),
                _tile(c, Icons.straighten, 'Folder size', () {
                  close();
                  showFolderSizeDialog(context, ref, index);
                }),
                _tile(c, Icons.donut_small, 'Storage breakdown', () {
                  close();
                  showStorageBreakdown(context, ref, index);
                }),
                _tile(c, Icons.delete_sweep_outlined, 'Empty trash', () {
                  close();
                  confirmEmptyTrash(context, ref, index);
                }),
                // In a narrow window of a computer, which has this sheet too.
                if (canOpenTerminal(wref, (
                  remote: remote,
                  path: state.openFolder,
                )))
                  _tile(c, Icons.terminal, 'Open in Terminal', () {
                    close();
                    openTerminalAt(context, ref, (
                      remote: remote,
                      path: state.openFolder,
                    ));
                  }),
                // Everything the desktop View/Tools menus have that isn't an
                // everyday action, folded behind one collapsed row so the sheet
                // stays short until you go looking.
                _AdvancedSection(
                  colors: c,
                  callerContext: context,
                  callerRef: ref,
                  index: index,
                  thumbsOn: thumbsOn,
                  onClose: close,
                ),
              ],
            ],
          ),
        ),
      );
    },
  ),
);

/// The "Advanced" group at the foot of the actions sheet: the desktop View menu's
/// thumbnail-cache controls plus the Tools menu's cross-pane operations.
///
/// Collapsed by default — the whole point of the phone sheet is that the common
/// actions are one tap away, and a dozen always-visible rows would bury them.
/// Every row calls the SAME function the desktop menu does, against the caller's
/// still-mounted context/ref (the sheet's own context dies with [onClose]).
class _AdvancedSection extends StatefulWidget {
  const _AdvancedSection({
    required this.colors,
    required this.callerContext,
    required this.callerRef,
    required this.index,
    required this.thumbsOn,
    required this.onClose,
  });

  final AircloneColors colors;
  final BuildContext callerContext;
  final WidgetRef callerRef;
  final int index;

  /// Thumbnail actions are pointless (and misleading) with thumbnails off, so
  /// they're hidden rather than disabled — matching the desktop View menu.
  final bool thumbsOn;

  /// Pops the sheet. Called before every action so the dialog/snackbar the
  /// action raises isn't stacked under it.
  final VoidCallback onClose;

  @override
  State<_AdvancedSection> createState() => _AdvancedSectionState();
}

class _AdvancedSectionState extends State<_AdvancedSection> {
  bool _open = false;

  void _run(VoidCallback action) {
    widget.onClose();
    action();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: () => setState(() => _open = !_open),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.x4,
              Space.x3,
              Space.x4,
              Space.x1,
            ),
            child: Row(
              children: [
                Text(
                  'ADVANCED',
                  style: TextStyle(
                    color: c.textFaint,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                  ),
                ),
                const Spacer(),
                Icon(
                  _open ? Icons.expand_less : Icons.expand_more,
                  size: 20,
                  color: c.textFaint,
                ),
              ],
            ),
          ),
        ),
        if (_open) ...[
          if (widget.thumbsOn) ...[
            _tile(
              c,
              Icons.refresh,
              'Reload thumbnails',
              () => _run(
                widget.callerRef.read(thumbnailReloadProvider.notifier).reload,
              ),
            ),
            _tile(
              c,
              Icons.download_for_offline_outlined,
              'Load all in this folder',
              () => _run(
                () => loadAllThumbnails(
                  widget.callerContext,
                  widget.callerRef,
                  widget.index,
                ),
              ),
            ),
            _tile(
              c,
              Icons.cached,
              'Rebuild thumbnails (clear cache)',
              () => _run(
                widget.callerRef.read(thumbnailReloadProvider.notifier).rebuild,
              ),
            ),
          ],
          _tile(
            c,
            Icons.sync,
            'Copy / Move / Sync this folder…',
            () => _run(
              () => runAdvancedTransfer(
                widget.callerContext,
                widget.callerRef,
                widget.index,
              ),
            ),
          ),
          _tile(
            c,
            Icons.compare_arrows,
            'Compare with the other side',
            () => _run(
              () => showCompareDialog(widget.callerContext, widget.callerRef),
            ),
          ),
        ],
      ],
    );
  }
}

// ── Cloud + : add / encrypt / import a remote ────────────────────────────────

Future<void> showMobileAddRemoteSheet(BuildContext context) =>
    _sheet<void>(context, (sheetCtx) {
      final c = AircloneTheme.of(sheetCtx);
      void run(VoidCallback f) {
        Navigator.pop(sheetCtx);
        f();
      }

      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _tile(
            c,
            Icons.add_link,
            'Add a remote',
            () => run(() => showAddRemoteDialog(context)),
          ),
          if (ProviderScope.containerOf(
            context,
            listen: false,
          ).read(quickConnectAllowedProvider))
            _tile(
              c,
              Icons.bolt,
              'Quick Connect',
              () => run(() => showQuickConnect(context)),
            ),
          _tile(
            c,
            Icons.lock_outline,
            'Encrypt a remote',
            () => run(() => showEncryptRemoteDialog(context)),
          ),
          _tile(
            c,
            Icons.qr_code_scanner,
            'Import QR Config',
            // Phone-first on-ramp: pull remotes off a computer by scanning the
            // Offline QR it shows (its Settings → "Export QR Config"). Through
            // the gate: a narrow window on a computer, or a phone's browser on
            // the Web UI, has this sheet too.
            () => run(() => importConfigByQr(context)),
          ),
        ],
      );
    });

// ── remote row ⋯ : test / edit / delete ──────────────────────────────────────

Future<void> showMobileRemoteSheet(
  BuildContext context,
  WidgetRef ref,
  Remote remote,
) => _sheet<void>(context, (sheetCtx) {
  final c = AircloneTheme.of(sheetCtx);
  void close() => Navigator.pop(sheetCtx);
  return Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(Space.x4, 0, Space.x4, Space.x2),
        child: OverflowName(
          remote.name,
          style: TextStyle(
            color: c.text,
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      const Divider(height: 1),
      _tile(c, Icons.wifi_tethering, 'Test connection', () {
        close();
        final client = ref.read(engineControllerProvider).client;
        if (client != null) showConnectionTest(context, client, remote);
      }),
      if (ref.read(quickActionsProvider).of(remote) case final q?) ...[
        _tile(c, Icons.bookmark_add_outlined, 'Save this connection', () {
          close();
          saveQuickConnection(context, ref, q);
        }),
        _tile(c, Icons.eject_outlined, 'Disconnect', () {
          close();
          askDisconnectQuick(context, ref, q);
        }),
      ],
      if (!remote.temporary)
        _tile(c, Icons.edit_outlined, 'Edit remote', () {
          close();
          showEditRemoteDialog(context, remote);
        }),
      if (!remote.temporary && ref.read(remoteUsesSignInProvider(remote.type)))
        _tile(c, Icons.login, 'Sign in again', () {
          close();
          showReconnectRemoteDialog(context, remote);
        }),
      if (!remote.temporary)
        _tile(c, Icons.delete_outline, 'Delete remote', () {
          close();
          _deleteRemote(context, ref, remote);
        }, tint: c.error),
      ..._moves(
        c,
        ref,
        KitPlace(
          kind: KitPlaceKind.remote,
          remote: remote,
          label: displayName(remote.name),
        ),
        close,
      ),
    ],
  );
});

/// What can be done with a folder or the storage of the first page: taking a
/// folder off it, and another place on it.
Future<void> showMobilePlaceSheet(
  BuildContext context,
  WidgetRef ref,
  KitPlace place,
) => _sheet<void>(context, (sheetCtx) {
  final c = AircloneTheme.of(sheetCtx);
  void close() => Navigator.pop(sheetCtx);
  return Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(Space.x4, 0, Space.x4, Space.x2),
        child: OverflowName(
          place.label,
          style: TextStyle(
            color: c.text,
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      const Divider(height: 1),
      if (place.kind == KitPlaceKind.favorite)
        _tile(c, Icons.push_pin, 'Unpin', () {
          close();
          unpinFolder(ref, place.remote, place.path);
        }),
      if (place.kind == KitPlaceKind.location)
        _tile(c, Icons.playlist_remove, 'Remove from this list', () {
          close();
          removeLocation(ref, place.remote.fs);
        }),
      ..._moves(c, ref, place, close),
    ],
  );
});

/// The rows that move [place], into a folder too, and those of its group.
List<Widget> _moves(
  AircloneColors c,
  WidgetRef ref,
  KitPlace place,
  VoidCallback close,
) => _rows(c, kitPlaceMoveRows(ref, aircloneCompactSide(ref), place), close);

/// The same for a folder of clouds.
Future<void> showMobileFolderSheet(
  BuildContext context,
  WidgetRef ref,
  String folder,
) => _sheet<void>(context, (sheetCtx) {
  final c = AircloneTheme.of(sheetCtx);
  return Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(Space.x4, 0, Space.x4, Space.x2),
        child: OverflowName(
          cloudFolderName(folder),
          style: TextStyle(
            color: c.text,
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      const Divider(height: 1),
      ..._rows(
        c,
        kitCloudFolderRows(ref, aircloneCompactSide(ref), folder),
        () => Navigator.pop(sheetCtx),
      ),
    ],
  );
});

/// [rows] of a menu, with those of a submenu below its name.
List<Widget> _rows(
  AircloneColors c,
  List<KitMenuEntry> rows,
  VoidCallback close,
) {
  Widget row(KitMenuItem item, IconData icon) => _tile(
    c,
    icon,
    item.label,
    !item.enabled
        ? null
        : () {
            close();
            item.onSelected?.call();
          },
  );
  const icons = {
    'Move up': Icons.arrow_upward,
    'Move down': Icons.arrow_downward,
    'New folder…': Icons.create_new_folder_outlined,
    'New folder inside…': Icons.create_new_folder_outlined,
    'Rename…': Icons.edit_outlined,
    'Remove the folder': Icons.folder_off_outlined,
    'No folder': Icons.vertical_align_top,
  };
  return [
    for (final e in rows)
      if (e is KitMenuItem)
        if (e.children case final children?) ...[
          _sectionLabel(c, e.label),
          for (final g in children().whereType<KitMenuItem>())
            row(
              g,
              icons[g.label] ??
                  (e.label == 'Move to folder'
                      ? Icons.folder_outlined
                      : Icons.undo),
            ),
        ] else
          row(e, icons[e.label] ?? Icons.undo),
  ];
}

/// Confirms then removes a remote from the rclone config (cloud files are
/// untouched). Ported from the old inline location-list menu.
Future<void> _deleteRemote(
  BuildContext context,
  WidgetRef ref,
  Remote remote,
) async {
  if (!await askDeleteRemote(context, remote)) return;
  // The caller (_MobileLocations) can unmount while the confirm dialog is up or
  // during the delete RPC — e.g. opening a remote swaps the locations list for
  // the browser — and its WidgetRef then throws a StateError if used. Guard every
  // post-await ref access on the caller's still-mounted context.
  if (!context.mounted) return;
  final client = ref.read(engineControllerProvider).client;
  if (client == null) return;
  try {
    await client.rpc('config/delete', {'name': remote.name});
  } catch (_) {
    /* surfaced via the (unchanged) list if it fails */
  }
  if (!context.mounted) return;
  for (final pane in const [0, 1]) {
    if (ref.read(paneProvider(pane)).remote == remote) {
      ref.read(paneProvider(pane).notifier).clear();
    }
  }
  ref.invalidate(remotesProvider);
}

IconData _orientationIcon(PaneSplitOrientation o) => switch (o) {
  PaneSplitOrientation.adaptive => Icons.auto_awesome_mosaic_outlined,
  PaneSplitOrientation.sideBySide => Icons.view_column_outlined,
  PaneSplitOrientation.stacked => Icons.view_agenda_outlined,
};

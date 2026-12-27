import 'dart:math' show min;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../quick_connect_dialog.dart';
import '../../state/quick/quick_connections.dart';
import '../../rclone/models/remote.dart';
import '../../state/android_native.dart';
import '../../state/browser_controller.dart';
import '../../state/engine_controller.dart';
import '../../state/explorer_places.dart';
import '../../state/host_platform.dart';
import '../../state/local_locations.dart';
import '../../state/reconnect.dart';
import '../../state/remotes_provider.dart';
import '../../state/side_bar_order.dart';
import '../add_remote_dialog.dart';
import '../commands/window_scope.dart';
import '../encrypt_remote_dialog.dart';
import '../engine_gate.dart';
import '../home_view.dart';
import '../commands/open_terminal_action.dart';
import '../commands/side_panes.dart';
import '../commands/split_commands.dart' show openOnOtherSide;
import '../layout_kit/menu_panel.dart';
import '../layout_kit/place_drop.dart';
import '../layout_kit/cloud_folder_actions.dart';
import '../layout_kit/cloud_tree.dart';
import '../layout_kit/places.dart';
import '../layout_kit/side_list.dart';
import '../layout_kit/side_order.dart';
import '../pane_drag.dart';
import '../theme/tokens.dart';
import 'remote_actions.dart';
import 'sidebar_actions.dart';
import 'sidebar_remote_tile.dart';
import 'sidebar_section_header.dart';
import 'sidebar_side.dart';

/// Locations with the pinned folders, disks and cloud remotes, each a collapsible
/// section, in the order the user gave them.
class ShellSidebar extends ConsumerStatefulWidget {
  const ShellSidebar({super.key});

  @override
  ConsumerState<ShellSidebar> createState() => _ShellSidebarState();
}

class _ShellSidebarState extends ConsumerState<ShellSidebar> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Only ever a copy, whatever the keys say.
  void _copy(PaneDragData files, KitPlace to, {bool? move}) {
    final w = windowOf(context, ref);
    to.path.isEmpty
        ? copyToRemoteRoot(w.context, w.ref, files, to.remote)
        : dropOnPlace(w.context, w.ref, files, to, move: false);
  }

  Widget _tile(
    KitPlace p,
    SideBarGroup group, {
    KitGap? above,
    KitGap? below,
    CloudRow? row,
    required bool selected,
    required VoidCallback onTap,
    IconData? icon,
    List<KitMenuEntry> Function()? rows,
  }) {
    List<KitMenuEntry> all() {
      final folder = (remote: p.remote, path: p.path);
      final own = [
        if (ref.read(sidePanesProvider).sides.splits)
          KitMenuItem(
            label: 'Open on the other side',
            onSelected: () => openOnOtherSide(
              context,
              ref,
              ref.read(activePaneProvider),
              p.remote,
              p.path,
            ),
          ),
        // Asked now: a remote can have been mounted since the side bar was drawn.
        if (canOpenTerminal(ref, folder))
          KitMenuItem(
            label: 'Open in Terminal',
            onSelected: () => openTerminalAt(context, ref, folder),
          ),
        ...?rows?.call(),
      ];
      final moves = kitPlaceMoveRows(ref, aircloneSide, p);
      // They begin with a line.
      return [...own, ...own.isEmpty ? moves.skip(1) : moves];
    }

    final kind = p.localKind;
    return KitSideRow(
      key: ValueKey('${p.kind.name} ${p.address}'),
      place: p,
      group: group,
      above: above,
      below: below,
      // The menu has a button here, so resting on a row is only for dragging it.
      onMenu: (_) {},
      child: _inset(
        row ?? CloudRow(place: p, parent: '', depth: 0),
        KitPlaceDropArea(
          place: p,
          onDrop: _copy,
          alwaysCopies: true,
          // A folder of another program can be pinned here, and nothing else.
          fromOutside: false,
          borderRadius: BorderRadius.circular(Radii.sm),
          label: aircloneDropLabel,
          child: SidebarRemoteTile(
            remote: p.remote,
            label: p.label,
            path: p.path,
            selected: selected,
            leadingIcon: icon ?? airclonePlaceIcon(p),
            leadingIconColor:
                kind != null &&
                    AircloneTheme.chromeOf(context).colouredFolderIcons
                ? localKindAccent(kind)
                : null,
            onTap: onTap,
            rows: all,
          ),
        ),
      ),
    );
  }

  /// A folder of clouds. A click folds it.
  Widget _folder(CloudRow row, {required bool selected}) => KitSideRow(
    key: ValueKey(row.key),
    folder: row.folder,
    group: SideBarGroup.clouds,
    above: row.above,
    below: row.below,
    onMenu: (_) {},
    child: _inset(
      row,
      SidebarFolderTile(
        row: row,
        selected: selected,
        onTap: () => foldCloudRow(ref, row),
        rows: () => kitCloudFolderRows(ref, aircloneSide, row.folder),
      ),
    ),
  );

  static Widget _inset(CloudRow row, Widget child) => Padding(
    padding: EdgeInsetsDirectional.only(start: Space.x4 * min(row.depth, 6)),
    child: child,
  );

  Widget _heading(
    SideBarGroup group,
    String label,
    String key, {
    KitGap? whole,
    KitGap? below,
    Widget? trailing,
  }) => KitSideRow(
    key: ValueKey('heading ${group.name}'),
    heading: true,
    folder: group == SideBarGroup.clouds ? '' : null,
    group: group,
    whole: whole,
    below: below,
    onMenu: (_) {},
    child: SidebarSectionHeader(
      label: label,
      sectionKey: key,
      onMenu: (at) =>
          showSideMenu(context, kitGroupRows(ref, aircloneSide, group), at),
      trailing: trailing,
    ),
  );

  // ── Locations (editable: + picker · drag-drop folders · remove), and pins ──
  List<Widget> _locations(AircloneColors c, bool collapsed) {
    final pins = aircloneSide.watchPins(ref);
    final active = ref.watch(activePaneProvider);
    final here = ref.watch(
      paneProvider(active).select((s) => (s.remote, s.openFolder)),
    );
    final pinIsHere = pins.any(
      (p) =>
          p.kind == KitPlaceKind.favorite &&
          here.$1 == p.remote &&
          here.$2 == p.path,
    );
    const last = (list: SideBarList.pins, before: null, into: '');
    final shown = !collapsed && pins.isNotEmpty;
    return [
      _heading(
        SideBarGroup.pins,
        'LOCATIONS',
        'locations',
        whole: shown ? kitGapAt(SideBarList.pins, pins, 0) : last,
        below: shown ? null : last,
        // No + on iOS: there is no arbitrary filesystem to add a folder from,
        // and no picker that could grant one. Offering a button that cannot
        // work is worse than not offering it.
        trailing: HostPlatform.isIOS
            ? null
            : IconButton(
                onPressed: () => addFolderViaPicker(ref),
                icon: const Icon(Icons.add, size: 16),
                tooltip: 'Add a folder…',
                color: c.textMuted,
                visualDensity: VisualDensity.compact,
              ),
      ),
      if (!collapsed && pins.isEmpty)
        KitSideRow(
          key: const ValueKey('no locations'),
          group: SideBarGroup.pins,
          whole: last,
          below: last,
          // A folder of this Mac cannot be dropped in the sandbox of the Mac App
          // Store. It has to be added first.
          child: _hint(
            c,
            ref.watch(foldersNeedGrantProvider)
                ? 'Click + to add a folder.'
                : 'Drag a folder here, or click + to add one.',
          ),
        ),
      if (shown)
        for (final (i, p) in pins.indexed)
          _tile(
            p,
            SideBarGroup.pins,
            above: kitGapAt(SideBarList.pins, pins, i),
            below: kitGapAt(SideBarList.pins, pins, i + 1),
            selected: p.kind == KitPlaceKind.favorite
                ? here.$1 == p.remote && here.$2 == p.path
                : here.$1 == p.remote && !pinIsHere,
            onTap: () => p.kind == KitPlaceKind.favorite
                ? openSidePlace(ref, p)
                : openOrToggleRemote(ref, active, p.remote),
            rows: () => [
              KitMenuItem(
                label: p.kind == KitPlaceKind.favorite
                    ? 'Unpin'
                    : 'Remove from sidebar',
                onSelected: () => p.kind == KitPlaceKind.favorite
                    ? unpinFolder(ref, p.remote, p.path)
                    : removeLocation(ref, p.remote.fs),
              ),
            ],
          ),
    ];
  }

  // ── Disks (auto-detected) ──────────────────────────────────────────────────
  // Only when there ARE any. iOS has no browsable filesystem and a sandboxed
  // Mac App Store build cannot be granted "/", so both leave this list empty
  // - and an empty section header is just a heading over nothing.
  List<Widget> _disks(bool collapsed) {
    final drives = ref.watch(drivePlacesProvider);
    if (drives.isEmpty) return const [];
    final active = ref.watch(activePaneProvider);
    final open = ref.watch(paneProvider(active).select((s) => s.remote));
    return [
      _heading(SideBarGroup.computer, 'DISKS', 'disks'),
      if (!collapsed)
        for (final d in drives)
          _tile(
            d,
            SideBarGroup.computer,
            selected: open == d.remote,
            onTap: () => openOrToggleRemote(ref, active, d.remote),
          ),
    ];
  }

  // ── What the file manager of this computer has on its left side ─────────────
  List<Widget> _fromExplorer(bool collapsed) {
    final places = ref.watch(explorerPlacesOnceProvider);
    if (places.isEmpty) return const [];
    final active = ref.watch(activePaneProvider);
    final open = ref.watch(paneProvider(active).select((s) => s.remote));
    return [
      _heading(
        SideBarGroup.explorer,
        explorerPlacesName.toUpperCase(),
        'explorer',
      ),
      if (!collapsed)
        for (final p in places)
          _tile(
            p,
            SideBarGroup.explorer,
            selected: open == p.remote,
            onTap: () => openOrToggleRemote(ref, active, p.remote),
          ),
    ];
  }

  // ── Cloud (rclone remotes) ─────────────────────────────────────────────────
  List<Widget> _cloud(AircloneColors c, bool collapsed) {
    final active = ref.watch(activePaneProvider);
    final open = ref.watch(paneProvider(active).select((s) => s.remote));
    final ready = ref.watch(engineControllerProvider).isReady;
    return [
      _heading(
        SideBarGroup.clouds,
        'CLOUD',
        'cloud',
        trailing: ready
            ? PopupMenuButton<String>(
                icon: Icon(Icons.add, size: 16, color: c.textMuted),
                tooltip: 'Add or encrypt a remote',
                onSelected: (v) {
                  if (v == 'add') {
                    showAddRemoteDialog(context);
                  } else if (v == 'quick') {
                    showQuickConnect(context);
                  } else if (v == 'encrypt') {
                    showEncryptRemoteDialog(context);
                  } else if (v == 'folder') {
                    newCloudFolder(ref);
                  }
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(
                    value: 'add',
                    child: Text('Add a remote…'),
                  ),
                  if (ref.read(quickConnectAllowedProvider))
                    const PopupMenuItem(
                      value: 'quick',
                      child: Text('Quick Connect…'),
                    ),
                  const PopupMenuItem(
                    value: 'encrypt',
                    child: Text('Encrypt a remote…'),
                  ),
                  const PopupMenuItem(
                    value: 'folder',
                    child: Text('New folder…'),
                  ),
                ],
              )
            : IconButton(
                onPressed: null,
                icon: const Icon(Icons.add, size: 16),
                tooltip: 'Start the engine to add a remote',
                color: c.textMuted,
                visualDensity: VisualDensity.compact,
              ),
      ),
      if (!collapsed)
        ...ref
            .watch(remotesProvider)
            .when(
              data: (list) {
                if (ref.watch(cloudsNoteProvider) case final note?) {
                  return [_hint(c, note)];
                }
                if (list.isEmpty) {
                  return [
                    if (ref.watch(engineControllerProvider).isReady)
                      _hint(c, 'No cloud remotes yet — click + to add one.'),
                  ];
                }
                final rows =
                    ref.watch(cloudRowsProvider).valueOrNull ?? const [];
                return [
                  for (final row in rows)
                    if (row.place case final p?)
                      _tile(
                        p,
                        SideBarGroup.clouds,
                        row: row,
                        above: row.above,
                        below: row.below,
                        icon: Icons.cloud_outlined,
                        selected: open == p.remote,
                        onTap: () => openOrToggleRemote(ref, active, p.remote),
                        rows: () => _remoteRows(p.remote),
                      )
                    else
                      _folder(
                        row,
                        selected: open != null && row.hides(placeKey(open, '')),
                      ),
                ];
              },
              loading: () => [
                const Padding(
                  padding: EdgeInsets.all(Space.x4),
                  child: Center(
                    child: SizedBox(
                      height: 18,
                      width: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                ),
              ],
              error: (e, _) => [
                Padding(
                  padding: const EdgeInsets.all(Space.x4),
                  child: Text(
                    '$e',
                    style: TextStyle(color: c.error, fontSize: 12),
                  ),
                ),
              ],
            ),
    ];
  }

  List<KitMenuEntry> _remoteRows(Remote r) => [
    KitMenuItem(
      label: 'Test connection',
      onSelected: () => runConnectionTest(context, ref, r),
    ),
    KitMenuItem(
      label: 'Edit remote…',
      onSelected: () => showEditRemoteDialog(context, r),
    ),
    if (ref.read(remoteUsesSignInProvider(r.type)))
      KitMenuItem(
        label: 'Sign in again…',
        onSelected: () => showReconnectRemoteDialog(context, r),
      ),
    KitMenuItem(
      label: 'Duplicate remote…',
      onSelected: () => duplicateRemote(context, ref, r),
    ),
    const KitMenuSeparator(),
    KitMenuItem(
      label: 'Delete remote',
      onSelected: () => confirmDeleteRemote(context, ref, r),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    final collapsed = ref.watch(collapsedSectionsProvider);
    // Read when a menu opens, so to be known by then.
    for (final r
        in ref.watch(remotesProvider).valueOrNull ?? const <Remote>[]) {
      ref.watch(remoteUsesSignInProvider(r.type));
    }
    return Container(
      color: c.surface,
      child: KitSideList(
        side: aircloneSide,
        look: aircloneSideLook(context),
        scroll: _scroll,
        child: CustomScrollView(
          controller: _scroll,
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: Space.x2),
              sliver: SliverList.list(
                children: [
                  // Android: local browsing needs All Files Access — prompt until
                  // granted.
                  if (ref.watch(needsFileAccessProvider))
                    const StorageAccessBanner(),
                  for (final g in aircloneSide.watchGroups(ref))
                    ...switch (g) {
                      SideBarGroup.pins => _locations(
                        c,
                        collapsed.contains('locations'),
                      ),
                      SideBarGroup.explorer => _fromExplorer(
                        collapsed.contains('explorer'),
                      ),
                      SideBarGroup.computer => _disks(
                        collapsed.contains('disks'),
                      ),
                      SideBarGroup.clouds => _cloud(
                        c,
                        collapsed.contains('cloud'),
                      ),
                    },
                ],
              ),
            ),
            // Folders dropped below the last row are pinned too.
            const SliverFillRemaining(
              hasScrollBody: false,
              child: KitSideRow(
                whole: (list: SideBarList.pins, before: null, into: ''),
                child: SizedBox(width: double.infinity, height: Space.x5),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Widget _hint(AircloneColors c, String text) => Padding(
  padding: const EdgeInsets.all(Space.x3),
  child: Text(text, style: TextStyle(color: c.textFaint, fontSize: 12)),
);

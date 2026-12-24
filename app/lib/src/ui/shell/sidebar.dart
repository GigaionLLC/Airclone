import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/models/remote.dart';
import '../../state/android_native.dart';
import '../../state/browser_controller.dart';
import '../../state/engine_controller.dart';
import '../../state/host_platform.dart';
import '../../state/local_locations.dart';
import '../../state/reconnect.dart';
import '../../state/remotes_provider.dart';
import '../add_remote_dialog.dart';
import '../encrypt_remote_dialog.dart';
import '../engine_gate.dart';
import '../home_view.dart';
import '../native_drag.dart';
import '../commands/side_panes.dart';
import '../commands/open_terminal_action.dart';
import '../commands/split_commands.dart' show openOnOtherSide;
import '../theme/tokens.dart';
import 'remote_actions.dart';
import 'sidebar_actions.dart';
import 'sidebar_remote_tile.dart';
import 'sidebar_section_header.dart';

/// Locations, disks and cloud remotes, each a collapsible section.
class ShellSidebar extends ConsumerWidget {
  const ShellSidebar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AircloneTheme.of(context);
    final remotes = ref.watch(remotesProvider);
    final userLocations = ref.watch(userLocationsProvider);
    final drives = ref.watch(drivesProvider);
    final collapsed = ref.watch(collapsedSectionsProvider);
    final active = ref.watch(activePaneProvider);
    final selectedRemote = ref.watch(paneProvider(active)).remote;
    final engineReady = ref.watch(engineControllerProvider).isReady;
    // Per-skin chrome drives sidebar presentation (selection style, header
    // casing, coloured folder icons) — see SkinChrome.
    final chrome = AircloneTheme.chromeOf(context);
    final colouredIcons = chrome.colouredFolderIcons;
    final roomForOther = ref.watch(
      sidePanesProvider.select((p) => p.sides.splits),
    );

    Widget tile(
      Remote r,
      IconData icon, {
      VoidCallback? onDelete,
      VoidCallback? onEdit,
      VoidCallback? onDuplicate,
      VoidCallback? onReconnect,
      VoidCallback? onTest,
      String deleteLabel = 'Remove',
      Color? iconColor,
    }) => NativePaneDropRegion(
      onDrop: (data) => copyToRemoteRoot(context, ref, data, r),
      highlightColor: c.primary,
      borderRadius: BorderRadius.circular(Radii.sm),
      child: SidebarRemoteTile(
        remote: r,
        selected: r == selectedRemote,
        leadingIcon: icon,
        leadingIconColor: iconColor,
        onTap: () => openOrToggleRemote(ref, active, r),
        onOpenOther: roomForOther
            ? () => openOnOtherSide(context, ref, active, r, '')
            : null,
        openTerminal: () {
          final folder = (remote: r, path: '');
          return canOpenTerminal(ref, folder)
              ? () => openTerminalAt(context, ref, folder)
              : null;
        },
        onDelete: onDelete,
        onEdit: onEdit,
        onDuplicate: onDuplicate,
        onReconnect: onReconnect,
        onTest: onTest,
        deleteLabel: deleteLabel,
      ),
    );

    final children = <Widget>[
      // Android: local browsing needs All Files Access — prompt until granted.
      if (ref.watch(needsFileAccessProvider)) const StorageAccessBanner(),
      // ── Locations (editable: + picker · drag-drop folders · remove) ──────────
      SidebarSectionHeader(
        label: 'LOCATIONS',
        sectionKey: 'locations',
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
      if (!collapsed.contains('locations'))
        NativePaneDropRegion(
          // OS folders dropped here are added to the sidebar (no in-app drop).
          onOsDrop: () =>
              (paths: (paths) => addDroppedFolders(ref, paths), data: null),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (userLocations.isEmpty)
                _hint(c, 'Drag a folder here, or click + to add one.'),
              for (final loc in userLocations)
                tile(
                  loc.remote,
                  localKindIcon(loc.kind),
                  iconColor: colouredIcons ? localKindAccent(loc.kind) : null,
                  onDelete: () => ref
                      .read(userLocationsProvider.notifier)
                      .remove(loc.remote.fs),
                  deleteLabel: 'Remove from sidebar',
                ),
            ],
          ),
        ),

      // ── Disks (auto-detected) ────────────────────────────────────────────────
      // Only when there ARE any. iOS has no browsable filesystem and a sandboxed
      // Mac App Store build cannot be granted "/", so both leave this list empty
      // - and an empty section header is just a heading over nothing.
      if (drives.isNotEmpty)
        const SidebarSectionHeader(label: 'DISKS', sectionKey: 'disks'),
      if (drives.isNotEmpty && !collapsed.contains('disks'))
        for (final d in drives)
          tile(
            d.remote,
            localKindIcon(d.kind),
            iconColor: colouredIcons ? localKindAccent(d.kind) : null,
          ),

      // ── Cloud (rclone remotes) ───────────────────────────────────────────────
      SidebarSectionHeader(
        label: 'CLOUD',
        sectionKey: 'cloud',
        trailing: engineReady
            ? PopupMenuButton<String>(
                icon: Icon(Icons.add, size: 16, color: c.textMuted),
                tooltip: 'Add or encrypt a remote',
                onSelected: (v) {
                  if (v == 'add') {
                    showAddRemoteDialog(context);
                  } else if (v == 'encrypt') {
                    showEncryptRemoteDialog(context);
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'add', child: Text('Add a remote…')),
                  PopupMenuItem(
                    value: 'encrypt',
                    child: Text('Encrypt a remote…'),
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
      if (!collapsed.contains('cloud'))
        ...remotes.when(
          data: (list) => list.isEmpty
              ? [_hint(c, 'No cloud remotes yet — click + to add one.')]
              : [
                  for (final r in list)
                    tile(
                      r,
                      Icons.cloud_outlined,
                      onTest: () => runConnectionTest(context, ref, r),
                      onEdit: () => showEditRemoteDialog(context, r),
                      onReconnect: ref.watch(remoteUsesSignInProvider(r.type))
                          ? () => showReconnectRemoteDialog(context, r)
                          : null,
                      onDuplicate: () => duplicateRemote(context, ref, r),
                      onDelete: () => confirmDeleteRemote(context, ref, r),
                      deleteLabel: 'Delete remote',
                    ),
                ],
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
              child: Text('$e', style: TextStyle(color: c.error, fontSize: 12)),
            ),
          ],
        ),
    ];

    return Container(
      color: c.surface,
      child: ListView(
        padding: const EdgeInsets.symmetric(horizontal: Space.x2),
        children: children,
      ),
    );
  }
}

Widget _hint(AircloneColors c, String text) => Padding(
  padding: const EdgeInsets.all(Space.x3),
  child: Text(text, style: TextStyle(color: c.textFaint, fontSize: 12)),
);

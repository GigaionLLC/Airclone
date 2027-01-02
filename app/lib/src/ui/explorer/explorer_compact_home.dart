import 'dart:math';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/display_name.dart';
import '../../state/quick/quick_connections.dart';
import '../quick_connect_dialog.dart';
import '../../state/browser_controller.dart';
import '../../state/remotes_provider.dart';
import '../../state/side_bar_order.dart';
import '../commands/app_commands.dart';
import '../layout_kit/cloud_tree.dart';
import '../layout_kit/places.dart';
import '../layout_kit/side_order.dart';
import '../overflow_name.dart';
import '../theme/tokens.dart';
import 'explorer_compact_commands.dart';
import 'explorer_compact_sheet.dart';
import 'explorer_form.dart';
import 'explorer_nav_row_button.dart';
import 'explorer_side.dart';
import 'explorer_style.dart';
import 'explorer_this_pc.dart' show ExplorerPcGroup;
import 'explorer_this_pc_tile.dart';

/// This page as a side bar, which it stands for on a phone. A group is called what
/// its title says.
final _side = KitSide(
  groups: {
    SideBarGroup.pins: ExplorerPcGroup.folders.title,
    SideBarGroup.computer: ExplorerPcGroup.drives.title,
    SideBarGroup.clouds: ExplorerPcGroup.cloud.title,
  },
  pinTo: explorerSide.pinTo,
  emptyPins: false,
  icons: explorerSide.icons,
);

/// This PC for fingers: the same tiles as `ExplorerThisPc`, opened with one
/// press, each with a button for its menu, and nothing to select.
class ExplorerCompactHome extends ConsumerStatefulWidget {
  const ExplorerCompactHome({super.key, required this.pane});
  final int pane;

  @override
  ConsumerState<ExplorerCompactHome> createState() =>
      _ExplorerCompactHomeState();
}

class _ExplorerCompactHomeState extends ConsumerState<ExplorerCompactHome> {
  int get pane => widget.pane;
  late final _names = OverflowNameSizer(onFonts: () => setState(() {}));

  @override
  void dispose() {
    _names.dispose();
    super.dispose();
  }

  /// From here on there are two columns.
  static const _two = 560.0;

  void _addRemote(BuildContext context, WidgetRef ref) =>
      showExplorerCompactCommands(
        context,
        ref,
        title: 'Add a remote',
        scope: (w) => CommandScope(w.context, w.ref),
        groups: (_) => [ExplorerCompactCommands.remotes],
      );

  @override
  Widget build(BuildContext context) {
    final filter = ref.watch(paneProvider(pane).select((s) => s.filter));
    final filtering = filter.trim().isNotEmpty;
    List<KitPlace> shown(List<KitPlace> places) => filtering
        ? [
            for (final p in places)
              if (matchesName(p.label, filter)) p,
          ]
        : places;
    final remotes = ref.watch(remotePlacesProvider);
    final scale = max(1.0, MediaQuery.textScalerOf(context).scale(12) / 12);
    final s = ExplorerStyle.of(context);

    void menu(KitPlace p) =>
        showExplorerCompactPlaceMenu(context, ref, p, side: _side);

    Widget tile(KitPlace p) => Row(
      children: [
        Expanded(
          child: ExplorerPlaceTile(
            key: ValueKey(p),
            place: p,
            selected: false,
            ring: false,
            paneActive: true,
            onPress: () =>
                ref.read(paneProvider(pane).notifier).goTo(p.remote, p.path),
            onOpen: () =>
                ref.read(paneProvider(pane).notifier).goTo(p.remote, p.path),
            onNewTab: () => openPlaceInTab(ref, p),
            onMenu: (_) => menu(p),
            onDrop: null,
          ),
        ),
        ExplorerChromeButton(
          icon: FluentIcons.more_vertical_20_regular,
          tooltip: 'Menu of ${displayName(p.label)}',
          iconSize: 20,
          muted: true,
          onPressed: () => menu(p),
        ),
      ],
    );

    return LayoutBuilder(
      builder: (context, box) {
        final columns = box.maxWidth < _two ? 1 : 2;
        List<Widget> group(
          ExplorerPcGroup group,
          List<KitPlace> places, [
          List<Widget> extra = const [],
          List<Widget> folders = const [],
          String? note,
        ]) => [
          if (places.isNotEmpty || extra.isNotEmpty || folders.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  Space.x3,
                  Space.x4,
                  Space.x3,
                  Space.x1,
                ),
                child: Semantics(
                  header: true,
                  child: Text(
                    group.title,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: s.c.textMuted,
                    ),
                  ),
                ),
              ),
            ),
            if (note != null)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: Space.x3,
                    vertical: Space.x2,
                  ),
                  child: Text(note, style: TextStyle(color: s.c.textMuted)),
                ),
              ),
            ...folders,
            ExplorerTileRows(
              context,
              _names,
              places: places,
              extra: extra,
              columns: columns,
              width: (box.maxWidth - 2 * Space.x1) / columns,
              // Remotes have one more line of text than disks.
              height: (group == ExplorerPcGroup.cloud ? 76.0 : 62.0) * scale,
              beside: ExplorerSizing.of(context).button,
            ).sliver(tile),
          ],
        ];
        final rows = filtering
            ? const <CloudRow>[]
            : ref.watch(cloudRowsProvider).valueOrNull ?? const [];
        final folders = <Widget>[];
        if (rows.any((r) => r.isFolder)) {
          for (var i = 0; i < rows.length; i++) {
            final row = rows[i];
            final inset = Space.x4 * min(row.depth, 6);
            Widget sliver;
            if (row.isFolder) {
              sliver = SliverToBoxAdapter(
                child: ExplorerFolderTile(
                  row,
                  onTap: () => foldCloudRow(ref, row),
                  onMenu: () =>
                      showExplorerCompactFolderMenu(context, ref, row.folder),
                ),
              );
            } else {
              // Those that stand together, side by side where there is room.
              final from = i;
              while (i + 1 < rows.length &&
                  !rows[i + 1].isFolder &&
                  rows[i + 1].depth == row.depth) {
                i++;
              }
              sliver = ExplorerTileRows(
                context,
                _names,
                places: [for (final r in rows.sublist(from, i + 1)) r.place!],
                columns: columns,
                width: (box.maxWidth - 2 * Space.x1 - inset) / columns,
                height: 76.0 * scale,
                beside: ExplorerSizing.of(context).button,
              ).sliver(tile);
            }
            folders.add(
              SliverPadding(
                padding: EdgeInsets.only(left: inset),
                sliver: sliver,
              ),
            );
          }
        }
        // In the order of the navigation pane, which it stands for here.
        final slivers = [
          for (final g in _side.watchGroups(ref))
            ...switch (g) {
              SideBarGroup.pins => group(
                ExplorerPcGroup.folders,
                shown(_side.watchPins(ref)),
              ),
              SideBarGroup.explorer => const <Widget>[],
              SideBarGroup.computer => group(
                ExplorerPcGroup.drives,
                shown(ref.watch(drivePlacesProvider)),
              ),
              SideBarGroup.clouds => group(
                ExplorerPcGroup.cloud,
                folders.isEmpty
                    ? shown(remotes.valueOrNull ?? const [])
                    : const [],
                [
                  if (remotes.hasError && !remotes.isLoading)
                    ExplorerActionTile(
                      icon: FluentIcons.arrow_clockwise_24_regular,
                      label: 'Could not load the remotes. Retry',
                      onTap: () => ref.invalidate(remotesProvider),
                    ),
                  ExplorerActionTile.add(onTap: () => _addRemote(context, ref)),
                  if (ref.watch(quickConnectAllowedProvider))
                    ExplorerActionTile(
                      icon: FluentIcons.flash_24_regular,
                      label: 'Quick Connect',
                      onTap: () => showQuickConnect(context),
                    ),
                ],
                folders,
                ref.watch(cloudsNoteProvider),
              ),
            },
        ];
        _names.sweep();
        return RefreshIndicator(
          onRefresh: () => ref.refresh(remotesProvider.future),
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(
                  Space.x1,
                  0,
                  Space.x1,
                  Space.x5,
                ),
                sliver: SliverMainAxisGroup(slivers: slivers),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// A folder of clouds, over what is in it.
class ExplorerFolderTile extends StatelessWidget {
  const ExplorerFolderTile(
    this.row, {
    super.key,
    required this.onTap,
    required this.onMenu,
  });
  final CloudRow row;
  final VoidCallback onTap;
  final VoidCallback onMenu;

  @override
  Widget build(BuildContext context) {
    final s = ExplorerStyle.of(context);
    return Row(
      children: [
        Expanded(
          child: Semantics(
            button: true,
            expanded: row.empty ? null : row.open,
            child: InkWell(
              onTap: onTap,
              onLongPress: onMenu,
              borderRadius: BorderRadius.circular(Radii.sm),
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: kMinInteractiveDimension,
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Space.x3),
                  child: Row(
                    children: [
                      Icon(
                        row.empty || !row.open
                            ? FluentIcons.chevron_right_16_regular
                            : FluentIcons.chevron_down_16_regular,
                        size: 16,
                        color: row.empty ? Colors.transparent : s.c.textMuted,
                      ),
                      const SizedBox(width: Space.x2),
                      Icon(
                        FluentIcons.folder_24_regular,
                        size: 24,
                        color: s.c.textMuted,
                      ),
                      const SizedBox(width: Space.x3),
                      Expanded(
                        child: OverflowName(
                          row.name,
                          style: TextStyle(fontSize: 14, color: s.c.text),
                        ),
                      ),
                      const SizedBox(width: Space.x2),
                      Text(
                        row.says,
                        style: TextStyle(fontSize: 12, color: s.c.textMuted),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
        ExplorerChromeButton(
          icon: FluentIcons.more_vertical_20_regular,
          tooltip: 'Menu of ${displayName(row.name)}',
          iconSize: 20,
          muted: true,
          onPressed: onMenu,
        ),
      ],
    );
  }
}

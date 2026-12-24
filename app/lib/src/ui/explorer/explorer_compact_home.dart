import 'dart:math';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../../state/remotes_provider.dart';
import '../../state/side_bar_order.dart';
import '../commands/app_commands.dart';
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
          tooltip: 'Menu of ${p.label}',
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
        ]) => [
          if (places.isNotEmpty || extra.isNotEmpty) ...[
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
        // In the order of the navigation pane, which it stands for here.
        final slivers = [
          for (final g in _side.watchGroups(ref))
            ...switch (g) {
              SideBarGroup.pins => group(
                ExplorerPcGroup.folders,
                _side.watchPins(ref),
              ),
              SideBarGroup.explorer => const <Widget>[],
              SideBarGroup.computer => group(
                ExplorerPcGroup.drives,
                ref.watch(drivePlacesProvider),
              ),
              SideBarGroup.clouds =>
                group(ExplorerPcGroup.cloud, remotes.valueOrNull ?? const [], [
                  if (remotes.hasError && !remotes.isLoading)
                    ExplorerActionTile(
                      icon: FluentIcons.arrow_clockwise_24_regular,
                      label: 'Could not load the remotes. Retry',
                      onTap: () => ref.invalidate(remotesProvider),
                    ),
                  ExplorerActionTile.add(onTap: () => _addRemote(context, ref)),
                ]),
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

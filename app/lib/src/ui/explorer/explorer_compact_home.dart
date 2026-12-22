import 'dart:math';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../../state/remotes_provider.dart';
import '../commands/app_commands.dart';
import '../theme/tokens.dart';
import 'explorer_compact_commands.dart';
import 'explorer_compact_sheet.dart';
import 'explorer_nav_pane_place.dart';
import 'explorer_nav_row_button.dart';
import 'explorer_style.dart';
import 'explorer_this_pc.dart' show ExplorerPcGroup;
import 'explorer_this_pc_tile.dart';

/// This PC for fingers: the same tiles as `ExplorerThisPc`, opened with one
/// press, each with a button for its menu, and nothing to select.
class ExplorerCompactHome extends ConsumerWidget {
  const ExplorerCompactHome({super.key, required this.pane});
  final int pane;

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
  Widget build(BuildContext context, WidgetRef ref) {
    final remotes = ref.watch(explorerRemotesProvider);
    final scale = max(1.0, MediaQuery.textScalerOf(context).scale(12) / 12);
    final s = ExplorerStyle.of(context);

    Widget tile(ExplorerPlace p) => Row(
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
            onNewTab: () => explorerOpenInTab(ref, p),
            onMenu: (_) => showExplorerCompactPlaceMenu(context, ref, p),
            onDrop: null,
          ),
        ),
        ExplorerChromeButton(
          icon: FluentIcons.more_vertical_20_regular,
          tooltip: 'Menu of ${p.label}',
          iconSize: 20,
          muted: true,
          onPressed: () => showExplorerCompactPlaceMenu(context, ref, p),
        ),
      ],
    );

    return LayoutBuilder(
      builder: (context, box) {
        final columns = box.maxWidth < _two ? 1 : 2;
        List<Widget> group(
          ExplorerPcGroup group,
          List<ExplorerPlace> places, [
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
            SliverGrid.builder(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                // Remotes have one more line of text than disks.
                mainAxisExtent:
                    (group == ExplorerPcGroup.cloud ? 76.0 : 62.0) * scale,
              ),
              itemCount: places.length + extra.length,
              itemBuilder: (_, i) => i < places.length
                  ? tile(places[i])
                  : extra[i - places.length],
            ),
          ],
        ];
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
                sliver: SliverMainAxisGroup(
                  slivers: [
                    ...group(
                      ExplorerPcGroup.folders,
                      ref.watch(explorerPinsProvider),
                    ),
                    ...group(
                      ExplorerPcGroup.drives,
                      ref.watch(explorerDrivesProvider),
                    ),
                    ...group(
                      ExplorerPcGroup.cloud,
                      remotes.valueOrNull ?? const [],
                      [
                        if (remotes.hasError && !remotes.isLoading)
                          ExplorerActionTile(
                            icon: FluentIcons.arrow_clockwise_24_regular,
                            label: 'Could not load the remotes. Retry',
                            onTap: () => ref.invalidate(remotesProvider),
                          ),
                        ExplorerActionTile.add(
                          onTap: () => _addRemote(context, ref),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

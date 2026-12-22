import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/window_tabs.dart';
import '../commands/app_commands.dart';
import 'mac_button.dart';
import 'mac_icons.dart';
import 'mac_menus.dart';
import 'mac_style.dart';
import 'mac_toolbar.dart' show macHome;

/// The tabs of the window, all equally wide. Nothing while there is only one.
///
/// Stand-in: no dragging, and no drops on a tab.
class MacTabs extends ConsumerWidget {
  const MacTabs({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(windowTabsProvider);
    if (all.tabs.length < 2) return const SizedBox.shrink();
    final s = MacStyle.of(context);
    final height = s.size.tabTrack;
    return Padding(
      padding: const EdgeInsets.all(MacSizes.toolbarGap / 2),
      child: Row(
        children: [
          Expanded(
            child: Container(
              height: height,
              decoration: BoxDecoration(
                color: s.stripe,
                borderRadius: BorderRadius.circular(height / 2),
              ),
              child: LayoutBuilder(
                builder: (context, box) => ListView.builder(
                  scrollDirection: Axis.horizontal,
                  itemCount: all.tabs.length,
                  itemExtent: max(96, box.maxWidth / all.tabs.length),
                  itemBuilder: (_, i) => _Tab(
                    key: ValueKey(all.tabs[i].id),
                    tab: all.tabs[i],
                    front: i == all.current,
                  ),
                ),
              ),
            ),
          ),
          MacCommandButton(AppCommands.newTab),
        ],
      ),
    );
  }
}

class _Tab extends ConsumerWidget {
  const _Tab({super.key, required this.tab, required this.front});
  final WindowTab tab;
  final bool front;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = MacStyle.of(context);
    final tabs = ref.read(windowTabsProvider.notifier);
    final home = tab.sides[tab.side].isHome;
    return Semantics(
      selected: front,
      button: true,
      child: GestureDetector(
        onSecondaryTapUp: (d) => showMacMenu(
          context,
          MacMenu.tab,
          CommandScope(context, ref, clickedTab: tab.id),
          at: d.globalPosition,
        ),
        child: InkWell(
          onTap: () => tabs.select(tab.id),
          customBorder: const StadiumBorder(),
          child: Container(
            margin: const EdgeInsets.all(3),
            decoration: ShapeDecoration(
              color: front ? s.capsule : null,
              shape: const StadiumBorder(),
            ),
            child: Row(
              children: [
                MacToolbarButton(
                  glyph: Glyph.close,
                  label: 'Close tab',
                  onPressed: () => tabs.close(tab.id),
                ),
                Expanded(
                  child: Text(
                    home ? macHome : tab.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: s.text(11),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

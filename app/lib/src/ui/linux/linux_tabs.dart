import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/window_tabs.dart';
import '../commands/app_commands.dart';
import 'linux_button.dart';
import 'linux_header.dart' show linuxPlaces;
import 'linux_icons.dart';
import 'linux_menus.dart';
import 'linux_style.dart';

/// The tabs of the window, all equally wide. Nothing while there is only one.
///
/// Stand-in: no dragging, no drops on a tab, and no closing by the middle button.
class LinuxTabs extends ConsumerWidget {
  const LinuxTabs({super.key});

  static const double _least = 96;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final all = ref.watch(windowTabsProvider);
    if (all.tabs.length < 2) return const SizedBox.shrink();
    final s = LinuxStyle.of(context);
    return Container(
      height: s.size.tabStrip,
      color: s.strip,
      padding: const EdgeInsets.symmetric(
        horizontal: LinuxSizes.tabInset - LinuxSizes.tabGap / 2,
      ),
      child: LayoutBuilder(
        builder: (context, box) => ListView.builder(
          scrollDirection: Axis.horizontal,
          primary: false,
          itemCount: all.tabs.length,
          itemExtent: max(_least, box.maxWidth / all.tabs.length),
          itemBuilder: (_, i) => _Tab(
            key: ValueKey(all.tabs[i].id),
            tab: all.tabs[i],
            front: i == all.current,
          ),
        ),
      ),
    );
  }
}

class _Tab extends ConsumerStatefulWidget {
  const _Tab({super.key, required this.tab, required this.front});
  final WindowTab tab;
  final bool front;

  @override
  ConsumerState<_Tab> createState() => _TabState();
}

class _TabState extends ConsumerState<_Tab> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final s = LinuxStyle.of(context);
    final tab = widget.tab;
    final tabs = ref.read(windowTabsProvider.notifier);
    final radius = BorderRadius.circular(LinuxSizes.radius);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: LinuxSizes.tabGap / 2),
        child: MouseRegion(
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: Semantics(
            selected: widget.front,
            button: true,
            child: GestureDetector(
              onSecondaryTapUp: (d) => showLinuxMenu(
                context,
                LinuxMenu.tab,
                CommandScope(context, ref, clickedTab: tab.id),
                at: d.globalPosition,
              ),
              child: InkWell(
                onTap: () => tabs.select(tab.id),
                borderRadius: radius,
                hoverColor: Colors.transparent,
                child: Ink(
                  height: s.size.tab,
                  decoration: BoxDecoration(
                    color: widget.front
                        ? s.field
                        : _hover
                        ? s.color.tabHover
                        : null,
                    borderRadius: radius,
                  ),
                  child: Row(
                    children: [
                      SizedBox(width: s.size.button),
                      Expanded(
                        child: Text(
                          tab.sides[tab.side].isHome ? linuxPlaces : tab.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: widget.front ? s.title : s.body,
                        ),
                      ),
                      SizedBox(
                        width: s.size.button,
                        child: widget.front || _hover
                            ? LinuxButton(
                                glyph: Glyph.close,
                                label: 'Close tab',
                                iconSize: 12,
                                onPressed: () => tabs.close(tab.id),
                              )
                            : null,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

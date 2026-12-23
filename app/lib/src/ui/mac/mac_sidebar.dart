import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../../state/explorer_view.dart' show ExplorerFileAsk, askExplorerFiles;
import '../../state/shell_layout.dart';
import '../commands/app_commands.dart';
import '../layout_kit/places.dart';
import 'mac_icons.dart';
import 'mac_menus.dart';
import 'mac_sidebar_row.dart';
import 'mac_style.dart';

/// The places on the left, over the whole height of the window.
///
/// `MacShell` looks for this widget to know that the keyboard is on a place, and
/// then keeps the keys that are for files away from them.
///
/// Stand-in: no folding, no drops, no rings.
class MacSidebar extends ConsumerWidget {
  const MacSidebar({super.key, required this.most});

  /// The widest it can be in this window.
  final double most;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = MacStyle.of(context);
    final here = ref.watch(
      paneProvider(ref.watch(activePaneProvider)).select(
        (p) => p.remote == null ? null : placeKey(p.remote!, p.openFolder),
      ),
    );
    final sections = [
      ('Favorites', ref.watch(pinnedPlacesProvider), true),
      (
        'Cloud',
        ref.watch(remotePlacesProvider).valueOrNull ?? const <KitPlace>[],
        true,
      ),
      ('Locations', ref.watch(drivePlacesProvider), false),
    ];
    // The deepest place that holds the open folder.
    final all = [for (final (_, places, _) in sections) ...places];
    KitPlace? current;
    for (final p in all) {
      if (here == null || !placeIsWithin(here, p.address)) continue;
      if (p.address.length > (current?.address.length ?? 0)) current = p;
    }

    void open(KitPlace place) {
      openPlace(ref, place);
      askExplorerFiles(
        ref,
        ref.read(activePaneProvider),
        ExplorerFileAsk.focus,
      );
    }

    final width = ref
        .watch(sidebarWidthProvider)
        .clamp(
          MacSizes.sidebarMinWidth,
          max<double>(MacSizes.sidebarMinWidth, most),
        );
    return SizedBox(
      width: width,
      child: Stack(
        children: [
          Positioned.fill(
            child: Material(
              color: s.sidebar,
              child: ListView(
                primary: false,
                padding: EdgeInsets.only(
                  top: s.size.toolbar,
                  bottom: MacSizes.sidebarInset,
                ),
                children: [
                  for (final (title, places, accent) in sections) ...[
                    if (places.isNotEmpty || title == 'Cloud')
                      MacSidebarTitle(title),
                    for (final p in places)
                      MacSidebarRow(
                        glyph: macPlaceGlyph(p),
                        label: p.label,
                        selected: identical(p, current),
                        accent: accent,
                        onTap: () => open(p),
                        onMenu: (at) => showMacMenu(
                          context,
                          MacMenu.place,
                          CommandScope(context, ref, place: macPlace(p)),
                          at: at,
                        ),
                      ),
                    if (title == 'Cloud')
                      MacSidebarRow(
                        glyph: Glyph.add,
                        label: 'Add a remote\u2026',
                        accent: false,
                        onTap: () => AppCommands.addRemote.call(
                          CommandScope(context, ref),
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
          PositionedDirectional(
            end: 0,
            top: 0,
            bottom: 0,
            width: s.size.grip,
            child: MouseRegion(
              cursor: SystemMouseCursors.resizeLeftRight,
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onHorizontalDragUpdate: (d) =>
                    ref
                        .read(sidebarWidthProvider.notifier)
                        .state = (width + d.delta.dx).clamp(
                      MacSizes.sidebarMinWidth,
                      MacSizes.sidebarMaxWidth,
                    ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

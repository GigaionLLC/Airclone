import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/shell_layout.dart';
import '../layout_kit/sides.dart';
import 'explorer_content.dart';
import 'explorer_form.dart';
import 'explorer_frame.dart';
import 'explorer_nav_pane.dart';
import 'explorer_regions.dart';
import 'explorer_side_overlay.dart';

/// Smaller windows and tablets: the bars of the wide form over one main area.
/// The navigation pane comes over the files from its button, and stands beside
/// them only on a wide tablet; the details always come over them.
class ExplorerMediumShell extends ConsumerWidget {
  const ExplorerMediumShell({super.key, required this.content});
  final Widget content;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final menus = explorerMenus(context, ref);
    final docked =
        ExplorerFormScope.of(context).docksNav &&
        ref.watch(sidebarVisibleProvider);
    final window = MediaQuery.sizeOf(context).width;
    final least = leastSplitWidth(
      context,
      touch: ExplorerSizing.of(context).touch,
    );
    return ExplorerFrame(
      navButton: true,
      child: ExplorerSideOverlay(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (docked)
              ExplorerRegion(
                child: ExplorerNavPane(
                  onMenu: menus.place,
                  onDrop: menus.drop,
                  room: window - least,
                ),
              ),
            Expanded(
              child: KitSidesRoom(
                width: window - (docked ? ExplorerNavPane.minWidth : 0),
                child: content,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

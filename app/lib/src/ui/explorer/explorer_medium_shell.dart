import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/engine_controller.dart';
import '../../state/pane_layout.dart';
import '../../state/shell_layout.dart';
import '../layout_kit/sides.dart';
import '../inspector_panel.dart' show inspectorVisibleProvider;
import 'explorer_content.dart';
import 'explorer_details_pane.dart';
import 'explorer_form.dart';
import 'explorer_frame.dart';
import 'explorer_nav_pane.dart';
import 'explorer_regions.dart';
import 'explorer_session.dart';
import 'explorer_side_overlay.dart';
import 'explorer_wide_shell.dart';

/// Smaller windows and tablets: the bars of the wide form over one main area.
/// The navigation pane comes over the files from its button, and stands beside
/// them only on a wide tablet. The details always stand beside them: over them
/// they hid the files at the edge, with no way to get at those.
class ExplorerMediumShell extends ConsumerWidget {
  const ExplorerMediumShell({super.key, required this.content});
  final Widget content;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final menus = explorerMenus(context, ref);
    final window = MediaQuery.sizeOf(context).width;
    final docked =
        ExplorerFormScope.of(context).docksNav &&
        ref.watch(sidebarVisibleProvider);
    final least = leastSplitWidth(
      context,
      touch: ExplorerSizing.of(context).touch,
    );
    final details =
        ref.watch(explorerSessionProvider) &&
        ref.watch(engineControllerProvider.select((e) => e.isReady)) &&
        ref.watch(inspectorVisibleProvider);
    final files = ref.watch(singlePaneProvider)
        ? ExplorerWideShell.leastFiles
        : least;
    final side = details
        ? min(
            ref.watch(explorerDetailsWidthProvider),
            max(
              ExplorerDetailsPane.minWidth,
              window - files - (docked ? ExplorerNavPane.minWidth : 0),
            ),
          )
        : 0.0;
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
                  room: window - side - least,
                ),
              ),
            Expanded(
              child: KitSidesRoom(
                width:
                    window -
                    (docked ? ExplorerNavPane.minWidth : 0) -
                    (details ? ExplorerDetailsPane.minWidth : 0),
                child: content,
              ),
            ),
            if (details)
              ExplorerRegion(child: ExplorerDetailsPane(width: side)),
          ],
        ),
      ),
    );
  }
}

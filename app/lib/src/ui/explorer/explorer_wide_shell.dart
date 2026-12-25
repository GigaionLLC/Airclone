import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/engine_controller.dart';
import '../../state/pane_layout.dart';
import '../../state/shell_layout.dart';
import '../inspector_panel.dart' show inspectorVisibleProvider;
import '../layout_kit/sides.dart';
import 'explorer_content.dart';
import 'explorer_details_pane.dart';
import 'explorer_frame.dart';
import 'explorer_nav_pane.dart';
import 'explorer_preview_pane.dart';
import 'explorer_regions.dart';
import 'explorer_session.dart';

/// The full window: tabs, address and commands over the whole width; below them
/// the navigation pane, the files and the details side by side; and a status bar
/// with the transfers.
class ExplorerWideShell extends ConsumerWidget {
  const ExplorerWideShell({super.key, required this.content});
  final Widget content;

  /// What dragging a side pane wide leaves for the files.
  static const double leastFiles = 320;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final menus = explorerMenus(context, ref);
    final window = MediaQuery.sizeOf(context).width;
    final ready =
        ref.watch(explorerSessionProvider) &&
        ref.watch(engineControllerProvider.select((e) => e.isReady));
    final details = ready && ref.watch(inspectorVisibleProvider);
    final preview = ready && !details && ref.watch(previewPaneVisibleProvider);
    final nav = ref.watch(sidebarVisibleProvider);
    final files = ref.watch(singlePaneProvider)
        ? leastFiles
        : leastSplitWidth(context, touch: false);
    // A small window squeezes it without forgetting the chosen width.
    final sideWidth = !details && !preview
        ? 0.0
        : min(
            ref.watch(explorerDetailsWidthProvider),
            max(
              ExplorerDetailsPane.minWidth,
              window - files - (nav ? ExplorerNavPane.minWidth : 0),
            ),
          );
    return ExplorerFrame(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (nav)
            ExplorerRegion(
              child: ExplorerNavPane(
                onMenu: menus.place,
                onDrop: menus.drop,
                room: window - sideWidth - files,
              ),
            ),
          Expanded(
            child: KitSidesRoom(
              width:
                  window -
                  (nav ? ExplorerNavPane.minWidth : 0) -
                  (details || preview ? ExplorerDetailsPane.minWidth : 0),
              child: content,
            ),
          ),
          if (details)
            ExplorerRegion(child: ExplorerDetailsPane(width: sideWidth)),
          if (preview)
            ExplorerRegion(child: ExplorerPreviewPane(width: sideWidth)),
        ],
      ),
    );
  }
}

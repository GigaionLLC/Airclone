import 'dart:math';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../../state/engine_controller.dart';
import '../../state/explorer_view.dart';
import '../../state/shell_layout.dart';
import '../commands/side_panes.dart';
import '../layout_kit/home_pick.dart';
import '../layout_kit/places.dart';
import 'explorer_command_bar.dart';
import 'explorer_form.dart';
import 'explorer_menu_commands.dart';
import 'explorer_nav_row.dart';
import 'explorer_nav_row_button.dart';
import 'explorer_regions.dart';
import 'explorer_split_button.dart';
import 'explorer_status_bar.dart';
import 'explorer_style.dart';
import 'explorer_tabs.dart';
import 'explorer_tabs_button.dart';
import 'explorer_title_bar.dart';

/// The bars around the main area of the wide and medium forms: tabs, address and
/// commands above [child] and the status bar below it. In a short window they
/// share a single row and there is no status bar.
class ExplorerFrame extends ConsumerWidget {
  const ExplorerFrame({super.key, required this.child, this.navButton = false});
  final Widget child;

  /// Puts the button for the navigation pane before Back.
  final bool navButton;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ExplorerStyle.of(context);
    final address = ExplorerNavRow(
      leading: navButton ? const ExplorerNavButton() : null,
      onFocusFiles: ({required first}) => askExplorerFiles(
        ref,
        ref.read(activePaneProvider),
        first ? ExplorerFileAsk.focusFirst : ExplorerFileAsk.focus,
      ),
    );
    final short = ExplorerFormScope.of(context).short;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (short)
          LayoutBuilder(
            builder: (context, box) => ColoredBox(
              color: s.chrome,
              child: Row(
                children: [
                  Expanded(child: ExplorerRegion(child: address)),
                  const ExplorerSplitButton(),
                  const ExplorerTabsButton(),
                  SizedBox(
                    width: max(
                      ExplorerCommandBar.leastWidth(context),
                      // The address goes first until it has room for a folder.
                      min(
                        box.maxWidth * .36,
                        box.maxWidth - 440 - ExplorerSizing.of(context).button,
                      ),
                    ),
                    child: const ExplorerRegion(
                      child: ExplorerCommandBar(dense: true),
                    ),
                  ),
                ],
              ),
            ),
          )
        else ...[
          ExplorerTitleBar(
            child: ExplorerRegion(
              child: ExplorerTabStrip(
                onMenu: (id, at) =>
                    showExplorerTabMenu(context, ref, tabId: id, at: at),
              ),
            ),
          ),
          ExplorerRegion(child: address),
          const ExplorerRegion(child: ExplorerCommandBar()),
        ],
        Divider(height: 1, thickness: 1, color: s.c.border),
        Expanded(child: child),
        if (!short) const ExplorerRegion(child: ExplorerWindowStatus()),
      ],
    );
  }
}

/// Shows and hides the navigation pane, wherever it is.
class ExplorerNavButton extends ConsumerWidget {
  const ExplorerNavButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(sidePanesProvider);
    ref.watch(sidebarVisibleProvider);
    final panes = ref.read(sidePanesProvider.notifier);
    final shown = panes.isShown(SidePane.navigation);
    return ExplorerChromeButton(
      key: const ValueKey('nav-button'),
      icon: FluentIcons.navigation_20_regular,
      tooltip: shown ? 'Hide navigation pane' : 'Show navigation pane',
      onPressed: () => panes.toggle(SidePane.navigation),
    );
  }
}

/// The status bar of the window, which counts places instead of files on This
/// PC.
class ExplorerWindowStatus extends ConsumerWidget {
  const ExplorerWindowStatus({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pane = ref.watch(activePaneProvider);
    final home = ref.watch(
      paneProvider(
        pane,
      ).select((st) => st.remote == null && !st.activeIsConsole),
    );
    return ExplorerStatusBar(
      landing:
          !home || !ref.watch(engineControllerProvider.select((e) => e.isReady))
          ? null
          : ExplorerStatusTexts.landing(
              items:
                  ref.watch(pinnedPlacesProvider).length +
                  ref.watch(drivePlacesProvider).length +
                  (ref.watch(remotePlacesProvider).valueOrNull?.length ?? 0),
              selected: ref.watch(homePickedProvider(pane)) == null ? 0 : 1,
            ),
    );
  }
}

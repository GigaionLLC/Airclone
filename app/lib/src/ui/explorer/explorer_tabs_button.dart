import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/display_name.dart';
import '../../state/window_tabs.dart';
import '../commands/app_commands.dart';
import '../commands/command_menus.dart';
import '../layout_kit/menu.dart';
import '../layout_kit/menu_panel.dart';
import 'explorer_form.dart';
import 'explorer_menu.dart';
import 'explorer_menu_commands.dart';
import 'explorer_nav_row_button.dart';
import 'explorer_style.dart';

/// The tabs where there is no room for a row of them: how many there are, and
/// under it a menu with every tab and what can be done with the one in front.
class ExplorerTabsButton extends ConsumerWidget {
  const ExplorerTabsButton({super.key, this.onPressed});

  /// Instead of the menu.
  final VoidCallback? onPressed;

  void _menu(BuildContext context, WidgetRef ref) {
    final state = ref.read(windowTabsProvider);
    if (state.tabs.isEmpty) return;
    final box = context.findRenderObject()! as RenderBox;
    showExplorerMenuBelow(context, box.localToGlobal(Offset.zero) & box.size, [
      for (final (i, tab) in state.tabs.indexed)
        KitMenuItem(
          label: tab.label,
          tooltip: displayName(tab.location),
          mark: CommandMark.radio,
          on: i == state.current,
          onSelected: () =>
              ref.read(windowTabsProvider.notifier).select(tab.id),
        ),
      const KitMenuSeparator(),
      ...explorerMenuRows(CommandScope(context, ref), CommandMenus.tab),
    ]);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(windowTabsProvider.select((s) => s.tabs.length));
    final s = ExplorerStyle.of(context);
    return Builder(
      builder: (context) => ExplorerChromeButton(
        key: const ValueKey('tabs-button'),
        tooltip: count == 1 ? 'Tabs: 1 open' : 'Tabs: $count open',
        width: ExplorerSizing.of(context).button + 4,
        onPressed: onPressed ?? () => _menu(context, ref),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Icon(FluentIcons.square_24_regular, size: 24, color: s.c.text),
            // A number in a drawn box, so it does not grow with the text.
            MediaQuery.withNoTextScaling(
              child: Text(
                count > 99 ? '99' : '$count',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: s.c.text,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

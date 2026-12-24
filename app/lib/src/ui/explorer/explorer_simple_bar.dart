import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../commands/app_commands.dart';
import '../layout_kit/text_size.dart';
import '../overflow_name.dart';
import '../theme/tokens.dart';
import 'explorer_command_bar.dart';
import 'explorer_form.dart';
import 'explorer_frame.dart';
import 'explorer_home.dart';
import 'explorer_nav_pane_label.dart';
import 'explorer_nav_row_button.dart';
import 'explorer_style.dart';
import 'explorer_tabs_button.dart';

/// One row with the least a window can do with: the navigation pane, a way back,
/// where it is, the tabs, and every command in "See more".
class ExplorerSimpleBar extends ConsumerWidget {
  const ExplorerSimpleBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ExplorerStyle.of(context);
    final provider = paneProvider(ref.watch(activePaneProvider));
    final ctrl = ref.read(provider.notifier);
    final home = explorerHomeName(ref);
    final (title, whole, back) = ref.watch(
      provider.select(
        (st) => (
          st.activeIsConsole
              ? 'Console'
              : st.segments.lastOrNull ?? st.remote?.name ?? home,
          st.remote != null && !st.activeIsConsole && st.path.isEmpty,
          ctrl.canBack && !st.activeIsConsole,
        ),
      ),
    );
    final style = TextStyle(
      fontSize: 14,
      fontWeight: FontWeight.w600,
      color: s.c.text,
    );
    return Container(
      // Higher where the name of a remote takes more lines.
      constraints: BoxConstraints(
        minHeight: scaledHeight(context, ExplorerSizing.of(context).navRow),
      ),
      decoration: BoxDecoration(
        color: s.chrome,
        border: Border(bottom: BorderSide(color: s.c.border)),
      ),
      child: Row(
        children: [
          const SizedBox(width: Space.x1),
          const ExplorerNavButton(),
          ExplorerChromeButton(
            icon: FluentIcons.arrow_left_20_regular,
            tooltip: AppCommands.back.label(CommandScope(context, ref)),
            onPressed: back ? ctrl.back : null,
          ),
          const SizedBox(width: Space.x2),
          Expanded(
            child: whole
                ? OverflowName(title, style: style)
                : ExplorerPlaceLabel(title, style: style),
          ),
          const ExplorerTabsButton(),
          SizedBox(
            width: ExplorerCommandBar.moreWidth(context),
            child: const ExplorerCommandBar(onlyMore: true),
          ),
        ],
      ),
    );
  }
}

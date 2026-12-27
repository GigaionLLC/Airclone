import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/display_name.dart';
import '../../state/browser_controller.dart' show PaneKind;
import '../../state/device_form.dart';
import '../../state/window_tabs.dart';
import '../commands/app_commands.dart';
import '../commands/command_menus.dart';
import '../commands/window_scope.dart';
import '../layout_kit/service_logo.dart';
import '../layout_kit/text_size.dart';
import '../overflow_name.dart';
import '../theme/tokens.dart';
import 'explorer_command_icons.dart';
import 'explorer_compact_sheet.dart';
import 'explorer_home.dart';
import 'explorer_nav_row_button.dart';
import 'explorer_style.dart';

/// Every open tab: press one to go there, close it, or hold it for its menu.
Future<void> showExplorerCompactTabs(BuildContext context, WidgetRef ref) =>
    showExplorerCompactPage<void>(
      context,
      ExplorerCompactTabs(window: windowOf(context, ref)),
    );

class ExplorerCompactTabs extends ConsumerWidget {
  const ExplorerCompactTabs({super.key, required this.window});

  /// For the commands, which can outlive the sheet.
  final WindowScope window;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(windowTabsProvider);
    final tabs = ref.read(windowTabsProvider.notifier);
    final s = ExplorerStyle.of(context);
    final scope = CommandScope(window.context, window.ref);
    void done() => Navigator.of(context).pop();
    Widget command(AppCommand c) => TextButton.icon(
      style: TextButton.styleFrom(
        foregroundColor: s.c.text,
        minimumSize: const Size(48, 48),
        visualDensity: VisualDensity.standard,
        textStyle: barButtonText(context).copyWith(fontSize: 14),
      ),
      onPressed: c.blocked(scope) != null && c.byKey == null
          ? null
          : () {
              done();
              final now = CommandScope(window.context, window.ref);
              // Split says why it cannot.
              c.byKey == null ? c.call(now) : c.byKey!(now);
            },
      icon: explorerCommandArt(c, scope, size: 20),
      label: Text(
        c == AppCommands.splitView && c.isOn!(scope)
            ? 'Close the split'
            : c.label(scope),
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExplorerCompactTitle(
          state.tabs.length == 1 ? '1 tab' : '${state.tabs.length} tabs',
        ),
        Flexible(
          child: ListView.builder(
            shrinkWrap: true,
            itemCount: state.tabs.length,
            itemBuilder: (_, i) {
              final tab = state.tabs[i];
              return _TabRow(
                key: ValueKey(tab.id),
                tab: tab,
                front: i == state.current,
                onPressed: () {
                  done();
                  tabs.select(tab.id);
                },
                // The last one leaves an empty tab behind.
                onClose: () => tabs.close(tab.id),
                onMenu: () => showExplorerCompactCommands(
                  context,
                  ref,
                  title: displayName(tab.label),
                  scope: (_) => CommandScope(
                    window.context,
                    window.ref,
                    clickedTab: tab.id,
                  ),
                  groups: (_) => CommandMenus.tab,
                ),
              );
            },
          ),
        ),
        Divider(height: 1, thickness: 1, color: s.c.border),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.x2),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            children: [
              command(AppCommands.newTab),
              command(AppCommands.splitView),
              command(AppCommands.reopenTab),
            ],
          ),
        ),
      ],
    );
  }
}

class _TabRow extends ConsumerWidget {
  const _TabRow({
    super.key,
    required this.tab,
    required this.front,
    required this.onPressed,
    required this.onClose,
    required this.onMenu,
  });
  final WindowTab tab;
  final bool front;
  final VoidCallback onPressed;
  final VoidCallback onClose;
  final VoidCallback onMenu;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ExplorerStyle.of(context);
    final side = tab.front;
    return Material(
      color: front ? s.toggled : Colors.transparent,
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              button: true,
              selected: front,
              child: InkWell(
                onTap: onPressed,
                onLongPress: onMenu,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 60),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      Space.x4,
                      Space.x2,
                      Space.x2,
                      Space.x2,
                    ),
                    child: Row(
                      children: [
                        ServiceLogo(
                          side.remote,
                          child: Icon(
                            tab.kind == PaneKind.console
                                ? FluentIcons.window_console_20_regular
                                : side.isHome
                                ? explorerHomeIcon(
                                    ref.watch(deviceFormProvider),
                                  )
                                : FluentIcons.folder_20_regular,
                            size: 22,
                            color: front ? s.c.primary : s.c.textMuted,
                          ),
                        ),
                        const SizedBox(width: Space.x4),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              OverflowName(
                                displayName(tab.label),
                                style: TextStyle(
                                  fontSize: 15,
                                  color: s.c.text,
                                  fontWeight: front
                                      ? FontWeight.w600
                                      : FontWeight.w400,
                                ),
                              ),
                              if (tab.location != tab.label)
                                OverflowName(
                                  displayName(tab.location),
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: s.c.textMuted,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          ExplorerChromeButton(
            icon: FluentIcons.dismiss_20_regular,
            tooltip: 'Close ${displayName(tab.label)}',
            width: 48,
            height: 48,
            muted: true,
            onPressed: onClose,
          ),
          const SizedBox(width: Space.x1),
        ],
      ),
    );
  }
}

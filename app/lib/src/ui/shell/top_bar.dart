import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/advanced_mode.dart';
import '../../state/app_info.dart';
import '../../state/build_flavor.dart';
import '../../state/mount_policy.dart';
import '../../state/pane_layout.dart';
import '../../state/serve_policy.dart';
import '../../state/shell_layout.dart';
import '../bandwidth_control.dart';
import '../commands/app_commands.dart';
import '../inspector_panel.dart';
import '../mount_panel.dart';
import '../serve_panel.dart';
import '../settings_screen.dart';
import '../shortcuts_dialog.dart';
import '../tasks_panel.dart';
import '../theme/tokens.dart';

/// The band across the top: sidebar toggle, name and version, then the
/// app-wide buttons.
class ShellTopBar extends ConsumerWidget {
  const ShellTopBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AircloneTheme.of(context);
    final chrome = AircloneTheme.chromeOf(context);
    // OS skins quiet the branding; skip the version watch entirely when compact.
    final version = chrome.compactBranding
        ? null
        : ref.watch(appVersionProvider).valueOrNull;
    final inspectorOpen = ref.watch(inspectorVisibleProvider);
    final singlePane = ref.watch(singlePaneProvider);
    final sidebarVisible = ref.watch(sidebarVisibleProvider);
    final jobsExpanded = ref.watch(jobsDockExpandedProvider);
    final advanced = ref.watch(advancedModeProvider);
    watchCommands(ref);
    final scope = CommandScope(context, ref);
    final consoleOpen = AppCommands.console.isOn!(scope);
    final noConsole = AppCommands.console.blocked(scope);
    return Container(
      height: 44,
      padding: const EdgeInsets.only(left: Space.x2, right: Space.x2),
      decoration: BoxDecoration(
        // Native file managers don't tint their toolbar as a raised band.
        color: chrome.compactBranding ? c.surface : c.surfaceRaised,
        border: Border(bottom: BorderSide(color: c.border)),
      ),
      child: Row(
        children: [
          IconButton(
            onPressed: () => ref.read(sidebarVisibleProvider.notifier).state =
                !sidebarVisible,
            icon: Icon(sidebarVisible ? Icons.menu_open : Icons.menu, size: 18),
            tooltip: sidebarVisible ? 'Hide sidebar' : 'Show sidebar',
            color: c.textMuted,
            visualDensity: VisualDensity.compact,
          ),
          const SizedBox(width: Space.x1),
          Expanded(
            child: chrome.compactBranding
                ? const SizedBox()
                : LayoutBuilder(
                    builder: (context, box) =>
                        _brand(context, c, version, box.maxWidth),
                  ),
          ),
          const BandwidthButton(),
          IconButton(
            onPressed: () =>
                ref.read(singlePaneProvider.notifier).state = !singlePane,
            icon: Icon(
              singlePane ? Icons.splitscreen_outlined : Icons.splitscreen,
              size: 18,
            ),
            tooltip: singlePane
                ? 'Dual-pane view (commander)'
                : 'Single-pane view',
            color: singlePane ? c.textMuted : c.primary,
          ),
          IconButton(
            onPressed: () => ref.read(inspectorVisibleProvider.notifier).state =
                !inspectorOpen,
            icon: const Icon(Icons.info_outline, size: 18),
            tooltip: inspectorOpen
                ? 'Hide details (Ctrl+I)'
                : 'Show details (Ctrl+I)',
            color: inspectorOpen ? c.primary : c.textMuted,
          ),
          if (AppCommands.console.applies(scope))
            MergeSemantics(
              child: Semantics(
                toggled: consoleOpen,
                child: IconButton(
                  onPressed: noConsole != null
                      ? null
                      : () => AppCommands.console.call(
                          CommandScope(context, ref),
                        ),
                  icon: const Icon(Icons.terminal, size: 18),
                  tooltip:
                      noConsole ??
                      [
                        'Console (Ctrl+J)',
                        ?AppCommands.console.detail!(scope),
                      ].join('\n'),
                  color: consoleOpen ? c.primary : c.textMuted,
                ),
              ),
            ),
          IconButton(
            onPressed: () => ref.read(jobsDockExpandedProvider.notifier).state =
                !jobsExpanded,
            icon: Icon(
              jobsExpanded ? Icons.expand_more : Icons.list_alt,
              size: 18,
            ),
            tooltip: jobsExpanded ? 'Hide transfers' : 'Show transfers',
            color: c.textMuted,
          ),
          if (advanced)
            IconButton(
              onPressed: () => showTasksDialog(context),
              icon: const Icon(Icons.checklist_rounded, size: 18),
              tooltip: 'Saved tasks',
              color: c.textMuted,
            ),
          // Serve/share — advanced-gated AND hidden when disabled by policy.
          if (advanced && ref.watch(serveEnabledProvider))
            IconButton(
              onPressed: () => showServeDialog(context),
              icon: const Icon(Icons.cast_connected, size: 18),
              tooltip: 'Serve / Share on LAN',
              color: c.textMuted,
            ),
          // Mount manager — advanced-gated AND hidden when disabled by policy,
          // except in a Flatpak, where it stays and explains why it cannot work
          // there and which package to use instead.
          if (advanced &&
              (ref.watch(mountEnabledProvider) || kRunningInFlatpak))
            IconButton(
              onPressed: () => ref.read(mountEnabledProvider)
                  ? showMountDialog(context)
                  : showMountUnavailableInFlatpakDialog(context),
              icon: const Icon(Icons.usb, size: 18),
              tooltip: 'Mount as a drive',
              color: c.textMuted,
            ),
          IconButton(
            onPressed: () => showShortcutsDialog(context),
            icon: const Icon(Icons.keyboard_outlined, size: 18),
            tooltip: 'Keyboard shortcuts (F1)',
            color: c.textMuted,
          ),
          IconButton(
            onPressed: () => showSettingsDialog(context),
            icon: const Icon(Icons.settings_outlined, size: 18),
            tooltip: 'Settings',
            color: c.textMuted,
          ),
        ],
      ),
    );
  }

  /// The app's name and version. In a narrow window they leave their room to the
  /// buttons, the version first.
  Widget _brand(
    BuildContext context,
    AircloneColors c,
    String? version,
    double room,
  ) {
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final named = room >= 30 + 80 * scale;
    return Row(
      children: [
        if (room >= 28)
          Icon(Icons.cloud_sync_outlined, size: 20, color: c.primary),
        if (named) ...[
          const SizedBox(width: Space.x2),
          Text(
            'Airclone',
            style: TextStyle(
              color: c.text,
              fontWeight: FontWeight.w600,
              fontSize: 15,
            ),
          ),
        ],
        if (named && room >= 40 + 150 * scale) ...[
          const SizedBox(width: Space.x2),
          Text(
            version != null ? 'v$version' : 'alpha',
            style: TextStyle(color: c.textFaint, fontSize: 11),
          ),
        ],
      ],
    );
  }
}

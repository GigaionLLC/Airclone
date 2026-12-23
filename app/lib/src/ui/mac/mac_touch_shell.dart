import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/android_native.dart';
import '../../state/browser_controller.dart';
import '../../state/host_platform.dart';
import '../../state/pane_layout.dart';
import '../../state/shell_layout.dart';
import '../commands/side_panes.dart';
import '../engine_gate.dart' show StorageAccessBanner;
import '../inspector_panel.dart';
import '../theme/motion.dart';
import 'mac_content.dart';
import 'mac_drawer.dart';
import 'mac_path_bar.dart';
import 'mac_region.dart';
import 'mac_shell.dart';
import 'mac_sidebar.dart';
import 'mac_status_bar.dart';
import 'mac_style.dart';
import 'mac_tabs.dart';
import 'mac_touch_toolbar.dart';

/// Tablets: the full window for fingers. Held on its side, a tablet has the side
/// bar beside the files, and upright over them.
class MacTouchShell extends ConsumerWidget {
  const MacTouchShell({super.key, required this.docks, required this.low});
  final bool docks;

  /// Too low for the two bars below the files.
  final bool low;

  /// What the side bar leaves for everything else.
  static const double _rest = 480;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = MacStyle.of(context);
    final window = MediaQuery.sizeOf(context).width;
    final path =
        ref.watch(singlePaneProvider) &&
        (!low && ref.watch(pathBarVisibleProvider) ||
            ref.watch(macPathEditingProvider) != null);
    final sidebar = docks && ref.watch(sidebarVisibleProvider);
    final home = ref.watch(
      paneProvider(
        ref.watch(activePaneProvider),
      ).select((p) => p.remote == null && !p.activeIsConsole),
    );
    final needsAccess =
        home &&
        HostPlatform.isAndroid &&
        ref.watch(allFilesAccessProvider).valueOrNull == false;
    return Material(
      color: s.content,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (sidebar) ...[
                MacRegion(child: MacSidebar(most: window - _rest)),
                VerticalDivider(width: 1, color: s.line),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    MacTouchToolbar(besidesSidebar: sidebar),
                    const MacTabs(),
                    if (needsAccess) const StorageAccessBanner(),
                    // Upright, what else is beside the files comes over them.
                    Expanded(
                      child: docks ? const MacMiddle() : const MacContent(),
                    ),
                    if (path) const MacRegion(child: MacPathBar()),
                    if (!low && ref.watch(statusBarVisibleProvider))
                      const MacStatusBar(),
                  ],
                ),
              ),
            ],
          ),
          if (!docks) ...[const MacDrawer(), const _Details()],
        ],
      ),
    );
  }
}

/// The details over the files, from the other side than the side bar.
class _Details extends ConsumerWidget {
  const _Details();

  static const double _width = 340;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final open = ref.watch(
      sidePanesProvider.select((p) => p.open == SidePane.details),
    );
    if (!open) return const SizedBox.shrink();
    final s = MacStyle.of(context);
    final way = Directionality.of(context) == TextDirection.rtl ? -1.0 : 1.0;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: motionDuration(context, MacStyle.slide),
      curve: Curves.easeOutCubic,
      builder: (context, shown, pane) => Stack(
        fit: StackFit.expand,
        children: [
          Semantics(
            button: true,
            label: 'Close the details',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: ref.read(sidePanesProvider.notifier).close,
              child: ColoredBox(
                color: Colors.black.withValues(alpha: .25 * shown),
              ),
            ),
          ),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: Transform.translate(
              offset: Offset(way * _width * (1 - shown), 0),
              child: pane,
            ),
          ),
        ],
      ),
      child: SizedBox(
        width: _width,
        child: Material(
          color: s.sidebar,
          elevation: 12,
          child: const MacRegion(child: InspectorPanel()),
        ),
      ),
    );
  }
}

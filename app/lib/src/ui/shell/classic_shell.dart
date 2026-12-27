import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../../state/engine_controller.dart';
import '../../state/host_platform.dart';
import '../../state/pane_layout.dart';
import '../../state/shell_layout.dart';
import '../../state/transfers_list.dart';
import '../browser_pane.dart';
import '../theme/tokens.dart';
import 'sidebar.dart';
import 'sidebar_resize_handle.dart';
import 'status_bar.dart';
import 'top_bar.dart';
import 'work_area.dart';

/// The Airclone layout on a desktop-sized window: top bar · [ locations sidebar |
/// explorer | inspector ] · jobs dock · status bar. The explorer is single-pane
/// by default with a dual-pane toggle.
class ClassicShell extends ConsumerWidget {
  const ClassicShell({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Its list of transfers is the dock.
    ref.listen(transfersListProvider, (_, shown) {
      if (!shown.isOpen) return;
      ref.read(jobsDockExpandedProvider.notifier).state = true;
      ref.read(transfersListProvider.notifier).close();
    });
    return const Column(
      children: [
        ShellTopBar(),
        Expanded(child: SidebarAndWorkArea()),
        ShellStatusBar(),
      ],
    );
  }
}

/// The sidebar + work area. For the OS skins in single-pane mode the active
/// pane's toolbar is hoisted to a full-width band across the very top (the way
/// Explorer/Finder do it), so the sidebar starts *below* the toolbar instead of
/// running the entire left edge. Airclone keeps the toolbar beside the sidebar.
class SidebarAndWorkArea extends ConsumerStatefulWidget {
  const SidebarAndWorkArea({super.key});

  @override
  ConsumerState<SidebarAndWorkArea> createState() => _SidebarAndWorkAreaState();
}

class _SidebarAndWorkAreaState extends ConsumerState<SidebarAndWorkArea> {
  /// A split takes the hoisted toolbar away, and the files stay as they are.
  final _area = GlobalKey(debugLabel: 'work area');

  @override
  Widget build(BuildContext context) {
    final chrome = AircloneTheme.chromeOf(context);
    final singlePane = ref.watch(singlePaneProvider);
    final showToolbar =
        !HostPlatform.isWeb ||
        ref.watch(engineControllerProvider).phase == EnginePhase.ready;
    final hoist = chrome.toolbarAboveSidebar && singlePane && showToolbar;

    final body = Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (ref.watch(sidebarVisibleProvider)) ...[
          SizedBox(
            width: ref.watch(sidebarWidthProvider),
            child: const ShellSidebar(),
          ),
          const SidebarResizeHandle(),
        ],
        Expanded(
          child: WorkArea(key: _area, hoistToolbar: hoist),
        ),
      ],
    );

    if (!hoist) return body;
    // Hoisted: toolbar across the top, then [sidebar | content] below it.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PaneToolbar(index: ref.watch(activePaneProvider)),
        Expanded(child: body),
      ],
    );
  }
}

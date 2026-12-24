import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/app_layout.dart';
import '../../state/browser_controller.dart';
import '../../state/engine_controller.dart';
import '../../state/pane_layout.dart';
import '../../state/shell_layout.dart';
import '../console_pane.dart';
import '../engine_gate.dart';
import '../layouts/layout_session.dart';
import '../pane_split.dart';
import '../with_console.dart';
import '../shell/with_jobs_dock.dart';
import 'mac_compact_browse.dart';
import 'mac_file_area.dart';
import 'mac_path_bar.dart';
import 'mac_region.dart';
import 'mac_start_page.dart';
import 'mac_style.dart';

/// The files, in one or two panes, with the transfers under them while those are
/// open, and until the engine runs what it is waiting for.
class MacContent extends ConsumerWidget {
  const MacContent({super.key, this.only});

  /// The one side there is room for, without the transfers. Null is the whole.
  final int? only;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final engine = ref.watch(engineControllerProvider);
    if (engine.phase != EnginePhase.ready) return EngineGate(engine: engine);
    // What is open belongs to the layout before this one until then.
    if (!ref.watch(layoutSessionProvider(AppLayout.mac))) {
      return const SizedBox.expand();
    }
    if (only case final pane?) return _Pane(pane: pane);
    return WithJobsDock(
      onClose: () => ref.read(jobsDockExpandedProvider.notifier).state = false,
      child: ref.watch(singlePaneProvider)
          ? const _Pane(pane: 0)
          : const PaneSplit(
              axis: Axis.horizontal,
              first: _Pane(pane: 0),
              second: _Pane(pane: 1),
            ),
    );
  }
}

/// One side of the window: the start page, a folder or a console.
class _Pane extends ConsumerWidget {
  const _Pane({required this.pane});
  final int pane;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (home, console) = ref.watch(
      paneProvider(pane).select(
        (st) => (
          st.remote == null,
          st.activeIsConsole ? st.tabs[st.activeTab].consoleId : null,
        ),
      ),
    );
    // Commands act on the active pane, so it is always the one that was pressed
    // or has the keyboard.
    void activate() {
      final active = ref.read(activePaneProvider.notifier);
      if (active.state != pane) active.state = pane;
    }

    final scope = MacScope.of(context);
    void entered(bool has) => has ? activate() : null;
    final path =
        !scope.compact &&
        !ref.watch(singlePaneProvider) &&
        (ref.watch(pathBarVisibleProvider) ||
            ref.watch(macPathEditingProvider) == pane);
    return MacScope(
      windowActive: scope.windowActive,
      listActive: ref.watch(activePaneProvider) == pane,
      input: scope.input,
      compact: scope.compact,
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) => activate(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: WithConsole(
                pane: pane,
                files: MacRegion(
                  onFocusChange: entered,
                  child: console != null
                      ? ConsolePane(key: ValueKey(console), consoleId: console)
                      : home
                      ? scope.compact
                            ? MacCompactBrowse(pane: pane)
                            : MacStartPage(pane: pane)
                      : MacFileArea(pane: pane),
                ),
              ),
            ),
            if (path)
              MacRegion(
                onFocusChange: entered,
                child: MacPathBar(pane: pane),
              ),
          ],
        ),
      ),
    );
  }
}

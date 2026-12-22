import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../../state/engine_controller.dart';
import '../../state/pane_layout.dart';
import '../browser_pane.dart';
import '../engine_gate.dart';
import '../inspector_panel.dart';
import '../pane_split.dart';
import '../theme/tokens.dart';
import 'with_jobs_dock.dart';

/// The panes with the details panel beside them and the transfers dock below, or
/// the engine gate until the engine runs.
class WorkArea extends ConsumerWidget {
  const WorkArea({super.key, this.hoistToolbar = false});

  /// When true the active pane omits its own toolbar — [SidebarAndWorkArea] has
  /// hoisted it to a full-width band above the sidebar.
  final bool hoistToolbar;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AircloneTheme.of(context);
    final engine = ref.watch(engineControllerProvider);
    if (engine.phase != EnginePhase.ready) {
      return EngineGate(engine: engine);
    }
    final inspectorOpen = ref.watch(inspectorVisibleProvider);
    final singlePane = ref.watch(singlePaneProvider);
    final active = ref.watch(activePaneProvider);
    final panes = Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (singlePane)
          Expanded(
            child: BrowserPane(index: active, showToolbar: !hoistToolbar),
          )
        else
          // Resizable dual-pane: a draggable divider (persisted split
          // ratio, clamped so neither pane collapses) replaces the old
          // fixed 50/50. Desktop is always side-by-side.
          const Expanded(
            child: PaneSplit(
              axis: Axis.horizontal,
              first: BrowserPane(index: 0),
              second: BrowserPane(index: 1),
            ),
          ),
        if (inspectorOpen) ...[
          VerticalDivider(width: 1, color: c.border),
          const SizedBox(width: 300, child: InspectorPanel()),
        ],
      ],
    );
    return WithJobsDock(child: panes);
  }
}

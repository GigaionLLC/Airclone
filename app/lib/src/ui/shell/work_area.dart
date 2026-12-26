import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/engine_controller.dart';
import '../../state/host_platform.dart';
import '../browser_pane.dart';
import '../engine_gate.dart';
import '../inspector_panel.dart';
import '../theme/tokens.dart';
import 'pane_sides.dart';
import 'with_jobs_dock.dart';
import '../startup_content_trace.dart';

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
    if (HostPlatform.isWeb && engine.phase != EnginePhase.ready) {
      return EngineGate(engine: engine);
    }
    traceStartupContent(ref);
    final inspectorOpen = ref.watch(inspectorVisibleProvider);
    final panes = Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: PaneSides(
            side: (index) =>
                BrowserPane(index: index, showToolbar: !hoistToolbar),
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

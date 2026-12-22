import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../../state/engine_controller.dart';
import '../../state/pane_layout.dart';
import '../../state/shell_layout.dart';
import '../browser_pane.dart';
import '../engine_gate.dart';
import '../inspector_panel.dart';
import '../jobs_dock.dart';
import '../pane_split.dart';
import '../theme/tokens.dart';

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
    if (!ref.watch(jobsDockExpandedProvider)) return panes;
    // The dock is user-resizable (drag its top edge): a long transfer list or
    // the Recent-activity history is unreadable in a fixed 240px strip. The
    // height is persisted, and re-clamped against the live work-area height so
    // a dock sized on a big monitor can't swallow a smaller window.
    return LayoutBuilder(
      builder: (context, cons) {
        final height = clampJobsDockHeight(
          ref.watch(jobsDockHeightProvider),
          cons.maxHeight,
        );
        // The tallest the shell will allow right now. Double-tapping the handle
        // (and the dock's own chevron) toggles between this and the default —
        // dragging works, but a divider is easy to miss, and a transfer list
        // that needs to be twice as tall is exactly when nobody wants to hunt
        // for one.
        final tallest = clampJobsDockHeight(double.infinity, cons.maxHeight);
        void toggleTall() => ref
            .read(jobsDockHeightProvider.notifier)
            .set(height >= tallest - 0.5 ? kDefaultJobsDockHeight : tallest);
        return Column(
          children: [
            Expanded(child: panes),
            ResizeHandle(
              axis: Axis.vertical,
              tooltip: 'Drag to resize · double-click to expand',
              onDoubleTap: toggleTall,
              // Dragging UP (negative dy) makes the dock taller.
              onDelta: (dy) => ref
                  .read(jobsDockHeightProvider.notifier)
                  .set(clampJobsDockHeight(height - dy, cons.maxHeight)),
            ),
            SizedBox(
              height: height,
              child: JobsDock(
                atMaxHeight: height >= tallest - 0.5,
                onToggleHeight: toggleTall,
              ),
            ),
          ],
        );
      },
    );
  }
}

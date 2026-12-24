import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../../state/pane_layout.dart';
import '../../state/shell_layout.dart';
import '../commands/side_panes.dart';
import '../jobs_dock.dart';
import '../layout_kit/sides.dart' show KitSidesFold;
import '../layout_kit/sides_fit.dart' show SidesFit;
import '../pane_split.dart';
import '../theme/tokens.dart';

/// [child] with the transfers dock below it while that is open.
class WithJobsDock extends ConsumerWidget {
  const WithJobsDock({super.key, required this.child, this.onClose});
  final Widget child;

  /// For a layout without the status bar, which has the switch for the dock in
  /// Airclone Style.
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final open = ref.watch(jobsDockExpandedProvider);
    // A console below the files comes first: the dock is open by default, and in
    // a low window it would leave no room for either. One on a side that is not
    // shown now needs none.
    final both =
        !ref.watch(singlePaneProvider) &&
        ref.watch(sidePanesProvider.select((p) => p.sides)) !=
            SidesFit.oneAtATime;
    final active = ref.watch(activePaneProvider);
    final console = [
      for (final pane in const [0, 1])
        if (both || pane == active)
          ref.watch(paneProvider(pane).select((s) => s.consolePanel != null)),
    ].contains(true);
    final keep = console
        ? leastPaneWithConsole(MediaQuery.textScalerOf(context).scale(1))
        : 0.0;
    // The dock is user-resizable (drag its top edge): a long transfer list or
    // the Recent-activity history is unreadable in a fixed 240px strip. The
    // height is persisted, and re-clamped against the live work-area height so
    // a dock sized on a big monitor can't swallow a smaller window.
    return LayoutBuilder(
      builder: (context, cons) {
        double fit(double height) =>
            clampJobsDockHeight(height, cons.maxHeight, keep: keep);
        final height = fit(ref.watch(jobsDockHeightProvider));
        final folded = height < kMinJobsDockHeight;
        // The tallest the shell will allow right now. Double-tapping the handle
        // (and the dock's own chevron) toggles between this and the default —
        // dragging works, but a divider is easy to miss, and a transfer list
        // that needs to be twice as tall is exactly when nobody wants to hunt
        // for one.
        final tallest = fit(double.infinity);
        void toggleTall() => ref
            .read(jobsDockHeightProvider.notifier)
            .set(height >= tallest - 0.5 ? kDefaultJobsDockHeight : tallest);
        return Column(
          children: [
            // The same widget with the dock and without it.
            Expanded(
              child: KitSidesFold(height: cons.maxHeight, child: child),
            ),
            if (open) ...[
              if (folded)
                Divider(height: 1, color: AircloneTheme.of(context).border)
              else
                ResizeHandle(
                  axis: Axis.vertical,
                  tooltip: 'Drag to resize · double-click to expand',
                  onDoubleTap: toggleTall,
                  // Dragging UP (negative dy) makes the dock taller.
                  onDelta: (dy) => ref
                      .read(jobsDockHeightProvider.notifier)
                      .set(fit(height - dy)),
                ),
              SizedBox(
                height: height,
                child: JobsDock(
                  atMaxHeight: height >= tallest - 0.5,
                  onToggleHeight: folded ? null : toggleTall,
                  onClose: onClose,
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

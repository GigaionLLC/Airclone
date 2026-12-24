import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/pane_layout.dart';
import '../../state/shell_layout.dart';
import '../jobs_dock.dart';
import '../layout_kit/sides.dart' show KitSidesFold;
import '../pane_split.dart';

/// [child] with the transfers dock below it while that is open.
class WithJobsDock extends ConsumerWidget {
  const WithJobsDock({super.key, required this.child, this.onClose});
  final Widget child;

  /// Puts a close button on the dock, for a layout whose own button for it is
  /// not always in sight.
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final open = ref.watch(jobsDockExpandedProvider);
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
            // The same widget with the dock and without it.
            Expanded(
              child: KitSidesFold(height: cons.maxHeight, child: child),
            ),
            if (open) ...[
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

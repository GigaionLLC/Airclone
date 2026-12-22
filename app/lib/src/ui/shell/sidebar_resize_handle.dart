import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/shell_layout.dart';
import '../theme/tokens.dart';

/// A thin draggable divider that resizes the sidebar (with a resize cursor).
class SidebarResizeHandle extends ConsumerWidget {
  const SidebarResizeHandle({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AircloneTheme.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.resizeLeftRight,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragUpdate: (d) {
          final next = (ref.read(sidebarWidthProvider) + d.delta.dx).clamp(
            170.0,
            460.0,
          );
          ref.read(sidebarWidthProvider.notifier).state = next;
        },
        child: SizedBox(
          width: 6,
          child: Center(child: Container(width: 1, color: c.border)),
        ),
      ),
    );
  }
}

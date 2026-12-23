import 'package:flutter/widgets.dart';

import 'theme/motion.dart';

/// Scroll [controller]'s list just far enough to show row [index] of a list
/// whose rows are all [rowHeight] tall. Does nothing when the row is already
/// fully on screen, so a jump between visible rows never moves the list.
/// [context] tells whether the device asks for reduced motion.
void revealRow(
  BuildContext context,
  ScrollController controller, {
  required int index,
  required double rowHeight,
}) {
  if (index < 0 || !controller.hasClients) return;
  final pos = controller.position;
  final top = index * rowHeight;
  final bottom = top + rowHeight;
  final double target;
  if (top < pos.pixels) {
    target = top;
  } else if (bottom > pos.pixels + pos.viewportDimension) {
    target = bottom - pos.viewportDimension;
  } else {
    // On screen now, but an earlier jump may still be carrying it away.
    if (pos.isScrollingNotifier.value) controller.jumpTo(pos.pixels);
    return;
  }
  controller.glideTo(
    context,
    target.clamp(pos.minScrollExtent, pos.maxScrollExtent),
    duration: const Duration(milliseconds: 150),
    curve: Curves.easeOut,
  );
}

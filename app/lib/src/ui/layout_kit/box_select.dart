/// Drawing a box around items to select them. Which items that are comes from
/// `KitItemLayout.inside`, and what it makes of the selection from
/// `EntrySelection.box`.
library;

import 'dart:async';

import 'package:flutter/widgets.dart';

/// The box from [start], in scrolled coordinates, to [pointer] in the view of
/// size [area], which is scrolled by [scrolled]. It stays inside the view;
/// [KitEdgeScroll] makes it longer.
Rect selectionBox(Offset start, Offset pointer, Size area, Offset scrolled) =>
    Rect.fromPoints(
      start,
      Offset(
            pointer.dx.clamp(0, area.width),
            pointer.dy.clamp(0, area.height),
          ) +
          scrolled,
    );

/// Scrolls a view by itself while a drag or a selection box is near its edge.
class KitEdgeScroll {
  KitEdgeScroll(this._scrollBy);
  final void Function(Offset by) _scrollBy;

  Timer? _timer;
  Offset _speed = Offset.zero;

  /// The pointer is [at] in a view of size [area].
  void at(Offset at, Size area) {
    double speed(double at, double size) => at < 24
        ? (at < 0 ? -28 : -14)
        : at > size - 24
        ? (at > size ? 28 : 14)
        : 0;
    _speed = Offset(speed(at.dx, area.width), speed(at.dy, area.height));
    if (_speed == Offset.zero) return stop();
    _timer ??= Timer.periodic(
      const Duration(milliseconds: 30),
      (_) => _scrollBy(_speed),
    );
  }

  /// Also when the view goes away.
  void stop() {
    _timer?.cancel();
    _timer = null;
  }
}

/// How the box is drawn.
class KitSelectionBox extends StatelessWidget {
  const KitSelectionBox({
    super.key,
    required this.color,
    this.fill = .18,
    this.radius = 0,
  });
  final Color color;

  /// How much of [color] is inside it.
  final double fill;
  final double radius;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: color.withValues(alpha: fill),
        border: Border.all(color: color),
        borderRadius: BorderRadius.circular(radius),
      ),
    ),
  );
}

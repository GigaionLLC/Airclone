import 'package:flutter/material.dart';

import '../layout_kit/item_layout.dart';
import 'mac_style.dart';

/// Rows from edge to edge, 20 high for a mouse, on stripes that go on below the
/// last one. For the list and for the search results.
class MacListView extends StatelessWidget {
  const MacListView({
    super.key,
    required this.layout,
    required this.scroll,
    required this.count,
    required this.rowAt,
  });

  final KitItemLayout layout;
  final ScrollController scroll;
  final int count;
  final Widget Function(BuildContext context, int index) rowAt;

  static KitItemLayout layoutOf(BuildContext context, double width) =>
      KitItemLayout.rows(
        width,
        MacStyle.of(context).size.listRow,
        inset: const Offset(0, MacSizes.listHeaderGap),
      );

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _Stripes(
      scroll: scroll,
      row: layout.stride,
      color: MacStyle.of(context).stripe,
    ),
    child: ListView.builder(
      controller: scroll,
      // Blank space at the end, for a click on "nothing".
      padding: EdgeInsets.only(top: layout.lead, bottom: layout.stride * 2),
      itemExtent: layout.stride,
      itemCount: count,
      itemBuilder: rowAt,
    ),
  );
}

class _Stripes extends CustomPainter {
  _Stripes({required this.scroll, required this.row, required this.color})
    : super(repaint: scroll);
  final ScrollController scroll;
  final double row;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    // While one list takes over from another, both are attached.
    final at = scroll.positions.isEmpty ? 0.0 : scroll.positions.last.pixels;
    final paint = Paint()..color = color;
    canvas.clipRect(Offset.zero & size);
    final first = ((at - MacSizes.listHeaderGap) / row).floor();
    for (var i = first < 0 ? 0 : first; ; i++) {
      final top = MacSizes.listHeaderGap + i * row - at;
      if (top >= size.height) return;
      if (i.isEven) continue;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(
            MacSizes.listInset,
            top,
            size.width - MacSizes.listInset,
            top + row,
          ),
          const Radius.circular(MacSizes.listRadius),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_Stripes old) =>
      old.scroll != scroll || old.row != row || old.color != color;
}

import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

/// The icon of Airclone itself, drawn: sharp at every size, and the same on a
/// light and a dark ground. The shapes are those of `docs/brand`.
class AircloneIcon extends StatelessWidget {
  const AircloneIcon({super.key, required this.size});
  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: const _AircloneIconPainter(),
  );
}

class _AircloneIconPainter extends CustomPainter {
  const _AircloneIconPainter();

  /// The side of the drawing that the numbers below are for.
  static const double _side = 1024;
  static const double _bar = 64;

  /// Left, right and top of each bar of the cloud, and of the two behind it.
  static const _cloud = [
    (393.0, 632.0, 268.0),
    (301.0, 724.0, 354.0),
    (215.0, 812.0, 440.0),
    (227.0, 800.0, 526.0),
    (349.0, 676.0, 612.0),
  ];
  static const _behind = [(149.0, 256.0, 354.0), (75.0, 182.0, 526.0)];

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..scale(size.width / _side, size.height / _side)
      ..drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(0, 0, _side, _side),
          const Radius.circular(200),
        ),
        Paint()
          ..shader = ui.Gradient.linear(
            Offset.zero,
            const Offset(.6 * _side, _side),
            const [Color(0xFF2A95EA), Color(0xFF0D459F)],
          ),
      );
    void bars(List<(double, double, double)> all, Color color) {
      final paint = Paint()..color = color;
      for (final (left, right, top) in all) {
        canvas.drawRRect(
          RRect.fromLTRBR(
            left,
            top,
            right,
            top + _bar,
            const Radius.circular(_bar / 2),
          ),
          paint,
        );
      }
    }

    bars(_behind, const Color(0xBFFFFFFF));
    bars(_cloud, const Color(0xFFFFFFFF));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_AircloneIconPainter old) => false;
}

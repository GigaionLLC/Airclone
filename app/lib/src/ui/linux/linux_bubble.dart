/// A bubble with an arrow that points at what it is about: rename, the running
/// jobs.
library;

import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../layout_kit/back.dart';
import '../theme/motion.dart';
import 'linux_style.dart';

/// Opens a bubble at [anchor], a place on the screen: below it, or above where
/// there is more room. [builder] gets a function that closes it with an answer.
/// Completes with null when it was closed by Escape, by the system's Back or by a
/// press beside it, which does nothing else.
///
/// The keyboard goes into it, and back to where it was afterwards. What it points
/// at can move: [follow] then has its place, and null while that is not known.
Future<T?> showLinuxBubble<T>(
  BuildContext context, {
  required Rect anchor,
  required double width,
  ValueListenable<Rect?>? follow,
  required Widget Function(BuildContext context, ValueChanged<T?> close)
  builder,
  String? label,
}) async {
  final overlay = Overlay.of(context, rootOverlay: true);
  final box = overlay.context.findRenderObject()! as RenderBox;
  final themes = InheritedTheme.capture(from: context, to: overlay.context);
  final look = LinuxScope.read(context);
  final before = FocusManager.instance.primaryFocus;
  final done = Completer<T?>();
  late final OverlayEntry entry;
  void close([T? answer]) {
    if (!done.isCompleted) done.complete(answer);
  }

  void leave() => close();
  entry = OverlayEntry(
    builder: (_) => themes.wrap(
      LinuxScope(
        windowActive: look.windowActive,
        input: look.input,
        child: ValueListenableBuilder(
          valueListenable: follow ?? const AlwaysStoppedAnimation<Rect?>(null),
          builder: (_, now, child) {
            final at = now ?? anchor;
            return _BubbleHost(
              anchor: box.globalToLocal(at.topLeft) & at.size,
              width: width,
              label: label,
              close: leave,
              child: child!,
            );
          },
          child: Builder(builder: (context) => builder(context, close)),
        ),
      ),
    ),
  );
  overlay.insert(entry);
  KitFloats.instance.add(leave);
  final answer = await done.future;
  KitFloats.instance.remove(leave);
  entry.remove();
  entry.dispose();
  if (before?.context?.mounted ?? false) before!.requestFocus();
  return answer;
}

class _BubbleHost extends StatelessWidget {
  const _BubbleHost({
    required this.anchor,
    required this.width,
    required this.label,
    required this.close,
    required this.child,
  });

  final Rect anchor;
  final double width;
  final String? label;
  final VoidCallback close;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      const edge = 8.0;
      final keys = MediaQuery.viewInsetsOf(context).bottom;
      final bars = MediaQuery.viewPaddingOf(context);
      final bottom = box.maxHeight - max(keys, bars.bottom) - edge;
      final top = bars.top + edge;
      final wide = min(width, box.maxWidth - 2 * edge);
      const arrow = LinuxSizes.floatGap;
      final below = bottom - anchor.bottom - arrow;
      final above = anchor.top - top - arrow;
      final up = below < 220 && above > below;
      final left = (anchor.center.dx - wide / 2)
          .clamp(edge, max(edge, box.maxWidth - edge - wide))
          .toDouble();
      return FocusScope(
        autofocus: true,
        onKeyEvent: (_, e) {
          // It is outside of the shell, so no key gets to the files.
          if (e.logicalKey != LogicalKeyboardKey.escape) {
            return KeyEventResult.ignored;
          }
          if (e is KeyDownEvent) close();
          return KeyEventResult.handled;
        },
        child: Stack(
          children: [
            Positioned.fill(
              child: Semantics(
                label: 'Close',
                button: true,
                onTap: close,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: close,
                  onSecondaryTap: close,
                ),
              ),
            ),
            Positioned(
              left: left,
              width: wide,
              top: up ? null : max(top, anchor.bottom),
              bottom: up ? box.maxHeight - max(top, anchor.top) : null,
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: motionDuration(context, LinuxStyle.fade),
                builder: (_, v, child) => Opacity(opacity: v, child: child),
                child: Semantics(
                  scopesRoute: true,
                  namesRoute: label != null,
                  label: label,
                  explicitChildNodes: true,
                  child: LinuxBubble(
                    arrowAt: anchor.center.dx - left,
                    up: up,
                    most: max(80, up ? above : below),
                    child: child,
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// The bubble itself. Its arrow is [LinuxSizes.floatGap] high and stands
/// [arrowAt] from its left edge, at the top, or at the bottom of one that opens
/// [up].
class LinuxBubble extends StatelessWidget {
  const LinuxBubble({
    super.key,
    required this.arrowAt,
    this.up = false,
    this.most = double.infinity,
    required this.child,
  });

  final double arrowAt;
  final bool up;

  /// How high it can be; more than that scrolls.
  final double most;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final s = LinuxStyle.of(context);
    const arrow = LinuxSizes.floatGap;
    return CustomPaint(
      painter: _BubblePainter(
        color: s.color.menu,
        line: s.lines ? s.color.text : s.color.menuLine,
        shadow: s.shadow,
        arrowAt: arrowAt,
        up: up,
      ),
      child: Padding(
        padding: EdgeInsets.only(top: up ? 0 : arrow, bottom: up ? arrow : 0),
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: most),
          child: Material(
            type: MaterialType.transparency,
            textStyle: DefaultTextStyle.of(context).style.merge(s.body),
            child: SingleChildScrollView(primary: false, child: child),
          ),
        ),
      ),
    );
  }
}

class _BubblePainter extends CustomPainter {
  const _BubblePainter({
    required this.color,
    required this.line,
    required this.shadow,
    required this.arrowAt,
    required this.up,
  });

  final Color color;
  final Color line;
  final List<BoxShadow> shadow;
  final double arrowAt;
  final bool up;

  @override
  void paint(Canvas canvas, Size size) {
    const high = LinuxSizes.floatGap;
    const radius = LinuxSizes.dialogRadius;
    final body = Rect.fromLTRB(
      0,
      up ? 0 : high,
      size.width,
      size.height - (up ? high : 0),
    );
    final at = arrowAt
        .clamp(radius + high, max(radius + high, size.width - radius - high))
        .toDouble();
    final base = up ? body.bottom : body.top;
    final tip = up ? size.height - 1 : 1.0;
    final arrow = Path()
      ..moveTo(at - high, base)
      ..lineTo(at, tip)
      ..lineTo(at + high, base)
      ..close();
    final shape = Path.combine(
      PathOperation.union,
      Path()..addRRect(
        RRect.fromRectAndRadius(body, const Radius.circular(radius)),
      ),
      arrow,
    );
    for (final s in shadow) {
      canvas.drawPath(shape.shift(s.offset), s.toPaint());
    }
    canvas
      ..drawPath(shape, Paint()..color = color)
      ..drawPath(
        shape,
        Paint()
          ..color = line
          ..style = PaintingStyle.stroke,
      );
  }

  @override
  bool shouldRepaint(_BubblePainter old) =>
      old.color != color ||
      old.line != line ||
      old.arrowAt != arrowAt ||
      old.up != up;
}

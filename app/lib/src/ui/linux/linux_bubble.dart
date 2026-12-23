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
import 'linux_menu.dart' show linuxMenuIsOpen;
import 'linux_sheets.dart';
import 'linux_style.dart';

/// Opens a bubble at [anchor], a place on the screen: below it, or above where
/// there is more room; [beside] it, towards the end of the line, if it fits.
/// [builder] gets a function that closes it with an answer. Completes with
/// null when it was closed by Escape, by the system's Back or by a press beside
/// it, which does nothing else.
///
/// On a phone it is a sheet at the bottom instead.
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
  bool beside = false,
}) async {
  if (LinuxScope.read(context).sheets) {
    return showLinuxSheet<T>(
      context,
      label: label ?? '',
      builder: (context) => Material(
        type: MaterialType.transparency,
        textStyle: DefaultTextStyle.of(
          context,
        ).style.merge(LinuxStyle.of(context).body),
        child: SingleChildScrollView(
          primary: false,
          child: builder(context, (answer) => closeLinuxSheet(context, answer)),
        ),
      ),
    );
  }
  final overlay = Overlay.of(context, rootOverlay: true);
  final box = overlay.context.findRenderObject()! as RenderBox;
  final themes = InheritedTheme.capture(from: context, to: overlay.context);
  final look = LinuxScope.read(context);
  final before = FocusManager.instance.primaryFocus;
  final done = Completer<T?>();
  final focus = FocusScopeNode(debugLabel: 'bubble');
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
              beside: beside,
              focus: focus,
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
  // Also when nothing in it asks for the keyboard: Delete must not reach the
  // files behind it.
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!done.isCompleted && !focus.hasFocus) focus.requestFocus();
  });
  final answer = await done.future;
  KitFloats.instance.remove(leave);
  entry.remove();
  entry.dispose();
  WidgetsBinding.instance.addPostFrameCallback((_) => focus.dispose());
  if (before?.context?.mounted ?? false) before!.requestFocus();
  return answer;
}

/// A bubble that belongs to a button and stays while the rest of the window is
/// used: for the overlay of an `OverlayPortal`. A press beside it closes it and
/// is still a press on what is there. It has the keyboard only when it
/// [takesKeyboard], and gives it back.
class LinuxHungBubble extends StatefulWidget {
  const LinuxHungBubble({
    super.key,
    required this.anchor,
    required this.width,
    required this.group,
    this.label,
    this.beside = false,
    required this.takesKeyboard,
    required this.onClose,
    required this.child,
  });

  /// In the overlay.
  final Rect anchor;
  final double width;

  /// Of the `TapRegion` that the button is in too.
  final Object group;
  final String? label;
  final bool beside;
  final bool takesKeyboard;
  final VoidCallback onClose;
  final Widget child;

  @override
  State<LinuxHungBubble> createState() => _LinuxHungBubbleState();
}

class _LinuxHungBubbleState extends State<LinuxHungBubble> {
  final _focus = FocusScopeNode(debugLabel: 'hung bubble');
  FocusNode? _before;

  @override
  void initState() {
    super.initState();
    if (widget.takesKeyboard) _take();
  }

  @override
  void didUpdateWidget(LinuxHungBubble old) {
    super.didUpdateWidget(old);
    if (widget.takesKeyboard && !old.takesKeyboard) _take();
  }

  void _take() {
    _before = FocusManager.instance.primaryFocus;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    if (_focus.hasFocus && (_before?.context?.mounted ?? false)) {
      _before!.requestFocus();
    }
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    // It is inside of the shell: Delete in here must not reach the files.
    onKeyEvent: (_, _) => KeyEventResult.skipRemainingHandlers,
    child: Shortcuts(
      shortcuts: WidgetsApp.defaultShortcuts,
      child: _BubbleHost(
        anchor: widget.anchor,
        width: widget.width,
        label: widget.label,
        beside: widget.beside,
        focus: _focus,
        close: widget.onClose,
        group: widget.group,
        child: widget.child,
      ),
    ),
  );
}

class _BubbleHost extends StatelessWidget {
  const _BubbleHost({
    this.group,
    required this.anchor,
    required this.width,
    required this.label,
    required this.beside,
    required this.focus,
    required this.close,
    required this.child,
  });

  /// Null for one that keeps the rest of the window from being used.
  final Object? group;
  final Rect anchor;
  final double width;
  final String? label;
  final bool beside;
  final FocusScopeNode focus;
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
      final rtl = Directionality.of(context) == TextDirection.rtl;
      final side =
          beside &&
          (rtl ? anchor.left : box.maxWidth - anchor.right) >=
              wide + arrow + edge;
      final low = side && anchor.center.dy > box.maxHeight / 2;
      final left = (anchor.center.dx - wide / 2)
          .clamp(edge, max(edge, box.maxWidth - edge - wide))
          .toDouble();
      Widget region(Widget child) => group == null
          ? child
          : TapRegion(
              groupId: group,
              onTapOutside: (_) {
                // A menu that was opened from it stands beside it.
                if (!linuxMenuIsOpen) close();
              },
              child: child,
            );
      return FocusScope(
        node: focus,
        autofocus: group == null,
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
            if (group == null)
              Positioned.fill(
                child: Semantics(
                  label: 'Close',
                  button: true,
                  onTap: close,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    // Or there are two of them, one without a name.
                    excludeFromSemantics: true,
                    onTap: close,
                    onSecondaryTap: close,
                  ),
                ),
              ),
            Positioned(
              left: !side
                  ? left
                  : rtl
                  ? anchor.left - wide - arrow
                  : anchor.right,
              width: side ? wide + arrow : wide,
              top: side
                  ? (low ? null : max(top, anchor.top))
                  : up
                  ? null
                  : max(top, anchor.bottom),
              bottom: side
                  ? (low ? box.maxHeight - bottom : null)
                  : up
                  ? box.maxHeight - max(top, anchor.top)
                  : null,
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: motionDuration(context, LinuxStyle.fade),
                builder: (_, v, child) => Opacity(opacity: v, child: child),
                child: region(
                  Semantics(
                    scopesRoute: true,
                    namesRoute: label != null,
                    label: label,
                    explicitChildNodes: true,
                    child: LinuxBubble(
                      arrowAt: !side
                          ? anchor.center.dx - left
                          : low
                          ? bottom - anchor.center.dy
                          : anchor.center.dy - max(top, anchor.top),
                      up: side ? low : up,
                      side: !side
                          ? null
                          : rtl
                          ? AxisDirection.right
                          : AxisDirection.left,
                      most: side
                          ? max(80, bottom - (low ? top : max(top, anchor.top)))
                          : max(80, up ? above : below),
                      child: child,
                    ),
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
/// [up]. With a [side] it is there instead, [arrowAt] from the top, or from the
/// bottom of one that opens [up].
class LinuxBubble extends StatelessWidget {
  const LinuxBubble({
    super.key,
    required this.arrowAt,
    this.up = false,
    this.side,
    this.most = double.infinity,
    required this.child,
  });

  final double arrowAt;
  final bool up;

  /// Left or right: where the arrow points when it stands beside something.
  final AxisDirection? side;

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
        side: side,
      ),
      child: Padding(
        padding: switch (side) {
          null => EdgeInsets.only(top: up ? 0 : arrow, bottom: up ? arrow : 0),
          AxisDirection.right => const EdgeInsets.only(right: arrow),
          _ => const EdgeInsets.only(left: arrow),
        },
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
    required this.side,
  });

  final Color color;
  final Color line;
  final List<BoxShadow> shadow;
  final double arrowAt;
  final bool up;
  final AxisDirection? side;

  @override
  void paint(Canvas canvas, Size size) {
    const high = LinuxSizes.floatGap;
    const radius = LinuxSizes.dialogRadius;
    final beside = side != null;
    final right = side == AxisDirection.right;
    final body = beside
        ? Rect.fromLTRB(
            right ? 0 : high,
            0,
            size.width - (right ? high : 0),
            size.height,
          )
        : Rect.fromLTRB(
            0,
            up ? 0 : high,
            size.width,
            size.height - (up ? high : 0),
          );
    final along = beside ? size.height : size.width;
    // A low bubble has less than an arrow and two corners of room.
    final least = min(radius + high, along / 2);
    final at = (beside && up ? along - arrowAt : arrowAt)
        .clamp(least, along - least)
        .toDouble();
    final arrow = Path();
    if (beside) {
      final base = right ? body.right : body.left;
      arrow
        ..moveTo(base, at - high)
        ..lineTo(right ? size.width - 1 : 1, at)
        ..lineTo(base, at + high)
        ..close();
    } else {
      final base = up ? body.bottom : body.top;
      arrow
        ..moveTo(at - high, base)
        ..lineTo(at, up ? size.height - 1 : 1)
        ..lineTo(at + high, base)
        ..close();
    }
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
      old.up != up ||
      old.side != side;
}

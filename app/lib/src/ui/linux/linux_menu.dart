/// How the menus of the Linux Style layout look. What is in them is in
/// `linux_menus.dart`.
library;

import 'package:flutter/material.dart';

import '../layout_kit/menu.dart';
import '../layout_kit/text_size.dart';
import 'linux_icons.dart';
import 'linux_style.dart';

/// Opens [rows] at a point of the screen, or [below] the place of a button.
/// [strip] is a row of buttons on top. Completes when it has closed.
Future<void> showLinuxMenuRows(
  BuildContext context,
  List<KitMenuEntry> rows, {
  List<KitMenuItem> strip = const [],
  Offset at = Offset.zero,
  Rect? below,
}) {
  final touch = LinuxScope.read(context).input == LinuxInput.touch;
  final look = LinuxScope.read(context);
  KitMenuStyle style(BuildContext inside) => linuxMenuStyle(inside, look.input);
  return below == null
      ? showKitMenu(context, at, rows, strip: strip, style: style, touch: touch)
      : showKitMenuBelow(
          context,
          below,
          rows,
          strip: strip,
          style: style,
          touch: touch,
        );
}

/// The menu is in the overlay of the app, outside of any [LinuxScope]: [input]
/// is that of where it was opened.
KitMenuStyle linuxMenuStyle(BuildContext context, LinuxInput input) {
  final s = LinuxStyle.of(context);
  final sizes = s.size.forInput(input);
  final c = s.color;
  return KitMenuStyle(
    background: c.menu,
    border: s.lines ? c.text : c.menuLine,
    line: c.menuLine,
    text: c.text,
    quietText: c.second,
    offText: c.off,
    highlight: c.menuHover,
    shadow: s.shadow,
    checkIcon: Icons.check,
    submenuIcon: Icons.chevron_right,
    checkArt: const LinuxIcon.fit(Glyph.check),
    submenuArt: const LinuxIcon.fit(Glyph.chevronRight),
    backArt: const LinuxIcon.fit(Glyph.chevronLeft),
    submenusInPlace: true,
    radioRing: true,
    belowGap: LinuxSizes.floatGap,
    arrow: (context, {required up}) => CustomPaint(
      painter: _Arrow(c.menu, s.lines ? c.text : c.menuLine, up: up),
    ),
    iconSpace: false,
    checkSize: LinuxSizes.menuRadio,
    submenuIconSize: 14,
    radius: LinuxSizes.dialogRadius,
    rowRadius: LinuxSizes.radius,
    rowHeight: sizes.menuRow,
    rowInset: LinuxSizes.menuInset,
    rowPadding: LinuxSizes.menuText - LinuxSizes.menuInset,
    padding: LinuxSizes.menuPadding,
    separatorHeight: 13,
    separatorInset: LinuxSizes.menuInset,
    fontSize: LinuxStyle.textSize,
    maxWidth: 420 * textScaleOf(context),
    stripHeight: scaledHeight(context, 52),
    stripMinWidth: 180,
  );
}

/// Points up at the button a menu belongs to, or down from a menu that is [up].
class _Arrow extends CustomPainter {
  const _Arrow(this.color, this.line, {required this.up});
  final Color color;
  final Color line;
  final bool up;

  @override
  void paint(Canvas canvas, Size size) {
    final base = up ? 0.0 : size.height;
    final shape = Path()
      ..moveTo(0, base)
      ..lineTo(size.width / 2, size.height - base)
      ..lineTo(size.width, base);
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
  bool shouldRepaint(_Arrow old) =>
      old.color != color || old.line != line || old.up != up;
}

/// How the menus of the macOS Style layout look. What is in them is in
/// `mac_menus.dart`.
library;

import 'package:flutter/material.dart';

import '../layout_kit/menu.dart';
import '../layout_kit/text_size.dart';
import 'mac_compact_sheet.dart';
import 'mac_icons.dart';
import 'mac_style.dart';

/// Opens [rows] at a point of the screen, or [below] the place of a button.
/// Completes when the menu has closed, so a ring around the row it is for can
/// stay until then. On a phone it is a sheet, which says with [title] what it is
/// about.
Future<void> showMacMenuRows(
  BuildContext context,
  List<KitMenuEntry> rows, {
  Offset at = Offset.zero,
  Rect? below,
  String title = '',
}) {
  final scope = MacScope.read(context);
  final touch = scope.input == MacInput.touch;
  if (touch && scope.compact) {
    return showMacSheetMenu(context, title: title, rows: rows);
  }
  // A menu is drawn over the window rather than in it, so it hears of fingers
  // from here.
  KitMenuStyle style(BuildContext context) =>
      macMenuStyle(context, touch: touch);
  return below == null
      ? showKitMenu(context, at, rows, style: style, touch: touch)
      : showKitMenuBelow(context, below, rows, style: style, touch: touch);
}

KitMenuStyle macMenuStyle(BuildContext context, {bool touch = false}) {
  final s = MacStyle.of(context);
  final dark = Theme.of(context).brightness == Brightness.dark;
  return KitMenuStyle(
    background: s.menu,
    border: Colors.black.withValues(alpha: dark ? .5 : .12),
    line: s.menuLine,
    text: s.name,
    quietText: s.detail,
    offText: s.glyphOff,
    highlight: s.menuHighlight,
    highlightedText: Colors.white,
    shadow: [
      BoxShadow(
        color: Colors.black.withValues(alpha: dark ? .4 : .2),
        blurRadius: 24,
        offset: const Offset(0, 8),
      ),
    ],
    checkIcon: Icons.check,
    submenuIcon: Icons.chevron_right,
    checkArt: const MacIcon(Glyph.check),
    submenuArt: const MacIcon(Glyph.chevronRight),
    iconSpace: false,
    checkSize: 12,
    radius: MacSizes.menuRadius,
    rowRadius: MacSizes.menuRowRadius,
    rowHeight: touch ? scaledHeight(context, MacSizes.finger) : s.size.menuRow,
    rowInset: MacSizes.menuRowInset,
    rowPadding: MacSizes.menuTextInset - MacSizes.menuRowInset,
    padding: MacSizes.menuPadding,
    separatorHeight: MacSizes.menuSeparator,
    separatorInset: MacSizes.menuTextInset,
    fontSize: 13 * MacStyle.fontFactor * (touch ? MacStyle.touchText : 1),
    iconSize: MacSizes.menuIcon,
    iconGap: 6,
    maxWidth: 380 * textScaleOf(context),
  );
}

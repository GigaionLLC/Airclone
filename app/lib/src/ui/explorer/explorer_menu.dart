/// The menus of the Explorer layout: the shared menu in this layout's look.
library;

import 'dart:math';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/material.dart';

import '../layout_kit/menu.dart';
import '../layout_kit/text_size.dart';
import 'explorer_form.dart';
import 'explorer_style.dart';

/// [showKitMenu] for this layout.
Future<void> showExplorerMenu(
  BuildContext context,
  Offset globalPosition,
  List<KitMenuEntry> items, {
  List<KitMenuItem> strip = const [],
}) {
  final fit = ExplorerFormScope.read(context);
  return showKitMenu(
    context,
    globalPosition,
    items,
    strip: strip,
    style: (context) => explorerMenuStyle(context, fit.sizing),
    touch: fit.touch,
  );
}

/// [showKitMenuBelow] for this layout.
Future<void> showExplorerMenuBelow(
  BuildContext context,
  Rect button,
  List<KitMenuEntry> items,
) {
  final fit = ExplorerFormScope.read(context);
  return showKitMenuBelow(
    context,
    button,
    items,
    style: (context) => explorerMenuStyle(context, fit.sizing),
    touch: fit.touch,
  );
}

KitMenuStyle explorerMenuStyle(BuildContext context, ExplorerSizing sizing) {
  final s = ExplorerStyle.of(context);
  final dark = Theme.of(context).brightness == Brightness.dark;
  final scale = textScaleOf(context);
  return KitMenuStyle(
    background: s.flyout,
    border: Colors.black.withValues(alpha: dark ? .4 : .09),
    line: s.c.border,
    text: s.c.text,
    quietText: s.c.textMuted,
    offText: s.c.textFaint,
    highlight: s.hover,
    shadow: [
      BoxShadow(
        color: Colors.black.withValues(alpha: dark ? .3 : .16),
        blurRadius: 16,
        offset: const Offset(0, 8),
      ),
    ],
    checkIcon: FluentIcons.checkmark_16_regular,
    submenuIcon: FluentIcons.chevron_right_12_regular,
    rowHeight: max(sizing.menuRow, 28 * scale),
    rowGap: 4,
    stripHeight: 52 * scale,
  );
}

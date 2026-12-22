import 'dart:math';

import 'package:flutter/material.dart';

import '../theme/tokens.dart';

/// The height of a bar or row that is [base] high at the normal text size: large
/// text (a setting of the operating system) makes it taller instead of being cut
/// off. Smaller text changes nothing.
double explorerHeight(BuildContext context, double base) {
  final more = MediaQuery.textScalerOf(context).scale(12) - 12;
  return base + max(0, more * 1.35);
}

/// How much larger than normal the text is, for widths that have to follow it.
/// Never less than 1: smaller text changes no size.
double explorerTextScale(BuildContext context) =>
    max(1, MediaQuery.textScalerOf(context).scale(12) / 12);

/// For `ButtonStyle.textStyle`, which replaces the theme's whole text style: one
/// with only a size in it would lose the font of the skin.
TextStyle explorerButtonText(BuildContext context) =>
    DefaultTextStyle.of(context).style.merge(const TextStyle(fontSize: 12));

/// The extra paint the Explorer layout needs on top of [AircloneColors]: the
/// layered greys of a window with tabs in it, which no other layout has.
///
/// Read it with [ExplorerStyle.of]. Text, borders and status colours still come
/// from [c], so a widget here never names a palette.
@immutable
class ExplorerStyle {
  const ExplorerStyle._({
    required this.c,
    required this.strip,
    required this.chrome,
    required this.content,
    required this.nav,
    required this.field,
    required this.flyout,
    required this.hover,
    required this.itemHover,
    required this.itemSelected,
    required this.toggled,
    required this.folder,
  });

  /// The app's own palette for everything else (text, border, primary ...).
  final AircloneColors c;

  /// Behind the tabs.
  final Color strip;

  /// The tab in front, the navigation row and the command bar.
  final Color chrome;

  /// File area, details pane and status bar.
  final Color content;

  /// The navigation pane.
  final Color nav;

  /// Address and search.
  final Color field;

  /// Menus and floating cards.
  final Color flyout;

  /// A button under the pointer.
  final Color hover;

  /// A row or tile under the pointer.
  final Color itemHover;
  final Color itemSelected;

  /// A command that is switched on.
  final Color toggled;
  final Color folder;

  static ExplorerStyle of(BuildContext context) {
    final c = AircloneTheme.of(context);
    return Theme.of(context).brightness == Brightness.dark
        ? ExplorerStyle._(
            c: c,
            strip: const Color(0xFF202020),
            chrome: const Color(0xFF2B2B2B),
            content: const Color(0xFF191919),
            nav: const Color(0xFF191919),
            field: const Color(0xFF202020),
            flyout: const Color(0xFF2C2C2C),
            hover: const Color(0xFF383838),
            itemHover: const Color(0xFF2D2D2D),
            itemSelected: const Color(0xFF3D3D3D),
            toggled: const Color(0xFF263C50),
            folder: const Color(0xFFF5C84C),
          )
        : ExplorerStyle._(
            c: c,
            strip: const Color(0xFFE8EBF0),
            chrome: const Color(0xFFF9F9F9),
            content: const Color(0xFFFFFFFF),
            nav: const Color(0xFFFAFAFA),
            field: const Color(0xFFFFFFFF),
            flyout: const Color(0xFFF9F9F9),
            hover: const Color(0xFFEDEDED),
            itemHover: const Color(0xFFE5F3FF),
            itemSelected: const Color(0xFFCCE8FF),
            toggled: const Color(0xFFE2EEFA),
            folder: const Color(0xFFF2BE3E),
          );
  }
}

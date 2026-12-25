/// Sizes that follow the text size of the operating system.
library;

import 'dart:math';

import 'package:flutter/material.dart';

/// The height of a bar or row that is [base] high at the normal text size: large
/// text (a setting of the operating system) makes it taller instead of being cut
/// off. Smaller text changes nothing.
double scaledHeight(BuildContext context, double base) {
  final more = MediaQuery.textScalerOf(context).scale(12) - 12;
  return base + max(0, more * 1.35);
}

/// How much larger than normal the text is, for widths that have to follow it.
/// Never less than 1: smaller text changes no size.
double textScaleOf(BuildContext context) =>
    max(1, MediaQuery.textScalerOf(context).scale(12) / 12);

/// For `ButtonStyle.textStyle`, which replaces the theme's whole text style: one
/// with only a size in it would lose the font of the skin.
TextStyle barButtonText(BuildContext context, {double size = 12}) =>
    DefaultTextStyle.of(context).style.merge(TextStyle(fontSize: size));

/// How wide the one line [text] is in [style], with the font and the text size
/// of [context].
double textWidth(BuildContext context, String text, TextStyle style) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: DefaultTextStyle.of(context).style.merge(style),
    ),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 1,
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}

import 'dart:math';

import 'package:flutter/material.dart';

import '../../state/display_name.dart';

/// One line of text that loses its middle, not its end, when space is short:
/// remotes and folders often differ only in their last few characters. The
/// whole text is then in a tooltip.
class ExplorerPlaceLabel extends StatelessWidget {
  const ExplorerPlaceLabel(this.text, {super.key, required this.style});
  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final painter = TextPainter(
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      );
      final full = DefaultTextStyle.of(context).style.merge(style);
      bool fits(String s) {
        painter
          ..text = TextSpan(text: s, style: full)
          ..layout();
        return painter.width <= box.maxWidth;
      }

      final safe = displayName(text);
      var shown = safe;
      if (!fits(safe)) {
        var low = 1;
        var high = max(1, safe.characters.length - 1);
        while (low < high) {
          final middle = (low + high + 1) ~/ 2;
          fits(_cut(safe, middle)) ? low = middle : high = middle - 1;
        }
        shown = _cut(safe, low);
      }
      painter.dispose();
      final line = Text(
        shown,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.clip,
        semanticsLabel: shown == safe ? null : safe,
        style: style,
      );
      return shown == safe
          ? line
          : Tooltip(
              message: safe,
              waitDuration: const Duration(milliseconds: 500),
              excludeFromSemantics: true,
              child: line,
            );
    },
  );

  /// [text] with its middle cut out to leave at most [max] characters.
  String _cut(String text, int max) {
    final all = text.characters;
    if (max < 3) return '\u2026';
    final tail = (max - 1) ~/ 2;
    return '${all.take(max - 1 - tail)}\u2026${all.takeLast(tail)}';
  }
}

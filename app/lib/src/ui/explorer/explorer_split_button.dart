import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../commands/command.dart';
import '../commands/split_commands.dart';
import '../icons/app_glyph.dart';
import '../layout_kit/text_size.dart';
import 'explorer_command_icons.dart';
import 'explorer_form.dart';
import 'explorer_nav_row_button.dart';
import 'explorer_style.dart';

/// Splits the window, or closes the split again. Beside the button for a new
/// tab, and like it always there: without room for two sides it says so.
class ExplorerSplitButton extends ConsumerWidget {
  const ExplorerSplitButton({super.key, this.word = false, this.height});

  /// The word beside the sign, which is the first thing to go.
  final bool word;
  final double? height;

  static TextStyle _style(BuildContext context) =>
      barButtonText(context, size: 13);
  static const double _sign = 16;

  static double widthOf(BuildContext context, {required bool word}) => word
      ? (_sign +
                6 +
                textWidth(context, SplitButtonLook.label, _style(context)) +
                2 * 10)
            .ceilToDouble()
      : ExplorerSizing.of(context).button;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ExplorerStyle.of(context).c;
    final look = SplitButtonLook.watch(context, ref);
    final color = look.dim ? c.textFaint : c.text;
    final sign = AppGlyph(
      Glyph.splitView,
      size: ExplorerSizing.of(context).touch && !word ? 20 : _sign,
      color: look.on ? c.primary : color,
      style: kExplorerGlyphStyle,
    );
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      excludeFromSemantics: true,
      onSecondaryTapDown: (d) =>
          showSplitOrientationMenu(context, ref, d.globalPosition),
      onLongPressStart: (d) =>
          showSplitOrientationMenu(context, ref, d.globalPosition),
      child: ExplorerChromeButton(
        key: const ValueKey('split-button'),
        tooltip: look.tooltip,
        label: SplitButtonLook.label,
        on: look.on,
        toggled: look.on,
        width: widthOf(context, word: word),
        height: height,
        onPressed: () => toggleSplit(CommandScope(context, ref)),
        child: ExcludeSemantics(
          child: word
              ? Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    sign,
                    const SizedBox(width: 6),
                    Text(
                      SplitButtonLook.label,
                      maxLines: 1,
                      softWrap: false,
                      style: _style(context).copyWith(color: color),
                    ),
                  ],
                )
              : sign,
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../commands/app_commands.dart';
import '../commands/split_commands.dart';
import 'mac_button.dart';
import 'mac_icons.dart';
import 'mac_item.dart' show macTextWidth;
import 'mac_style.dart';

/// Splits the window, or closes the split again. It never leaves its bar:
/// without room for two sides it says so.
class MacSplitButton extends ConsumerWidget {
  const MacSplitButton({super.key, this.word = false, this.plain = false});

  /// The word beside the sign, which is the first thing to go.
  final bool word;

  /// Without a capsule and in the accent color, as the buttons on a phone are.
  final bool plain;

  static const _plainIcon = 22.0;
  static const _between = 6.0;
  static const _beside = 11.0;

  /// What the word adds to the width.
  static double wordWidth(BuildContext context, {bool plain = false}) {
    final s = MacStyle.of(context);
    final sign = s.size.input == MacInput.touch
        ? MacSizes.finger
        : MacSizes.selectedViewWidth;
    return ((plain ? _plainIcon : MacSizes.toolbarIcon) +
            _between +
            macTextWidth(
              context,
              SplitButtonLook.label,
              s.text(plain ? 14 : 13),
            ) +
            2 * _beside -
            sign)
        .ceilToDouble();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = MacStyle.of(context);
    final look = SplitButtonLook.watch(context, ref);
    final height = plain ? s.size.capsule : s.size.selectedView;
    final color = look.dim
        ? s.glyphOff
        : plain
        ? s.accent
        : look.on
        ? s.accent
        : s.glyph;
    final button = MacPressable(
      key: const ValueKey('split-button'),
      label: SplitButtonLook.label,
      tooltip: look.tooltip,
      toggled: look.on,
      onPressed: () => toggleSplit(CommandScope(context, ref)),
      radius: height / 2,
      child: Container(
        constraints: BoxConstraints(
          minWidth: s.size.input == MacInput.touch
              ? MacSizes.finger
              : MacSizes.selectedViewWidth,
        ),
        height: height,
        padding: word ? const EdgeInsets.symmetric(horizontal: _beside) : null,
        decoration: BoxDecoration(
          color: look.on ? s.selectedView : null,
          borderRadius: BorderRadius.circular(height / 2),
        ),
        child: Center(
          widthFactor: 1,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              MacIcon(
                Glyph.splitView,
                size: plain ? _plainIcon : MacSizes.toolbarIcon,
                color: color,
              ),
              if (word) ...[
                const SizedBox(width: _between),
                Text(
                  SplitButtonLook.label,
                  maxLines: 1,
                  softWrap: false,
                  style: s.text(
                    plain ? 14 : 13,
                    color: look.dim || plain ? color : null,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
    final wrapped = plain ? button : MacCapsule(children: [button]);
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      excludeFromSemantics: true,
      onSecondaryTapDown: (d) =>
          showSplitOrientationMenu(context, ref, d.globalPosition),
      onLongPressStart: (d) =>
          showSplitOrientationMenu(context, ref, d.globalPosition),
      child: wrapped,
    );
  }
}

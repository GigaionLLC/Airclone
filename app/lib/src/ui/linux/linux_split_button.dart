import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../commands/app_commands.dart';
import '../commands/split_commands.dart';
import '../layout_kit/text_size.dart';
import 'linux_button.dart';
import 'linux_icons.dart';
import 'linux_style.dart';

/// Splits the window, or closes the split again. It never leaves its strip:
/// without room for two sides it says so.
class LinuxSplitButton extends ConsumerWidget {
  const LinuxSplitButton({super.key, this.word = false});

  /// The word beside the sign, which is the first thing to go.
  final bool word;

  /// What the word adds to the width.
  static double wordWidth(BuildContext context) => LinuxButton.wordWidth(
    textWidth(context, SplitButtonLook.label, LinuxStyle.of(context).body),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = SplitButtonLook.watch(context, ref);
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      excludeFromSemantics: true,
      onSecondaryTapDown: (d) =>
          showSplitOrientationMenu(context, ref, d.globalPosition),
      onLongPressStart: (d) =>
          showSplitOrientationMenu(context, ref, d.globalPosition),
      child: LinuxButton(
        key: const ValueKey('split-button'),
        glyph: Glyph.splitView,
        label: SplitButtonLook.label,
        tooltip: look.tooltip,
        word: word ? SplitButtonLook.label : null,
        width: LinuxSizes.searchWidth,
        on: look.on,
        toggled: look.on,
        dim: look.dim,
        onPressed: () => toggleSplit(CommandScope(context, ref)),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../../state/pane_layout.dart';
import '../commands/app_commands.dart' show CommandScope;
import '../commands/split_commands.dart';
import '../theme/tokens.dart';
import 'kit_tv_look.dart';
import 'kit_tv_parts.dart';

/// The row under the header of a page in a split: what goes to the other side,
/// and what closes this one.
class KitTvSides extends StatelessWidget {
  const KitTvSides({super.key, required this.pane});
  final int pane;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: Space.x2),
    child: SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          const KitTvSplitButton(key: ValueKey('split')),
          KitTvCloseSideButton(key: const ValueKey('close side'), pane: pane),
        ],
      ),
    ),
  );
}

/// "Split", or in a split what goes to its other side, with what is open there:
/// a television shows one side at a time.
class KitTvSplitButton extends ConsumerWidget {
  const KitTvSplitButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final split = !ref.watch(singlePaneProvider);
    final words = KitTvTheme.of(context).words;
    final there = ref.watch(
      paneProvider(1 - ref.watch(activePaneProvider)).select(
        (s) => s.activeIsConsole
            ? 'Console'
            : s.remote == null
            ? words.home
            : s.path.isEmpty
            ? s.remote!.name
            : s.path.split('/').last,
      ),
    );
    return KitTvButton(
      icon: split ? KitTvIcon.otherSide : KitTvIcon.split,
      label: split ? '${words.otherSide}: $there' : SplitButtonLook.label,
      shown: split ? '${words.otherSide}: ${_short(there)}' : null,
      onPressed: () {
        if (!split) return toggleSplit(CommandScope(context, ref));
        final side = ref.read(activePaneProvider.notifier);
        side.state = 1 - side.state;
      },
    );
  }
}

/// Without its middle: the end of a remote's name tells it from others.
String _short(String name) {
  final letters = name.characters;
  return letters.length <= 18
      ? name
      : '${letters.take(8)}\u2026${letters.takeLast(8)}';
}

/// Closes the side [pane], and the other one is all there is again.
class KitTvCloseSideButton extends ConsumerWidget {
  const KitTvCloseSideButton({super.key, required this.pane});
  final int pane;

  @override
  Widget build(BuildContext context, WidgetRef ref) => KitTvButton(
    icon: KitTvIcon.clear,
    label: KitTvTheme.of(context).words.closeSide,
    onPressed: () => closeSplitSide(context, ref, pane),
  );
}

/// Which side of a split [pane] is, or null when it is all there is.
String? kitTvSide(WidgetRef ref, int pane) =>
    ref.watch(singlePaneProvider) ? null : 'Side ${pane + 1} of 2';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../../state/pane_layout.dart';
import '../commands/app_commands.dart' show CommandScope;
import '../commands/split_commands.dart';
import 'kit_tv_look.dart';
import 'kit_tv_parts.dart';

/// "Split", or in a split what goes to its other side: a television shows one
/// side at a time. The menu closes one again.
class KitTvSplitButton extends ConsumerWidget {
  const KitTvSplitButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final split = !ref.watch(singlePaneProvider);
    final words = KitTvTheme.of(context).words;
    return KitTvButton(
      icon: split ? KitTvIcon.otherSide : KitTvIcon.split,
      label: split ? words.otherSide : SplitButtonLook.label,
      onPressed: () {
        if (!split) return toggleSplit(CommandScope(context, ref));
        final side = ref.read(activePaneProvider.notifier);
        side.state = 1 - side.state;
      },
    );
  }
}

/// Which side of a split [pane] is, or null when it is all there is.
String? kitTvSide(WidgetRef ref, int pane) =>
    ref.watch(singlePaneProvider) ? null : 'Side ${pane + 1} of 2';

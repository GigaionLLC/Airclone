import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../commands/entry_target.dart';
import 'linux_item.dart';
import 'linux_style.dart';

/// What is selected in [pane], at the bottom of its files. Nothing without a
/// selection. It lets every press through.
///
/// Stand-in: it stays where the pointer is, and says nothing by itself.
class LinuxPill extends ConsumerWidget {
  const LinuxPill({super.key, required this.pane});
  final int pane;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = ref.watch(
      paneProvider(pane).select(
        (s) => linuxSelectionText([
          for (final g in selectionGroups(s)) ...g.files,
        ]),
      ),
    );
    if (text.isEmpty) return const SizedBox.shrink();
    final s = LinuxStyle.of(context);
    return IgnorePointer(
      child: Container(
        constraints: BoxConstraints(minHeight: s.size.pill, maxWidth: 360),
        padding: const EdgeInsets.symmetric(
          horizontal: LinuxSizes.pillPadding,
          vertical: 4,
        ),
        decoration: BoxDecoration(
          color: s.color.field,
          borderRadius: BorderRadius.circular(LinuxSizes.cardRadius),
          border: s.lines ? Border.all(color: s.color.text) : null,
        ),
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: s.body,
        ),
      ),
    );
  }
}

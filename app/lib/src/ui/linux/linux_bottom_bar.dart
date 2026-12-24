import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/window_tabs.dart';
import '../commands/app_commands.dart';
import 'linux_button.dart';
import 'linux_header.dart' show LinuxStep;
import 'linux_icons.dart';
import 'linux_jobs_row.dart';
import 'linux_split_button.dart';
import 'linux_style.dart';
import 'linux_view_button.dart';

/// The strip at the bottom of a narrow window: Back and Forward, and at the
/// other end the jobs, Split, the tabs and the view.
///
/// The transfers are always here, because the side bar is not in sight.
class LinuxBottomBar extends StatelessWidget {
  const LinuxBottomBar({super.key});

  @override
  Widget build(BuildContext context) {
    final s = LinuxStyle.of(context);
    return Container(
      height: s.size.strip,
      decoration: BoxDecoration(
        color: s.strip,
        border: Border(top: BorderSide(color: s.color.edge)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: LinuxSizes.stripInset),
      child: Opacity(
        opacity: s.windowActive || s.lines ? 1 : LinuxSizes.stripOff,
        child: Material(
          type: MaterialType.transparency,
          child: LayoutBuilder(
            builder: (context, box) {
              final one = s.size.input == LinuxInput.touch
                  ? LinuxSizes.finger
                  : LinuxSizes.searchWidth;
              // Beside the two steps, Split, the tabs, and the two of the view.
              final room = box.maxWidth - 6 * one - 1;
              final wide = LinuxSplitButton.wordWidth(context);
              // Before the words of the jobs, which has a sign for each state.
              final word = room - wide >= s.size.button;
              // On the smallest phones Forward goes: Back is what gets one out
              // of a folder, and everything else here has no other place.
              final forward = room >= s.size.button;
              return Row(
                children: [
                  const LinuxStep(back: true),
                  if (forward) const LinuxStep(back: false),
                  const Spacer(),
                  LinuxJobsButton(room: word ? room - wide : room),
                  LinuxSplitButton(word: word),
                  const LinuxTabsButton(),
                  const LinuxViewButton(),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// How many tabs there are. It shows them all.
class LinuxTabsButton extends ConsumerWidget {
  const LinuxTabsButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = LinuxStyle.of(context);
    final count = ref.watch(windowTabsProvider.select((w) => w.tabs.length));
    return Stack(
      alignment: Alignment.center,
      children: [
        LinuxButton(
          // The number stands over it.
          glyph: Glyph.tabCount,
          iconSize: 0,
          label: count == 1 ? '1 tab' : '$count tabs',
          tooltip: MoreCommands.tabOverview.label(CommandScope(context, ref)),
          width: LinuxSizes.searchWidth,
          onPressed: () =>
              MoreCommands.tabOverview.call(CommandScope(context, ref)),
        ),
        IgnorePointer(
          child: ExcludeSemantics(
            child: Container(
              width: 18,
              height: 18,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(5),
                border: Border.all(color: s.color.text, width: 2),
              ),
              child: Text(
                count > 99 ? '\u2026' : '$count',
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.visible,
                textScaler: TextScaler.noScaling,
                style: s
                    .text(size: count > 9 ? 9 : 11, bold: true)
                    .copyWith(height: 1),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

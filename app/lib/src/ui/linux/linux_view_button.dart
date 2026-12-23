import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../commands/app_commands.dart';
import 'linux_button.dart';
import 'linux_icons.dart';
import 'linux_menus.dart';
import 'linux_style.dart';

/// Two buttons in one: the first shows the other view and goes to it, the second
/// opens the view menu. Grey where there are no files.
class LinuxViewButton extends ConsumerWidget {
  const LinuxViewButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (files, grid) = ref.watch(
      paneProvider(ref.watch(activePaneProvider)).select(
        (s) => (
          s.remote != null && !s.activeIsConsole,
          s.viewMode == ViewMode.grid,
        ),
      ),
    );
    final other = grid ? AppCommands.viewFolders : AppCommands.viewIcons;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        LinuxButton(
          glyph: grid ? Glyph.viewList : Glyph.viewIcons,
          label: grid ? 'Show as a list' : 'Show as icons',
          width: LinuxSizes.viewWidth,
          onPressed: files
              ? () => other.call(CommandScope(context, ref))
              : null,
        ),
        Builder(
          builder: (context) => LinuxButton(
            glyph: Glyph.chevronDown,
            label: 'View menu',
            width: LinuxSizes.viewArrowWidth,
            iconSize: 12,
            onPressed: files
                ? () => showLinuxMenu(
                    context,
                    LinuxMenu.view,
                    CommandScope(context, ref),
                    below: linuxPlaceOf(context),
                  )
                : null,
          ),
        ),
      ],
    );
  }
}

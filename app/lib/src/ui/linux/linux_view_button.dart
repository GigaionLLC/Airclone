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
class LinuxViewButton extends ConsumerStatefulWidget {
  const LinuxViewButton({super.key});

  @override
  ConsumerState<LinuxViewButton> createState() => _LinuxViewButtonState();
}

class _LinuxViewButtonState extends ConsumerState<LinuxViewButton> {
  final _arrow = GlobalKey(debugLabel: 'view menu');
  bool _open = false;

  Future<void> _menu() async {
    setState(() => _open = true);
    await showLinuxMenu(
      context,
      LinuxMenu.view,
      CommandScope(context, ref),
      below: linuxPlaceOf(_arrow.currentContext!),
    );
    if (mounted) setState(() => _open = false);
  }

  @override
  Widget build(BuildContext context) {
    watchCommands(ref);
    final (files, grid) = ref.watch(
      paneProvider(ref.watch(activePaneProvider)).select(
        (s) => (
          s.remote != null && !s.activeIsConsole,
          s.viewMode == ViewMode.grid,
        ),
      ),
    );
    final other = grid ? AppCommands.viewFolders : AppCommands.viewIcons;
    final keys = CommandScope(context, ref).shortcutOf(other);
    final name = grid ? 'Show as a list' : 'Show as icons';
    final s = LinuxStyle.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: _open ? s.color.buttonOpen : null,
        borderRadius: BorderRadius.circular(LinuxSizes.radius),
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            LinuxButton(
              glyph: grid ? Glyph.viewList : Glyph.viewIcons,
              label: name,
              tooltip: !files
                  ? 'Open a folder to change its view'
                  : keys == null
                  ? name
                  : '$name ($keys)',
              width: LinuxSizes.viewWidth,
              onPressed: files
                  ? () => other.call(CommandScope(context, ref))
                  : null,
            ),
            SizedBox(
              width: 1,
              height: s.size.button - 2 * LinuxSizes.stripInset,
              child: ColoredBox(color: s.color.groupLine),
            ),
            LinuxButton(
              key: _arrow,
              glyph: Glyph.chevronDown,
              label: 'View menu',
              width: LinuxSizes.viewArrowWidth,
              iconSize: 12,
              on: _open,
              onPressed: files ? _menu : null,
            ),
          ],
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../../state/shell_layout.dart';
import '../commands/app_commands.dart';
import '../title_bar_row.dart';
import 'linux_button.dart';
import 'linux_icons.dart';
import 'linux_jobs_row.dart';
import 'linux_path_field.dart';
import 'linux_search_field.dart';
import 'linux_style.dart';
import 'linux_view_button.dart';

/// What a window, a tab and the side bar call the open folder of [s]: the name
/// of the remote at its top, and [linuxPlaces] without one.
String linuxTitle(BrowserState s) => s.activeIsConsole
    ? 'Console'
    : s.remote == null
    ? linuxPlaces
    : s.openFolder.isEmpty
    ? s.remote!.name
    : s.openFolder.split('/').last;

/// What the page with the remotes and disks is called.
const linuxPlaces = 'All locations';

/// The parts of the title bar that move the window, for `TitleBarRoom.drag`. The
/// strip of the side bar and that of the files are one bar together, and no two
/// parts may have one number.
abstract final class LinuxDrag {
  static const sidebar = 0;
  static const header = 1;
}

/// The strip above the files, which on Windows is the title bar together with
/// that of the side bar.
///
/// Stand-in: the path and the search are the ones of the other layouts.
class LinuxHeader extends ConsumerWidget {
  const LinuxHeader({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = LinuxStyle.of(context);
    final pane = ref.watch(activePaneProvider);
    final sidebar = ref.watch(sidebarVisibleProvider);
    const gap = SizedBox(width: LinuxSizes.stripInset);
    return TitleBarRow(
      builder: (context, bar) => Container(
        height: s.size.strip,
        color: s.strip,
        child: LayoutBuilder(
          builder: (context, box) => Row(
            children: [
              gap,
              if (!sidebar) ...[LinuxCommandButton(AppCommands.navPane), gap],
              LinuxCommandButton(AppCommands.back),
              gap,
              LinuxCommandButton(AppCommands.forward),
              gap,
              Expanded(
                flex: 3,
                child: LinuxPathField(key: ValueKey(pane), pane: pane),
              ),
              gap,
              Expanded(
                child: LinuxSearchField(
                  key: ValueKey(('find', pane)),
                  pane: pane,
                ),
              ),
              gap,
              // The place of the jobs while the side bar is not there.
              if (!sidebar) ...[const LinuxJobsButton(), gap],
              const LinuxViewButton(),
              if (bar.shown)
                SizedBox(width: 24, child: bar.drag(part: LinuxDrag.header))
              else
                gap,
              SizedBox(width: bar.buttons),
            ],
          ),
        ),
      ),
    );
  }
}

/// The button for the menu of the open folder. The key for it opens the menu
/// here too: [linuxOpenFolderMenu].
class LinuxFolderMenuButton extends ConsumerWidget {
  const LinuxFolderMenuButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => LinuxButton(
    key: _folderMenuKey,
    glyph: Glyph.moreVertical,
    label: 'Folder menu',
    tooltip: 'Folder menu (F10)',
    width: LinuxSizes.folderMenuWidth,
    onPressed: () => MoreCommands.folderMenu.call(CommandScope(context, ref)),
  );
}

final _folderMenuKey = GlobalKey(debugLabel: 'folder menu');

/// Where [LinuxFolderMenuButton] is on the screen, or null while it is not.
Rect? linuxFolderMenuPlace() => switch (_folderMenuKey.currentContext) {
  final at? => linuxPlaceOf(at),
  null => null,
};

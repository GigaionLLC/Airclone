import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../commands/app_commands.dart';
import '../title_bar_row.dart';
import 'mac_button.dart';
import 'mac_icons.dart';
import 'mac_menus.dart';
import 'mac_search_field.dart';
import 'mac_style.dart';
import 'mac_transfers.dart';

/// What the window, a tab and the path bar call the open folder of [s]: the
/// name of the remote at its top, and [macHome] on the start page.
String macTitle(BrowserState s) => s.activeIsConsole
    ? 'Console'
    : s.remote == null
    ? macHome
    : s.openFolder.isEmpty
    ? s.remote!.name
    : s.openFolder.split('/').last;

/// What the start page is called here, whatever the computer is.
const macHome = 'Computer';

/// The row on top, which on Windows is the title bar.
///
/// Stand-in: what does not fit is left out, and stays in the (...) menu.
class MacToolbar extends ConsumerWidget {
  const MacToolbar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = MacStyle.of(context);
    final pane = ref.watch(activePaneProvider);
    final title = ref.watch(paneProvider(pane).select(macTitle));
    const gap = SizedBox(width: MacSizes.toolbarGap);
    return TitleBarRow(
      builder: (context, bar) => Container(
        height: s.size.toolbar,
        decoration: BoxDecoration(
          color: s.toolbar,
          border: Border(bottom: BorderSide(color: s.line)),
        ),
        child: LayoutBuilder(
          builder: (context, box) {
            final room = box.maxWidth - bar.buttons;
            return Row(
              children: [
                gap,
                MacCapsule(
                  width: MacSizes.backForwardWidth,
                  children: [
                    MacCommandButton(AppCommands.back),
                    MacCommandButton(AppCommands.forward),
                  ],
                ),
                const SizedBox(width: MacSizes.titleGap),
                Expanded(
                  child: bar.drag(
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: s.titleText,
                      ),
                    ),
                  ),
                ),
                if (room >= 620) ...[
                  gap,
                  MacCapsule(
                    width: MacSizes.viewsWidth,
                    children: [
                      MacCommandButton(AppCommands.viewIcons),
                      MacCommandButton(AppCommands.viewFolders),
                      MacCommandButton(AppCommands.viewColumns),
                      MacCommandButton(AppCommands.viewOneLarge),
                    ],
                  ),
                ],
                gap,
                MacCapsule(
                  children: [
                    if (room >= 700) MacCommandButton(AppCommands.share),
                    const _More(),
                  ],
                ),
                gap,
                const MacTransfersButton(),
                gap,
                SizedBox(
                  width: (room * .3).clamp(110, MacSizes.searchWidth),
                  child: MacSearchField(key: ValueKey(pane), pane: pane),
                ),
                gap,
                SizedBox(width: bar.buttons),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _More extends ConsumerWidget {
  const _More();

  @override
  Widget build(BuildContext context, WidgetRef ref) => MacToolbarButton(
    glyph: Glyph.more,
    label: 'More',
    onPressed: () {
      final box = context.findRenderObject()! as RenderBox;
      showMacMenu(
        context,
        MacMenu.more,
        CommandScope(context, ref),
        below: box.localToGlobal(Offset.zero) & box.size,
      );
    },
  );
}

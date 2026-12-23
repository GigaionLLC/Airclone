import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../commands/app_commands.dart';
import '../layout_kit/places.dart';
import 'linux_button.dart';
import 'linux_icons.dart';
import 'linux_menus.dart';
import 'linux_sidebar_row.dart';
import 'linux_style.dart';

/// What [pane] shows without a folder: the remotes and the disks of this
/// computer, with a bar at the bottom to add one.
///
/// Stand-in: their names, without groups, kinds or free space.
class LinuxPlacesPage extends ConsumerWidget {
  const LinuxPlacesPage({super.key, required this.pane});
  final int pane;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = LinuxStyle.of(context);
    final places = [
      ...ref.watch(remotePlacesProvider).valueOrNull ?? const <KitPlace>[],
      ...ref.watch(drivePlacesProvider),
    ];
    return Material(
      color: s.color.content,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ListView(
              primary: false,
              padding: const EdgeInsets.all(LinuxSizes.listInset),
              children: [
                for (final p in places)
                  LinuxSidebarRow(
                    glyph: linuxPlaceGlyph(p),
                    label: p.label,
                    onTap: () => ref
                        .read(paneProvider(pane).notifier)
                        .goTo(p.remote, p.path),
                    onMenu: (at) => showLinuxMenu(
                      context,
                      LinuxMenu.place,
                      CommandScope(
                        context,
                        ref,
                        pane: pane,
                        place: linuxPlace(p),
                      ),
                      at: at,
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(LinuxSizes.sidebarInset),
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: LinuxTextButton(
                label: 'Add a remote\u2026',
                height: s.size.button,
                onPressed: () => AppCommands.addRemote.call(
                  CommandScope(context, ref, pane: pane),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

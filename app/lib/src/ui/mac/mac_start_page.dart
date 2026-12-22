import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../commands/app_commands.dart';
import '../layout_kit/places.dart';
import '../theme/tokens.dart';
import 'mac_icons.dart';
import 'mac_menus.dart';
import 'mac_style.dart';

/// What [pane] shows without a remote: the remotes and disks.
///
/// Stand-in: their names.
class MacStartPage extends ConsumerWidget {
  const MacStartPage({super.key, required this.pane});
  final int pane;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = MacStyle.of(context);
    final places = [
      ...ref.watch(remotePlacesProvider).valueOrNull ?? const <KitPlace>[],
      ...ref.watch(drivePlacesProvider),
      ...ref.watch(pinnedPlacesProvider),
    ];
    return Material(
      color: s.content,
      child: ListView(
        primary: false,
        padding: const EdgeInsets.all(Space.x4),
        children: [
          Wrap(
            spacing: Space.x2,
            runSpacing: Space.x2,
            children: [
              for (final p in places)
                GestureDetector(
                  onSecondaryTapUp: (d) => showMacMenu(
                    context,
                    MacMenu.place,
                    CommandScope(context, ref, pane: pane, place: macPlace(p)),
                    at: d.globalPosition,
                  ),
                  child: TextButton.icon(
                    onPressed: () => ref
                        .read(paneProvider(pane).notifier)
                        .goTo(p.remote, p.path),
                    icon: MacIcon(macPlaceGlyph(p), color: s.favoriteIcon),
                    label: Text(p.label, style: s.rowText),
                  ),
                ),
              TextButton.icon(
                onPressed: () =>
                    AppCommands.addRemote.call(CommandScope(context, ref)),
                icon: MacIcon(Glyph.add, color: s.locationIcon),
                label: Text('Add a remote\u2026', style: s.rowText),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

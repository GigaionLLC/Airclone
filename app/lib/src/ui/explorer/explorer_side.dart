/// The side bar of the Explorer layout, for what all layouts share: its groups,
/// and how it looks while something is dragged.
library;

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/cloud_folders.dart';
import '../../state/explorer_places.dart';
import '../../state/layout_options.dart';
import '../../state/side_bar_order.dart';
import '../layout_kit/drag.dart';
import '../layout_kit/menu_panel.dart';
import '../layout_kit/places.dart';
import '../layout_kit/side_list.dart';
import '../layout_kit/side_order.dart';
import '../theme/tokens.dart';
import 'explorer_compact_sheet.dart';
import 'explorer_menu.dart';
import 'explorer_nav_pane_row.dart' show explorerIconOf;
import 'explorer_style.dart';

/// Short, and it says that this is not Airclone's own Quick access.
const kExplorerPlaces = 'From Explorer';

const explorerSide = KitSide(
  groups: {
    SideBarGroup.pins: 'Quick access',
    SideBarGroup.explorer: kExplorerPlaces,
    SideBarGroup.computer: 'This PC',
    SideBarGroup.clouds: 'Cloud',
  },
  pinTo: 'Pin to Quick access',
  addFolder: '“Add a folder to the navigation pane…” in the menu “New”',
  icons: (
    up: FluentIcons.arrow_up_16_regular,
    down: FluentIcons.arrow_down_16_regular,
    group: FluentIcons.re_order_16_regular,
    reset: FluentIcons.arrow_undo_16_regular,
    folder: FluentIcons.folder_add_16_regular,
    rename: FluentIcons.rename_16_regular,
    remove: FluentIcons.folder_prohibited_16_regular,
  ),
);

KitSideLook explorerSideLook(BuildContext context) => KitSideLook(
  line: ExplorerStyle.of(context).c.primary,
  inset: const EdgeInsets.fromLTRB(Space.x2, 0, Space.x1, 0),
  label: (text, {required no}) => _Says(
    text,
    sentence: no,
    leading: (s) => Icon(
      no ? FluentIcons.prohibited_16_regular : FluentIcons.pin_16_regular,
      size: 12,
      color: no ? s.c.textMuted : s.c.primary,
    ),
  ),
  picture: explorerSidePicture,
);

/// Under the pointer while a row of the pane or a tile of This PC is dragged.
Widget explorerSidePicture(KitPlace? place, String name) => _Says(
  name,
  leading: (s) => place == null
      ? Icon(FluentIcons.re_order_16_regular, size: 16, color: s.c.textMuted)
      : explorerIconOf(place, 16),
);

class _Says extends StatelessWidget {
  const _Says(this.text, {this.sentence = false, required this.leading});
  final String text;
  final bool sentence;
  final Widget Function(ExplorerStyle s) leading;

  @override
  Widget build(BuildContext context) {
    final s = ExplorerStyle.of(context);
    return KitDropLabel.saying(
      text,
      sentence: sentence,
      leading: leading(s),
      background: s.flyout,
      border: s.c.borderStrong,
      textColor: s.c.text,
    );
  }
}

/// The menu of a heading, at the pointer.
Future<void> showExplorerGroupMenu(
  BuildContext context,
  WidgetRef ref, {
  required SideBarGroup group,
  required Offset at,
}) => showExplorerMenu(context, at, _groupRows(ref, group));

/// Where there is a Windows Explorer, each heading can bring its group back.
List<KitMenuEntry> _groupRows(WidgetRef ref, SideBarGroup group) {
  final shown = ref.read(layoutOptionsProvider).explorerPlaces;
  return [
    ...kitGroupRows(ref, explorerSide, group),
    if (ref.read(explorerPlacesReaderProvider) != null) ...[
      const KitMenuSeparator(),
      KitMenuItem(
        label: shown ? 'Hide “$kExplorerPlaces”' : 'Show “$kExplorerPlaces”',
        icon: shown
            ? FluentIcons.eye_off_16_regular
            : FluentIcons.eye_16_regular,
        tooltip: 'What Windows Explorer has on its left side',
        onSelected: () => ref
            .read(layoutOptionsProvider.notifier)
            .change((o) => o.copyWith(explorerPlaces: !shown)),
      ),
    ],
  ];
}

/// The same from the bottom of a phone.
Future<void> showExplorerCompactGroupMenu(
  BuildContext context,
  WidgetRef ref,
  SideBarGroup group,
) => showExplorerCompactRows(
  context,
  ref,
  title: explorerSide.groups[group]!,
  rows: (w) => _groupRows(w.ref, group),
);

/// The menu of a folder of clouds, from the bottom of a phone.
Future<void> showExplorerCompactFolderMenu(
  BuildContext context,
  WidgetRef ref,
  String folder,
) => showExplorerCompactRows(
  context,
  ref,
  title: cloudFolderName(folder),
  rows: (w) => kitCloudFolderRows(w.ref, explorerSide, folder),
);

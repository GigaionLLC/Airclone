/// The side bar of Linux Style, for what all layouts share: its groups, and how
/// it looks while something is dragged.
///
/// The groups have no titles here, only a line between them. So they are not
/// dragged: each of their places has them in its menu.
library;

import '../../state/display_name.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/side_bar_order.dart';
import '../commands/app_commands.dart';
import '../layout_kit/places.dart';
import '../layout_kit/side_list.dart';
import '../layout_kit/side_order.dart';
import 'linux_drag.dart';
import 'linux_icons.dart';
import 'linux_menu.dart';
import 'linux_menus.dart';
import 'linux_style.dart';

const linuxSide = KitSide(
  groups: {
    SideBarGroup.pins: 'Bookmarks',
    SideBarGroup.explorer: 'From the file manager',
    SideBarGroup.clouds: 'Remotes',
    SideBarGroup.computer: 'Disks',
  },
  pinTo: 'Add to Bookmarks',
  addFolder: '“Add a folder to the sidebar…” in the main menu',
  locationsFirst: true,
  homeApart: true,
);

KitSideLook linuxSideLook(BuildContext context) => KitSideLook(
  line: LinuxStyle.of(context).color.accent,
  inset: const EdgeInsets.symmetric(horizontal: LinuxSizes.sidebarInset),
  label: (text, {required no}) => LinuxDragLabel(
    glyph: no ? Glyph.warning : Glyph.pin,
    text: text,
    sentence: no,
  ),
  picture: linuxSidePicture,
);

/// Under the pointer while a row of the side bar or a card is dragged.
Widget linuxSidePicture(KitPlace? place, String name) => LinuxDragLabel(
  glyph: place == null ? Glyph.menu : linuxPlaceGlyph(place),
  text: displayName(name),
);

/// The menu of a place, with what moves it and its group at the end.
void showLinuxPlaceMenu(
  BuildContext context,
  WidgetRef ref,
  KitPlace place, {
  int? pane,
  required Offset at,
}) => unawaited(
  showLinuxMenuRows(
    context,
    [
      ...linuxMenuRows(
        CommandScope(context, ref, pane: pane, place: linuxPlace(place)),
        linuxMenuGroups(LinuxMenu.place),
      ),
      // All locations has groups of its own.
      ...kitPlaceMoveRows(ref, linuxSide, place, withGroup: pane == null),
    ],
    title: place.label,
    at: at,
  ),
);

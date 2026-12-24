/// The side bar of macOS Style, for what all layouts share: its groups, and how
/// it looks while something is dragged.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/side_bar_order.dart';
import '../commands/app_commands.dart';
import '../layout_kit/places.dart';
import '../layout_kit/side_list.dart';
import '../layout_kit/side_order.dart';
import 'mac_icons.dart';
import 'mac_menu.dart';
import 'mac_menus.dart';
import 'mac_place_drop.dart';
import 'mac_sidebar_sections.dart' show kMacAddFolder;
import 'mac_style.dart';

const _groups = {
  SideBarGroup.pins: 'Favorites',
  SideBarGroup.explorer: 'From Finder',
  SideBarGroup.clouds: 'Cloud',
  SideBarGroup.computer: 'Locations',
};

const macSide = KitSide(
  groups: _groups,
  pinTo: 'Add to Favorites',
  // Only said where that row is there.
  addFolder: '“$kMacAddFolder” under “Favorites”',
);

/// On a phone the lists of Browse stand for it. Nothing can be dragged there, so
/// a group without a place is not shown.
const macCompactSide = KitSide(
  groups: _groups,
  pinTo: 'Add to Favorites',
  emptyPins: false,
  addsFolders: true,
);

KitSideLook macSideLook(BuildContext context) => KitSideLook(
  line: MacStyle.of(context).accent,
  inset: const EdgeInsets.symmetric(horizontal: MacSizes.sidebarInset),
  label: (text, {required no}) => MacDropLabel.saying(
    text,
    glyph: no ? Glyph.warning : Glyph.pin,
    sentence: no,
  ),
  picture: macSidePicture,
);

/// Under the pointer while a row of the side bar or a place of the start page is
/// dragged.
Widget macSidePicture(KitPlace? place, String name) => MacDropLabel.saying(
  name,
  glyph: place == null ? Glyph.menu : macPlaceGlyph(place),
);

/// The menu of a place, with what moves it and its group at the end.
void showMacPlaceMenu(
  BuildContext context,
  WidgetRef ref,
  KitPlace place, {
  KitSide side = macSide,
  int? pane,
  required Offset at,
}) {
  final scope = CommandScope(context, ref, pane: pane, place: macPlace(place));
  unawaited(
    showMacMenuRows(
      context,
      [
        ...macMenuRows(scope, macMenuGroups(MacMenu.place)),
        // The start page has groups of its own.
        ...kitPlaceMoveRows(ref, side, place, withGroup: pane == null),
      ],
      at: at,
      title: place.label,
    ),
  );
}

/// The menu of the title of a section.
void showMacGroupMenu(
  BuildContext context,
  WidgetRef ref,
  SideBarGroup group, {
  KitSide side = macSide,
  required Offset at,
}) => unawaited(
  showMacMenuRows(
    context,
    kitGroupRows(ref, side, group),
    at: at,
    title: side.nameOf(group)!,
  ),
);

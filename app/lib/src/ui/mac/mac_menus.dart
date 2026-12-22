/// What is in the menus of the macOS Style layout, all of it made from the
/// shared commands.
library;

import 'package:flutter/widgets.dart';

import '../commands/app_commands.dart';
import '../commands/command_menus.dart';
import '../layout_kit/menu.dart';
import '../layout_kit/places.dart';
import 'mac_icons.dart';
import 'mac_menu.dart';

enum MacMenu {
  /// Right-click on one or more entries, or the menu key with a selection.
  item,

  /// Right-click on empty space in a folder.
  folder,

  /// Right-click on a row of the side bar or of the start page.
  place,
  tab,

  /// The (...) button.
  more,
}

/// Opens [menu] for [s] at a point of the screen, or [below] the place of a
/// button. Completes when it has closed.
///
/// [s] says what the menu is about, and keeps that whatever is selected while it
/// is open: `CommandScope(context, ref, pane: ..., clicked: ...)` for [MacMenu.item],
/// `background: true` for [MacMenu.folder], `place: macPlace(...)`, `clickedTab:`.
///
/// It does not select anything. The ring around a row that is not selected is
/// drawn by the view the row is in, until this completes.
Future<void> showMacMenu(
  BuildContext context,
  MacMenu menu,
  CommandScope s, {
  Offset at = Offset.zero,
  Rect? below,
}) => showMacMenuRows(
  context,
  macMenuRows(s, macMenuGroups(menu)),
  at: at,
  below: below,
);

/// What the commands call [place].
CommandPlace macPlace(KitPlace place) => CommandPlace(
  switch (place.kind) {
    KitPlaceKind.location => PlaceKind.location,
    KitPlaceKind.drive => PlaceKind.disk,
    KitPlaceKind.remote => PlaceKind.cloud,
    KitPlaceKind.favorite || KitPlaceKind.folder => PlaceKind.favorite,
  },
  place.remote,
  path: place.path,
);

/// Stand-in: the order of the shared menus, with what only this layout offers.
List<List<AppCommand>> macMenuGroups(MacMenu menu) => switch (menu) {
  MacMenu.item => [
    ...CommandMenus.item,
    [
      AppCommands.getInfo,
      AppCommands.rename,
      AppCommands.duplicate,
      AppCommands.share,
    ],
    [AppCommands.cut, AppCommands.copy, AppCommands.pasteInto],
    [AppCommands.delete],
  ],
  MacMenu.folder => [
    ...CommandMenus.folder,
    [AppCommands.moveHere, AppCommands.getInfo],
  ],
  MacMenu.place => CommandMenus.place,
  MacMenu.tab => CommandMenus.tab,
  MacMenu.more => [
    [AppCommands.newMenu, AppCommands.newTab, AppCommands.reopenTab],
    [AppCommands.view, AppCommands.sort, AppCommands.details],
    [AppCommands.goToFolder, AppCommands.up, AppCommands.refresh],
    [
      AppCommands.cut,
      AppCommands.copy,
      AppCommands.paste,
      AppCommands.moveHere,
      AppCommands.rename,
      AppCommands.duplicate,
      AppCommands.delete,
    ],
    [AppCommands.transfer, AppCommands.copyToOther, AppCommands.moveToOther],
    ...CommandMenus.overflow,
  ],
};

/// [groups] as rows, leaving out what does not apply. Most rows have no icon.
List<KitMenuEntry> macMenuRows(CommandScope s, List<List<AppCommand>> groups) =>
    [
      for (final (n, group) in menuGroups(s, groups).indexed) ...[
        if (n > 0) const KitMenuSeparator(),
        for (final c in group) _row(s, c),
      ],
    ];

final _withIcon = {
  AppCommands.viewIcons,
  AppCommands.viewFolders,
  AppCommands.viewColumns,
  AppCommands.viewOneLarge,
  AppCommands.share,
  AppCommands.delete,
};

KitMenuItem _row(CommandScope s, AppCommand c) {
  final glyph = _withIcon.contains(c) ? macCommandGlyph(c, s) : null;
  return KitMenuItem(
    label: _label(c, s),
    art: glyph == null ? null : MacIcon(glyph),
    shortcut: s.shortcutOf(c),
    blocked: c.blocked(s),
    tooltip: c.detail?.call(s),
    mark: c.mark,
    on: c.isOn?.call(s) ?? false,
    children: c.children == null ? null : () => macMenuRows(s, c.children!(s)),
    onSelected: () => c.call(s),
  );
}

/// It never goes to a trash without saying so: the dots are for the question.
String _label(AppCommand c, CommandScope s) =>
    c == AppCommands.delete ? 'Delete\u2026' : c.label(s);

/// What is in the menus of the Linux Style layout, all of it made from the
/// shared commands. The main menu is in `linux_main_menu.dart`.
library;

import 'package:flutter/widgets.dart';

import '../commands/app_commands.dart';
import '../commands/thumbnail_commands.dart';
import '../layout_kit/menu.dart';
import '../layout_kit/places.dart';
import 'linux_header.dart' show linuxFolderMenuPlace;
import 'linux_icons.dart';
import 'linux_main_menu.dart';
import 'linux_menu.dart';

enum LinuxMenu {
  /// Right-click on one or more entries, or the menu key with a selection.
  item,

  /// Right-click on empty space among the files.
  empty,

  /// Of the open folder: its button in the path field, and F10.
  folder,

  /// At the view button.
  view,

  /// At the button on top of the side bar.
  main,

  /// Right-click on a row of the side bar or on a card of All locations.
  place,
  tab,
}

/// Opens [menu] for [s] at a point of the screen, or [below] the place of a
/// button. Completes when it has closed.
///
/// [s] says what the menu is about, and keeps that whatever is selected while it
/// is open: `CommandScope(context, ref, pane: ..., clicked: ...)` for
/// [LinuxMenu.item], `background: true` for [LinuxMenu.empty] and
/// [LinuxMenu.folder], `place: linuxPlace(...)`, `clickedTab:`.
///
/// It does not select anything.
Future<void> showLinuxMenu(
  BuildContext context,
  LinuxMenu menu,
  CommandScope s, {
  Offset at = Offset.zero,
  Rect? below,
}) => showLinuxMenuRows(
  context,
  linuxMenuRows(s, linuxMenuGroups(menu)),
  strip: [
    if (menu == LinuxMenu.view)
      for (final c in [MoreCommands.iconsSmaller, MoreCommands.iconsLarger])
        if (c.applies(s)) _row(s, c, icon: true),
  ],
  at: at,
  below: below,
);

/// The menu of the open folder, at its button. For `linuxSpec`.
void showLinuxFolderMenu(CommandScope s) {
  final size = MediaQuery.sizeOf(s.context);
  showLinuxMenu(
    s.context,
    LinuxMenu.folder,
    CommandScope(s.context, s.ref, pane: s.pane, background: true),
    at: Offset(size.width / 2, size.height / 4),
    below: linuxFolderMenuPlace(),
  );
}

/// What the commands call [place].
CommandPlace linuxPlace(KitPlace place) => CommandPlace(
  switch (place.kind) {
    KitPlaceKind.location => PlaceKind.location,
    KitPlaceKind.drive => PlaceKind.disk,
    KitPlaceKind.remote => PlaceKind.cloud,
    KitPlaceKind.favorite || KitPlaceKind.folder => PlaceKind.favorite,
  },
  place.remote,
  path: place.path,
);

/// What a menu for every kind of entry has under "More".
final linuxMore = AppCommand(
  id: 'linuxMore',
  label: (_) => 'More',
  children: (_) => [
    [AppCommands.pin, AppCommands.setSyncSource, AppCommands.syncToHere],
    [
      AppCommands.reveal,
      AppCommands.copyPath,
      AppCommands.checksums,
      AppCommands.showThumbnail,
      AppCommands.thumbnails,
    ],
  ],
);

/// The groups of [menu] in order. What does not apply is left out later.
List<List<AppCommand>> linuxMenuGroups(LinuxMenu menu) => switch (menu) {
  LinuxMenu.item => [
    [
      AppCommands.open,
      AppCommands.openWith,
      AppCommands.openExternal,
      AppCommands.preview,
      AppCommands.showInFolder,
      AppCommands.openNewTab,
      AppCommands.openOtherPane,
    ],
    [
      AppCommands.cut,
      AppCommands.copy,
      AppCommands.moveTo,
      AppCommands.copyTo,
      AppCommands.moveToOther,
      AppCommands.copyToOther,
    ],
    [
      AppCommands.rename,
      AppCommands.pasteInto,
      AppCommands.duplicate,
      AppCommands.compress,
      AppCommands.extractHere,
      AppCommands.extractTo,
      AppCommands.listArchive,
    ],
    [
      AppCommands.share,
      AppCommands.publicLink,
      AppCommands.download,
      AppCommands.transfer,
      linuxMore,
    ],
    [AppCommands.delete],
    [AppCommands.getInfo],
  ],
  LinuxMenu.empty => [
    [AppCommands.newMenu, AppCommands.uploadFile],
    [AppCommands.paste, AppCommands.moveHere, AppCommands.selectAll],
    [AppCommands.transfer],
    [AppCommands.getInfo],
  ],
  LinuxMenu.folder => [
    [AppCommands.newMenu, AppCommands.uploadFile, AppCommands.uploadUrl],
    [
      AppCommands.refresh,
      AppCommands.pin,
      AppCommands.copyPath,
      AppCommands.up,
      AppCommands.editAddress,
      AppCommands.openNewTab,
    ],
    [
      AppCommands.paste,
      AppCommands.moveHere,
      AppCommands.selectAll,
      AppCommands.selectNone,
      AppCommands.invertSelection,
      MoreCommands.selectPattern,
    ],
    [
      AppCommands.transfer,
      AppCommands.sync,
      AppCommands.setSyncSource,
      AppCommands.syncToHere,
      AppCommands.compare,
      AppCommands.download,
    ],
    [
      AppCommands.folderSize,
      AppCommands.storageBreakdown,
      AppCommands.findDuplicates,
      AppCommands.emptyTrash,
    ],
    [AppCommands.getInfo],
  ],
  LinuxMenu.view => [
    MoreCommands.orders,
    [MoreCommands.hiddenItems],
    [MoreCommands.captions, MoreCommands.visibleColumns],
    [
      MoreCommands.foldersFirst,
      MoreCommands.foldersOpen,
      MoreCommands.fullDates,
      AppCommands.details,
      ThumbnailCommands.menu,
      AppCommands.viewGallery,
    ],
  ],
  LinuxMenu.main => linuxMainMenu,
  LinuxMenu.place => [
    [AppCommands.open, AppCommands.openNewTab, AppCommands.openOtherPane],
    [AppCommands.pasteInto, AppCommands.setSyncSource, AppCommands.syncToHere],
    [
      AppCommands.testRemote,
      AppCommands.editRemote,
      AppCommands.signInAgain,
      AppCommands.duplicateRemote,
    ],
    [AppCommands.mount, MoreCommands.unmount, AppCommands.serve],
    [AppCommands.thumbnails, AppCommands.copyPath],
    [AppCommands.pin, AppCommands.removeLocation, AppCommands.deleteRemote],
  ],
  LinuxMenu.tab => [
    [AppCommands.newTab, AppCommands.duplicateTab, AppCommands.reopenTab],
    [MoreCommands.moveTabLeft, MoreCommands.moveTabRight],
    [
      AppCommands.closeTab,
      AppCommands.closeOtherTabs,
      AppCommands.closeTabsRight,
    ],
  ],
};

/// [groups] as rows of text, leaving out what does not apply.
List<KitMenuEntry> linuxMenuRows(
  CommandScope s,
  List<List<AppCommand>> groups,
) => [
  for (final (n, group) in menuGroups(s, groups).indexed) ...[
    if (n > 0) const KitMenuSeparator(),
    for (final c in group) _row(s, c),
  ],
];

KitMenuItem _row(CommandScope s, AppCommand c, {bool icon = false}) =>
    KitMenuItem(
      label: _label(c, s),
      art: icon ? LinuxIcon.fit(linuxCommandGlyph(c, s)!) : null,
      shortcut: s.shortcutOf(c),
      blocked: c.blocked(s),
      tooltip: c.detail?.call(s),
      mark: c.mark,
      on: c.isOn?.call(s) ?? false,
      children: c.children == null
          ? null
          : () => linuxMenuRows(s, c.children!(s)),
      onSelected: () => c.call(s),
    );

/// It never goes to a trash without saying so: the dots are for the question.
String _label(AppCommand c, CommandScope s) =>
    c == AppCommands.delete ? 'Delete\u2026' : c.label(s);

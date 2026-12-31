/// What is in the menus of the Linux Style layout, all of it made from the
/// shared commands. The main menu is in `linux_main_menu.dart`.
library;

import '../../state/display_name.dart';
import 'package:flutter/widgets.dart';

import '../../state/device_form.dart';
import '../commands/app_commands.dart';
import '../commands/thumbnail_commands.dart';
import '../commands/touch_commands.dart';
import '../layout_kit/menu.dart';
import '../layout_kit/places.dart';
import 'linux_fit.dart';
import 'linux_header.dart' show LinuxHeader, linuxFolderMenuPlace, linuxTitle;
import 'linux_icons.dart';
import 'linux_main_menu.dart';
import 'linux_menu.dart';
import 'linux_properties.dart';
import 'linux_style.dart';
import 'linux_touch.dart';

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
  LinuxFit? form,
}) {
  _hold(s);
  return showLinuxMenuRows(
    context,
    linuxMenuRows(s, linuxMenuGroups(menu)),
    title: _titleOf(menu, s),
    form: form,
    strip: [
      if (menu == LinuxMenu.view)
        for (final c in [MoreCommands.iconsSmaller, MoreCommands.iconsLarger])
          if (c.applies(s)) _row(s, c, icon: true),
    ],
    at: at,
    below: below,
  );
}

/// What [menu] is about, for where it does not open at it.
String _titleOf(LinuxMenu menu, CommandScope s) => switch (menu) {
  LinuxMenu.item => linuxFilesTitle(s),
  LinuxMenu.empty || LinuxMenu.folder => linuxTitle(s.state),
  LinuxMenu.view => 'View',
  LinuxMenu.main => 'Airclone',
  LinuxMenu.place => switch (s.place!) {
    final p => p.path.isEmpty ? p.remote.name : p.path.split('/').last,
  },
  LinuxMenu.tab => s.tabs.tabs[s.tabIndex].label,
};

/// The files [s] is about: the name of one, or how many.
String linuxFilesTitle(CommandScope s) =>
    s.files.length == 1 ? s.files.single.name : '${s.files.length} items';

/// [s] reads what it is about when it is first asked, and a row of a submenu
/// can be the first to ask. By then something else may be selected.
void _hold(CommandScope s) => (s.groups, s.one, s.folder, s.other, s.tabIndex);

/// The menu of the open folder, at its button. For `linuxSpec`.
void showLinuxFolderMenu(CommandScope s) {
  final size = MediaQuery.sizeOf(s.context);
  showLinuxMenu(
    s.context,
    LinuxMenu.folder,
    CommandScope(s.context, s.ref, pane: s.pane, background: true),
    at: Offset(size.width / 2, size.height / 4),
    below: linuxFolderMenuPlace(),
    form: LinuxFit.of(size, s.ref.read(deviceFormProvider)),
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

bool _isFolder(CommandScope s) =>
    s.place == null && AppCommands.open.applies(s);

/// On top of the menu of one or more folders.
final linuxOpen = AppCommand(
  id: 'linuxOpen',
  label: (_) => 'Open',
  applies: _isFolder,
  children: (_) => [
    [AppCommands.open, AppCommands.openNewTab, AppCommands.openOtherPane],
  ],
);

/// On top of the menu of a file, with the key that does the same.
final linuxOpenFile = AppCommand(
  id: AppCommands.openItem.id,
  label: AppCommands.openItem.label,
  applies: (s) => s.oneFile != null,
  run: AppCommands.openItem.call,
);

/// The open folder in a tab of its own. The key of [AppCommands.openNewTab] is
/// about the selection, so it does not stand here.
final linuxOpenFolderInTab = AppCommand(
  id: 'linuxOpenFolderInTab',
  label: AppCommands.openNewTab.label,
  applies: (s) => s.background && s.folder != null,
  run: (s) => AppCommands.openNewTab.call(
    CommandScope(
      s.context,
      s.ref,
      pane: s.pane,
      place: CommandPlace(
        PlaceKind.favorite,
        s.folder!.remote,
        path: s.folder!.path,
      ),
    ),
  ),
);

/// Of what was clicked. [AppCommands.folderSize] is about the open folder.
final linuxFolderSize = AppCommand(
  id: 'linuxFolderSize',
  label: AppCommands.folderSize.label,
  applies: _isFolder,
  run: showLinuxFolderSize,
);

bool _byTouch(CommandScope s) =>
    LinuxFit.of(
      MediaQuery.sizeOf(s.context),
      s.ref.read(deviceFormProvider),
    ).input ==
    LinuxInput.touch;

/// Taps select from now on. Where a mouse is used every click does.
final linuxSelectItems = AppCommand(
  id: 'linuxSelectItems',
  label: (_) => 'Select items',
  applies: (s) =>
      s.remote != null && !s.state.search.inSubfolders && _byTouch(s),
  blocked: (s) =>
      s.state.visibleEntries.isEmpty ? 'There is nothing here to select' : null,
  run: (s) => s.ref.read(linuxSelectModeProvider(s.pane).notifier).begin(),
);

/// What a menu for every kind of entry has under "More".
final linuxMore = AppCommand(
  id: 'linuxMore',
  label: (_) => 'More',
  children: (_) => [
    [
      AppCommands.pin,
      AppCommands.setSyncSource,
      AppCommands.syncToHere,
      linuxFolderSize,
      AppCommands.calculateFolder,
    ],
    [
      AppCommands.reveal,
      AppCommands.openTerminal,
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
      linuxOpen,
      linuxOpenFile,
      AppCommands.openWith,
      AppCommands.openExternal,
      AppCommands.preview,
      AppCommands.showInFolder,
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
    [
      AppCommands.paste,
      AppCommands.undo,
      AppCommands.moveHere,
      linuxSelectItems,
      AppCommands.selectAll,
    ],
    [AppCommands.calculateFolderSizes],
    [AppCommands.transfer],
    [AppCommands.openTerminal],
    [AppCommands.getInfo],
  ],
  LinuxMenu.folder => [
    [AppCommands.newMenu, AppCommands.uploadFile, AppCommands.uploadUrl],
    [
      AppCommands.refresh,
      AppCommands.calculateFolderSizes,
      AppCommands.pin,
      AppCommands.copyPath,
      AppCommands.up,
      AppCommands.editAddress,
      linuxOpenFolderInTab,
      AppCommands.openTerminal,
    ],
    [
      AppCommands.paste,
      AppCommands.undo,
      AppCommands.moveHere,
      linuxSelectItems,
      AppCommands.selectAll,
      AppCommands.selectNone,
      AppCommands.invertSelection,
      MoreCommands.selectPattern,
    ],
    // Not Transfer: the rest of it is about a selection.
    [
      AppCommands.sync,
      AppCommands.setSyncSource,
      AppCommands.syncToHere,
      AppCommands.compare,
    ],
    [
      AppCommands.folderSize,
      AppCommands.calculateFolderSizes,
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
      AppCommands.splitOrientation,
      ThumbnailCommands.menu,
      AppCommands.viewGallery,
    ],
  ],
  LinuxMenu.main => linuxMainMenu,
  LinuxMenu.place => [
    [AppCommands.open, AppCommands.openNewTab, AppCommands.openOtherPane],
    [AppCommands.pasteInto, AppCommands.setSyncSource, AppCommands.syncToHere],
    [AppCommands.saveQuick, AppCommands.disconnectQuick],
    [
      AppCommands.testRemote,
      AppCommands.editRemote,
      AppCommands.signInAgain,
      AppCommands.duplicateRemote,
    ],
    [AppCommands.mount, MoreCommands.unmount, AppCommands.serve],
    [
      AppCommands.thumbnails,
      AppCommands.copyPath,
      AppCommands.openTerminal,
      AppCommands.emptyTrash,
    ],
    [AppCommands.pin, AppCommands.removeLocation, AppCommands.deleteRemote],
  ],
  LinuxMenu.tab => [
    [
      AppCommands.newTab,
      AppCommands.splitView,
      AppCommands.splitOrientation,
      AppCommands.duplicateTab,
      AppCommands.reopenTab,
    ],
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
    for (final c in group)
      if (_console(s, c) case final c?)
        _row(s, _byTouch(s) ? LinuxTouchCommands.of(c) : c),
  ],
];

/// [c], but of the two ways to have a console only one, so that the main menu
/// stays short: a new tab where the header has the button for the other, and one
/// named "Console" where it does not.
AppCommand? _console(CommandScope s, AppCommand c) {
  if (c != AppCommands.console && c != AppCommands.consoleTab) return c;
  final below = c == AppCommands.console;
  // There is no room for it below the files.
  if (_narrow(s)) return below ? null : TouchCommands.console;
  return LinuxHeader.hasConsole(s.context) == below ? null : c;
}

bool _narrow(CommandScope s) => LinuxFit.of(
  MediaQuery.sizeOf(s.context),
  s.ref.read(deviceFormProvider),
).isNarrow;

KitMenuItem _row(CommandScope s, AppCommand c, {bool icon = false}) =>
    KitMenuItem(
      label: _label(c, s),
      art: icon ? LinuxIcon.fit(linuxCommandGlyph(c, s)!) : null,
      // No key is about a place that was only clicked.
      shortcut: s.place == null ? s.shortcutOf(c) : null,
      blocked: c.blocked(s),
      tooltip: c.detail?.call(s),
      mark: c.mark,
      on: c.isOn?.call(s) ?? false,
      children: c.children == null
          ? null
          : () => linuxMenuRows(s, c.children!(s)),
      onSelected: () => c.call(s),
    );

String _label(AppCommand c, CommandScope s) {
  // The dots are for the question, which a trash does not need.
  if (c == AppCommands.delete) {
    return s.binName == null ? 'Delete\u2026' : c.label(s);
  }
  if (c == AppCommands.rename) return 'Rename\u2026';
  // Where to, since it is not always the open folder.
  if (c == AppCommands.paste || c == AppCommands.pasteInto) {
    final to = c == AppCommands.paste
        ? (s.remote == null
              ? null
              : (remote: s.remote!, path: s.state.openFolder))
        : s.folder;
    if (to == null) return c.label(s);
    return 'Paste into '
        '"${displayName(to.path.isEmpty ? to.remote.name : to.path.split('/').last)}"';
  }
  // rclone packs and unpacks here, whatever the files are on.
  if ((c == AppCommands.compress ||
          c == AppCommands.extractHere ||
          c == AppCommands.extractTo) &&
      !s.remote!.isLocal) {
    return '${c.label(s)} (downloads first)';
  }
  return c.label(s);
}

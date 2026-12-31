/// What is in the menus of the macOS Style layout, and in what order. All of it
/// is made from the shared commands.
library;

import '../../state/display_name.dart';
import 'package:flutter/widgets.dart';

import '../../state/arranged_layout.dart' show narrowViewsProvider;
import '../../state/browser_controller.dart' show ViewMode;
import '../../state/host_platform.dart';
import '../commands/app_commands.dart';
import '../commands/thumbnail_commands.dart';
import '../commands/touch_commands.dart';
import '../layout_kit/menu.dart';
import '../layout_kit/places.dart';
import '../../state/tree_state.dart' show leafOf;
import 'mac_compact_menus.dart' show macSettingsPage;
import 'mac_icons.dart';
import 'mac_info.dart';
import 'mac_menu.dart';
import 'mac_touch_form.dart';
import 'mac_touch_select.dart' show MacTouchCommands;

enum MacMenu {
  /// Right-click on one or more entries, or the menu key with a selection.
  item,

  /// Right-click on empty space in a folder.
  folder,

  /// Right-click on a row of the side bar or of the start page.
  place,
  tab,

  /// The (...) button: a menu bar in one menu.
  more,

  /// How the files are shown, for a button of its own. Also part of [more].
  view,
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
}) {
  // A scope works these out when it is first asked. Now, and not when something
  // else may be selected or another tab be in front.
  (s.other, s.groups, s.one, s.folder, s.tabIndex);
  return showMacMenuRows(
    context,
    macMenuRows(s, macMenuGroups(menu)),
    at: at,
    below: below,
    title: _titleOf(menu, s),
  );
}

String _titleOf(MacMenu menu, CommandScope s) => switch (menu) {
  MacMenu.item => switch (s.files) {
    [final one] => one.name,
    final many => '${many.length} items',
  },
  MacMenu.place when s.place!.path.isNotEmpty => leafOf(s.place!.path),
  MacMenu.place => s.place!.remote.name,
  MacMenu.tab => s.tabs.tabs[s.tabIndex].label,
  MacMenu.folder || MacMenu.view when s.remote != null =>
    s.state.openFolder.isEmpty ? s.remote!.name : leafOf(s.state.openFolder),
  _ => 'More',
};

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

AppCommand _submenu(
  String id,
  String label,
  List<List<AppCommand>> groups, {
  bool Function(CommandScope s)? applies,
}) => AppCommand(
  id: 'mac.$id',
  label: (_) => label,
  applies: applies ?? (s) => menuGroups(s, groups).isNotEmpty,
  children: (_) => groups,
);

/// The shared one is about the open folder, and has nothing to say without one.
final _placeInfo = AppCommand(
  id: 'mac.placeInfo',
  label: (_) => 'Get Info',
  applies: (s) => s.place != null,
  run: showMacInfo,
);

final _iconSizes = _submenu('iconSize', 'Icon Size', [
  [
    for (final v in AppCommands.views)
      if (v.id.startsWith('view.icons')) v,
  ],
], applies: (s) => s.state.viewMode == ViewMode.grid);

final _fourViews = [
  AppCommands.viewIcons,
  AppCommands.viewFolders,
  AppCommands.viewColumns,
  AppCommands.viewOneLarge,
];

/// Those of other layouts are left out because they do not apply.
final _otherViews = [
  for (final v in AppCommands.views)
    if (!_fourViews.contains(v) && !v.id.startsWith('view.icons')) v,
];

final _view = [
  _fourViews,
  [..._otherViews, _iconSizes],
  [AppCommands.sort],
  [AppCommands.navPane, AppCommands.previewPane, AppCommands.details],
  [AppCommands.pathBar, AppCommands.statusBar, MoreCommands.hiddenItems],
  [
    AppCommands.splitView,
    AppCommands.splitOrientation,
    AppCommands.console,
    AppCommands.showTransfers,
    AppCommands.transfersPanel,
  ],
  [AppCommands.thumbnails, ThumbnailCommands.never],
];

final _more = [
  [
    _submenu('app', 'Airclone', [
      [AppCommands.settings],
      [
        AppCommands.savedTasks,
        AppCommands.backupWizard,
        AppCommands.bandwidth,
        AppCommands.mount,
        AppCommands.serve,
        AppCommands.networkStream,
        AppCommands.consoleTab,
      ],
      [AppCommands.emptyTrash],
    ]),
    _submenu('file', 'File', [
      [
        AppCommands.newFolder,
        AppCommands.newTab,
        AppCommands.openItem,
        AppCommands.openWith,
        AppCommands.openExternal,
        AppCommands.openNewTab,
        AppCommands.openTerminalHere,
        AppCommands.closeTab,
      ],
      [
        AppCommands.getInfo,
        AppCommands.rename,
        AppCommands.compress,
        AppCommands.extractHere,
        AppCommands.extractTo,
        AppCommands.duplicate,
        AppCommands.preview,
      ],
      [
        AppCommands.share,
        AppCommands.uploadFile,
        AppCommands.uploadUrl,
        AppCommands.download,
        AppCommands.transfer,
        AppCommands.pin,
      ],
      [AppCommands.delete, AppCommands.deleteForGood],
      [
        AppCommands.folderSize,
        AppCommands.calculateFolderSizes,
        AppCommands.storageBreakdown,
        AppCommands.findDuplicates,
      ],
      [AppCommands.search, AppCommands.searchSubfolders],
    ]),
    _submenu('edit', 'Edit', [
      [
        AppCommands.cut,
        AppCommands.copy,
        AppCommands.paste,
        AppCommands.undo,
        AppCommands.moveHere,
      ],
      [
        AppCommands.selectAll,
        AppCommands.selectNone,
        AppCommands.invertSelection,
      ],
      [AppCommands.copyPath],
    ]),
    _submenu('view', 'View', _view),
    _submenu('go', 'Go', [
      [AppCommands.back, AppCommands.forward, AppCommands.up],
      [AppCommands.showInFolder],
      [AppCommands.goToFolder, AppCommands.refresh],
      [
        AppCommands.addRemote,
        AppCommands.quickConnect,
        AppCommands.importRemotes,
        AppCommands.encryptRemote,
        AppCommands.addLocation,
      ],
    ]),
    _submenu('window', 'Window', [
      [AppCommands.previousTab, AppCommands.nextTab],
      [
        AppCommands.duplicateTab,
        AppCommands.reopenTab,
        AppCommands.closeOtherTabs,
        AppCommands.closeTabsRight,
      ],
      [
        AppCommands.copyToOther,
        AppCommands.moveToOther,
        AppCommands.openOtherPane,
      ],
      [AppCommands.nextRegion, AppCommands.previousRegion],
    ]),
    _submenu('help', 'Help', [
      [AppCommands.palette, AppCommands.keyboardHelp],
    ]),
  ],
];

final _item = [
  [
    AppCommands.showInFolder,
    AppCommands.openItem,
    AppCommands.openNewTab,
    AppCommands.openOtherPane,
    AppCommands.openWith,
    AppCommands.openExternal,
  ],
  [AppCommands.delete],
  [
    AppCommands.getInfo,
    AppCommands.rename,
    AppCommands.compress,
    AppCommands.duplicate,
    AppCommands.preview,
  ],
  [
    AppCommands.copy,
    AppCommands.pasteInto,
    AppCommands.share,
    AppCommands.calculateFolder,
  ],
  [
    _submenu('itemMore', 'More', [
      [AppCommands.cut, AppCommands.transfer, AppCommands.download],
      [AppCommands.copyToOther, AppCommands.moveToOther],
      [AppCommands.extractHere, AppCommands.extractTo, AppCommands.listArchive],
      [
        AppCommands.pin,
        AppCommands.reveal,
        AppCommands.openTerminal,
        AppCommands.copyPath,
        AppCommands.publicLink,
        AppCommands.checksums,
        AppCommands.showThumbnail,
        AppCommands.properties,
      ],
    ]),
  ],
];

final _folder = [
  [AppCommands.newFolder],
  [AppCommands.getInfo],
  [
    AppCommands.paste,
    AppCommands.moveHere,
    AppCommands.undo,
    AppCommands.calculateFolderSizes,
  ],
  [_submenu('folderView', 'View', _view), AppCommands.sort],
  [
    _submenu('folderMore', 'More', [
      [AppCommands.newMenu, AppCommands.transfer],
      [AppCommands.pin, AppCommands.copyPath, AppCommands.properties],
      [AppCommands.openTerminal],
      [AppCommands.refresh],
    ]),
  ],
];

final _place = [
  [AppCommands.open, AppCommands.openNewTab, AppCommands.openOtherPane],
  [AppCommands.pasteInto],
  [AppCommands.pin, AppCommands.removeLocation],
  [_placeInfo],
  [AppCommands.saveQuick, AppCommands.disconnectQuick],
  [
    AppCommands.testRemote,
    AppCommands.editRemote,
    AppCommands.signInAgain,
    AppCommands.duplicateRemote,
  ],
  [AppCommands.mount, AppCommands.serve],
  [
    _submenu('placeMore', 'More', [
      [AppCommands.setSyncSource, AppCommands.syncToHere],
      [AppCommands.thumbnails],
      [AppCommands.copyPath, AppCommands.openTerminal],
    ]),
  ],
  [AppCommands.deleteRemote],
];

final _tab = [
  [
    AppCommands.closeTab,
    AppCommands.closeOtherTabs,
    AppCommands.closeTabsRight,
  ],
  [
    AppCommands.newTab,
    AppCommands.splitView,
    AppCommands.splitOrientation,
    AppCommands.duplicateTab,
    AppCommands.reopenTab,
  ],
];

/// The order of [menu]. What the original has comes first, and what only the app
/// can do is at the end under "More".
List<List<AppCommand>> macMenuGroups(MacMenu menu) => switch (menu) {
  MacMenu.item => _item,
  MacMenu.folder => _folder,
  MacMenu.place => _place,
  MacMenu.tab => _tab,
  MacMenu.more => _more,
  MacMenu.view => _view,
};

/// [groups] as rows, leaving out what does not apply. Most rows have no icon.
List<KitMenuEntry> macMenuRows(CommandScope s, List<List<AppCommand>> groups) {
  final touch = macIsTouch(s.ref);
  final compact = macIsCompact(s.ref);
  final narrow = s.ref.read(narrowViewsProvider);
  return [
    for (final (n, group) in menuGroups(s, [
      for (final group in groups)
        [
          for (final c in group)
            // Without a bin the row above says the same.
            if ((c != AppCommands.deleteForGood || s.binName != null) &&
                !(compact && !_fitsCompact(c)) &&
                !(narrow && _wideViews.contains(c)))
              compact && c == AppCommands.settings
                  ? macSettingsPage
                  : compact && c == AppCommands.consoleTab
                  ? TouchCommands.console
                  : touch
                  ? MacTouchCommands.of(c)
                  : c,
        ],
    ]).indexed) ...[
      if (n > 0) const KitMenuSeparator(),
      for (final c in group) _row(s, c, touch: touch, compact: compact),
    ],
  ];
}

/// What one narrow column has no room for.
bool _fitsCompact(AppCommand c) => !_wideOnly.contains(c);

final _wideOnly = {
  AppCommands.navPane,
  AppCommands.previewPane,
  AppCommands.details,
  AppCommands.properties,
  AppCommands.pathBar,
  AppCommands.statusBar,
  AppCommands.transfersPanel,
  AppCommands.console,
  AppCommands.nextRegion,
  AppCommands.previousRegion,
};
final _wideViews = {AppCommands.viewColumns, AppCommands.viewOneLarge};

final _withIcon = {..._fourViews, AppCommands.share, AppCommands.delete};

/// They say "Show" or "Hide", so they need no tick.
final _shownOrHidden = {
  AppCommands.navPane: 'Sidebar',
  AppCommands.previewPane: 'Preview',
  AppCommands.details: 'Details Pane',
  AppCommands.pathBar: 'Path Bar',
  AppCommands.statusBar: 'Status Bar',
  AppCommands.transfersPanel: 'Transfers List',
};

KitMenuItem _row(
  CommandScope s,
  AppCommand c, {
  required bool touch,
  required bool compact,
}) {
  final glyph = touch && compact || _withIcon.contains(c)
      ? macCommandGlyph(c, s)
      : null;
  final said = _shownOrHidden.containsKey(c);
  return KitMenuItem(
    label: macCommandLabel(c, s),
    art: glyph == null ? null : MacIcon(glyph),
    // Most who use fingers have no keys.
    shortcut: touch ? null : s.shortcutOf(c),
    blocked: c.blocked(s),
    tooltip: c.detail?.call(s),
    // A tick also where it is one of several, as there.
    mark: said || c.mark == null ? null : CommandMark.check,
    on: !said && (c.isOn?.call(s) ?? false),
    children: c.children == null ? null : () => macMenuRows(s, c.children!(s)),
    onSelected: () => c.call(s),
  );
}

/// The words of this layout for [c], as its menus have them. With the name of
/// the one entry it is about, or how many there are, where that helps.
String macCommandLabel(AppCommand c, CommandScope s) {
  if (_shownOrHidden[c] case final part?) {
    return '${c.isOn!(s) ? 'Hide' : 'Show'} $part';
  }
  // By their ids: under fingers they are commands of their own.
  final copies = c.id == AppCommands.copy.id;
  if (copies || c.id == AppCommands.compress.id) {
    final verb = copies ? 'Copy' : 'Compress';
    final what = switch (s.files.length) {
      0 => '',
      1 => ' "${displayName(_short(s.files.single.name))}"',
      final n => ' $n Items',
    };
    return '$verb$what${copies ? '' : '\u2026'}';
  }
  if (c == AppCommands.pin) {
    return macCommandGlyph(c, s) == Glyph.unpin
        ? 'Remove from Favorites'
        : 'Add to Favorites';
  }
  if (c == AppCommands.openNewTab) {
    return s.folders.length > 1 ? 'Open in New Tabs' : 'Open in New Tab';
  }
  if (c == TouchCommands.console) return c.label(s);
  if (c == AppCommands.sort) return 'Sort By';
  if (c == MoreCommands.hiddenItems) {
    return c.label(s).replaceFirst('hidden files', 'Hidden Files');
  }
  if (c == AppCommands.delete && s.binName != null) return c.label(s);
  return _labels[c.id] ?? c.label(s);
}

String _short(String name) {
  final all = name.characters;
  return all.length <= 32 ? name : '${all.take(18)}\u2026${all.takeLast(12)}';
}

/// By command id: only where the shared words are others.
final _labels = {
  // Where there is a bin it says "Move to Trash". The dots are for the question.
  'delete': 'Delete\u2026',
  'deleteForGood': 'Delete Immediately\u2026',
  'newFolder': 'New Folder',
  'newTab': 'New Tab',
  'showTransfers': 'Show Transfers',
  'uploadFile': 'Upload File\u2026',
  'uploadUrl': 'Upload from URL\u2026',
  'addRemote': 'Add Remote\u2026',
  'quickConnect': 'Quick Connect\u2026',
  'saveQuick': 'Save This Connection\u2026',
  'importRemotes': 'Import Remotes\u2026',
  'encryptRemote': 'Encrypt a Remote\u2026',
  'addLocation': 'Add Folder to Sidebar\u2026',
  'moveHere': 'Move Items Here',
  'preview': 'Quick Look',
  'getInfo': 'Get Info',
  'properties': 'Show in Details Pane',
  'share': 'Share\u2026',
  'openWith': 'Open with Default App',
  'openExternal': 'Open with Another App\u2026',
  'openOtherPane': 'Open on the Other Side',
  'showInFolder': 'Show in Enclosing Folder',
  'reveal': HostPlatform.isWindows
      ? 'Show in File Explorer'
      : 'Show in File Manager',
  'copyPath': 'Copy as Pathname',
  'publicLink': 'Get Public Link',
  'showThumbnail': 'Show Thumbnail',
  'selectAll': 'Select All',
  'selectNone': 'Deselect All',
  'invertSelection': 'Invert Selection',
  'up': 'Enclosing Folder',
  'goToFolder': 'Go to Folder\u2026',
  'search': 'Find',
  'searchSubfolders': 'Find in Subfolders',
  'nextRegion': 'Next Part of the Window',
  'previousRegion': 'Previous Part of the Window',
  'testRemote': 'Test Connection',
  'editRemote': 'Edit Connection\u2026',
  'signInAgain': 'Sign In Again\u2026',
  'duplicateRemote': 'Duplicate Remote\u2026',
  'deleteRemote': 'Delete Remote\u2026',
  'removeLocation': 'Remove from Sidebar',
  'sortModified': 'Date Modified',
  'view.grid': 'as Icons',
  'view.folders': 'as List',
  'view.columnView': 'as Columns',
  'view.gallery': 'as Gallery',
  'view.media': 'Photos by Date',
  'copyToOther': 'Copy to the Other Side',
  'moveToOther': 'Move to the Other Side',
  'extractHere': 'Extract Here',
  'extractTo': 'Extract to\u2026',
  'listArchive': 'List Contents\u2026',
  'folderSize': 'Folder Size\u2026',
  'storageBreakdown': 'Storage Breakdown\u2026',
  'findDuplicates': 'Find Duplicate Files\u2026',
  'emptyTrash': 'Empty Trash\u2026',
  'networkStream': 'Open Network Stream\u2026',
  'consoleTab': 'Console in New Tab',
  'mount': 'Mount as Drive\u2026',
  'serve': 'Serve on Network\u2026',
  'savedTasks': 'Saved Tasks\u2026',
  'backupWizard': 'Back Up a Folder\u2026',
  'bandwidth': 'Bandwidth Schedule\u2026',
  'palette': 'Command Palette\u2026',
  'keyboardHelp': 'Keyboard Shortcuts',
  'settings': 'Settings\u2026',
  'nextTab': 'Show Next Tab',
  'previousTab': 'Show Previous Tab',
  'duplicateTab': 'Duplicate Tab',
  'closeTab': 'Close Tab',
  'closeOtherTabs': 'Close Other Tabs',
  'closeTabsRight': 'Close Tabs to the Right',
  'reopenTab': 'Reopen Closed Tab',
};

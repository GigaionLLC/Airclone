/// The commands of a window as rows of the command palette.
library;

import 'package:flutter/material.dart' show Icons;

import '../command_palette.dart';
import 'app_commands.dart';

/// The menus whose name a row needs to be understood by itself: "Sort: Name".
final _menus = [
  AppCommands.newMenu,
  AppCommands.sort,
  AppCommands.groupBy,
  AppCommands.view,
  AppCommands.show,
  AppCommands.thumbnails,
  AppCommands.splitOrientation,
];

/// What two sides are called elsewhere.
const kSplitAlsoCalled =
    'dual two panes sides commander split view second pane';

/// Words people also look for. Not "remove" for Delete: it has "move" in it, and
/// Enter runs the first row.
const _alsoCalled = {
  'splitView': kSplitAlsoCalled,
  'splitOrientation': 'split sides panes layout adaptive side by side stacked',
  'details': 'inspector info',
  'navPane': 'sidebar',
  'findDuplicates': 'dedupe redundant',
  'settings': 'preferences options layout look theme',
  'keyboardHelp': 'keys help cheat sheet',
  'console': 'terminal command line shell rclone',
  'consoleTab': 'terminal command line shell rclone',
  'openTerminal': 'command prompt powershell shell console',
  'openTerminalHere': 'command prompt powershell shell console',
  'searchSubfolders': 'find recursive',
  'delete': 'erase trash recycle bin',
  'deleteForGood': 'erase immediately forever',
  'pin': 'favorite bookmark',
  'mount': 'drive letter winfsp vfs',
  'serve': 'http webdav share lan',
  'savedTasks': 'schedule jobs',
};

/// Everything that can be done now, with the words and keys of the menus. For
/// the layouts that take their menus and keys from the commands.
List<PaletteAction> paletteCommands(CommandScope s) {
  final said = <String>{};
  PaletteAction? row(CommandScope s, AppCommand c, [String? menu]) {
    if (c.run == null || !c.isIn(s.spec) || !c.applies(s)) return null;
    if (c.blocked(s) != null) return null;
    final label = menu == null ? c.label(s) : '$menu: ${c.label(s)}';
    // Two commands of one name do the same here.
    if (!said.add(label)) return null;
    return PaletteAction(
      label: label,
      icon: c.icon?.call(s) ?? Icons.chevron_right,
      glyph: c.glyph,
      hint: s.shortcutOf(c),
      keywords: _alsoCalled[c.id] ?? '',
      run: () => c.call(s),
    );
  }

  final inMenu = {
    for (final m in _menus)
      if (m.applies(s))
        for (final g in m.children!(s))
          for (final c in g) c: m,
  };
  // Each opens a list of places, and the palette has those too.
  AppCommand? pick(AppCommand to) => to.applies(s) && to.blocked(s) == null
      ? to.children!(s).firstOrNull?.firstOrNull
      : null;
  final remote = s.remote;
  final open = remote == null || remote.isLocal || s.place != null
      ? null
      : CommandScope(
          s.context,
          s.ref,
          place: CommandPlace(PlaceKind.cloud, remote),
        );
  return [
    for (final c in AppCommands.all)
      // The palette itself, and what the rows beside it say better.
      if (c != AppCommands.palette &&
          c != AppCommands.openItem &&
          c != AppCommands.pasteInto)
        ?row(s, c, inMenu[c]?.label(s)),
    for (final (to, name) in [
      (AppCommands.copyTo, 'Copy to'),
      (AppCommands.moveTo, 'Move to'),
    ])
      if (pick(to) case final c?) ?row(s, c, name),
    if (open != null)
      for (final c in [
        AppCommands.saveQuick,
        AppCommands.disconnectQuick,
        AppCommands.testRemote,
        AppCommands.editRemote,
        AppCommands.signInAgain,
      ])
        ?row(open, c, remote!.name),
  ];
}

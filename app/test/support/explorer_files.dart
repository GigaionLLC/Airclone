/// The whole app in the Windows Style layout over files that can change, for the
/// tests that look for ways to hit the wrong one.
library;

import 'package:airclone/src/state/explorer_view.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/explorer/explorer_file_area.dart';
import 'package:airclone/src/ui/explorer/explorer_file_area_tile.dart';
import 'package:airclone/src/ui/home_screen.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'mac_files.dart' show FilesClient;
import 'shell_harness.dart';

const kExplorerPrefs = <String, Object>{
  'show_experimental_layouts': true,
  'layout_desktop': 'explorer',
  'layout_tablet': 'explorer',
};

/// The views whose items the file area lays out itself.
final kFlatViews = [
  for (final v in ExplorerView.values)
    if (v.isFlat) v,
];

Future<Shell> pumpExplorerFiles(
  WidgetTester t, {
  ShellClient? client,
  Size size = const Size(1280, 800),
  bool dual = false,
  List<Override> overrides = const [],
}) => pumpShell(
  t,
  skin: Skin.windows,
  size: size,
  dual: dual,
  prefs: kExplorerPrefs,
  client: client ?? FilesClient(),
  overrides: overrides,
);

/// The same tree on both remotes: [kDrive] in the first tab, [kBox] in the
/// second, and the first in front.
Future<Shell> pumpExplorerTabs(WidgetTester t, ExplorerView view) async {
  final shell = await pumpExplorerFiles(t);
  await shell.show(view);
  shell.container.read(windowTabsProvider.notifier).openNew(remote: kBox);
  await t.pumpAndSettle();
  await shell.show(view);
  await shell.tab(0);
  expect(shell.state(0).remote, kDrive);
  return shell;
}

extension ExplorerFilesRig on Shell {
  Future<void> show(ExplorerView view, {int pane = 0}) async {
    container.read(explorerViewProvider.notifier).choose(pane, view);
    await tester.pumpAndSettle();
  }

  void select(int index) {
    final tabs = container.read(windowTabsProvider);
    container.read(windowTabsProvider.notifier).select(tabs.tabs[index].id);
  }

  Future<void> tab(int index) async {
    select(index);
    await tester.pumpAndSettle();
  }

  /// The paths that are selected.
  Set<String> picked([int pane = 0]) {
    final s = state(pane);
    if (s.search.inSubfolders) return {?s.search.selectedPath};
    return s.viewMode.byPath ? s.tree.selected : s.selected;
  }

  /// What a command would act on now.
  CommandScope get scope {
    final home = tester.element(find.byType(HomeScreen));
    return CommandScope(home, home as WidgetRef);
  }

  Finder item(String name, {int pane = 0}) => find.descendant(
    of: find.byWidgetPredicate((w) => w is ExplorerFileArea && w.pane == pane),
    matching: find.byWidgetPredicate(
      (w) => w is ExplorerFileItem && w.file.name == name,
    ),
  );

  /// On the picture or the name of an item, in any view.
  Offset on(String name, {int pane = 0}) {
    final r = tester.getRect(item(name, pane: pane));
    return onItem(r);
  }

  static Offset onItem(Rect r) => r.height > 80
      ? Offset(r.center.dx, r.top + 24)
      : Offset(r.left + 40, r.center.dy);

  Future<void> press(
    LogicalKeyboardKey key, {
    bool ctrl = false,
    bool shift = false,
  }) async {
    if (ctrl) await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(key);
    if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    if (ctrl) await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
  }

  /// What was asked to go, with its remote.
  List<String> get gone => [
    for (final (m, p) in client.calls)
      if (m == 'operations/deletefile' || m == 'operations/purge')
        '${p['fs']}${p['remote']}',
  ];

  /// What was renamed or moved, from and to.
  List<String> get renamed => [
    for (final p in client.sent('operations/movefile'))
      '${p['srcFs']}${p['srcRemote']} > ${p['dstFs']}${p['dstRemote']}',
  ];
}

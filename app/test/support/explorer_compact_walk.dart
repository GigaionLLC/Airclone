/// The part of `explorer_sizes.dart` for the compact form, where every menu is
/// a sheet.
library;

import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/commands/thumbnail_commands.dart';
import 'package:airclone/src/ui/commands/command_menus.dart';
import 'package:airclone/src/ui/explorer/explorer_compact_bars.dart';
import 'package:airclone/src/ui/explorer/explorer_compact_sheet.dart';
import 'package:airclone/src/ui/explorer/explorer_compact_tabs.dart';
import 'package:airclone/src/ui/explorer/explorer_compact_transfers.dart';
import 'package:airclone/src/ui/explorer/explorer_form.dart';
import 'package:airclone/src/ui/home_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'explorer_names.dart';
import 'shell_harness.dart';

/// Not in any sheet of this form, and why.
final _elsewhere = {
  // On a remote that is what Open does.
  AppCommands.preview: null,
  // The button beside the folder's name.
  AppCommands.navPane: 'nav-button',
  // It has a tab of its own here, under this name.
  AppCommands.consoleTab: null,
  // Properties opens them.
  AppCommands.details: null,
  // The button in the bar.
  AppCommands.transfersPanel: 'compact transfers',
  // There is no room for two panes; a tab that has two can be undone.
  AppCommands.splitView: null,
  AppCommands.openOtherPane: null,
  // Its commands are in the sheets themselves.
  AppCommands.transfer: null,
  AppCommands.show: null,
  AppCommands.thumbnails: null,
  // In Settings.
  ThumbnailCommands.never: null,
  // Only for a mouse and a keyboard.
  AppCommands.viewTree: null,
  AppCommands.keyboardHelp: null,
};

/// Opens every sheet, with a file selected and without: each fits, and between
/// them and the bars they hold every command. Leaves nothing selected.
Future<void> walkExplorerCompact(
  WidgetTester t,
  Shell shell,
  Future<void> Function(String what) settle,
) async {
  final home = t.state<ConsumerState<HomeScreen>>(find.byType(HomeScreen));
  final fit = ExplorerFormScope.read(
    t.element(find.byType(ExplorerCompactTopBar)),
  );
  final semantics = t.ensureSemantics();
  Future<void> expectTargets(String what) async {
    if (!fit.touch) return;
    await expectLater(
      t,
      meetsGuideline(androidTapTargetGuideline),
      reason: what,
    );
  }

  final reached = <String>{};
  Finder button(String id) => find.byKey(ValueKey('compact $id'));

  Future<void> close(Finder what) async {
    await t.binding.handlePopRoute();
    await settle('closed');
    expect(what, findsNothing);
  }

  Future<void> open(String id, String what) async {
    expect(button(id).hitTestable(), findsOneWidget, reason: id);
    await t.tap(button(id));
    await settle(what);
    final sheet = find.byType(ExplorerCompactMenu);
    expect(sheet, findsOneWidget, reason: what);
    await expectTargets(what);
    final menu = t.widget<ExplorerCompactMenu>(sheet);
    final rows = menu.rows().whereType<ExplorerMenuItem>();
    reached
      ..addAll(rows.map((r) => r.label))
      ..addAll((menu.strip?.call() ?? const []).map((r) => r.label));
    await t.scrollUntilVisible(
      find.byWidgetPredicate(
        (w) => w is ExplorerCompactMenuRow && w.item.label == rows.last.label,
      ),
      200,
      scrollable: find
          .descendant(of: sheet, matching: find.byType(Scrollable))
          .first,
    );
    await close(sheet);
  }

  void expectReached(CommandScope s, List<List<AppCommand>> groups) {
    for (final c in menuGroups(s, groups).expand((g) => g)) {
      if (_elsewhere.containsKey(c)) {
        if (_elsewhere[c] case final key?) {
          expect(find.byKey(ValueKey(key)), findsOneWidget, reason: c.id);
        }
        continue;
      }
      expect(reached, contains(c.label(s)), reason: '${c.id} is nowhere');
    }
  }

  await expectTargets('selection');
  await open('copyTo', 'copy to');
  await open('moveTo', 'move to');
  await open('more', 'more about a file');
  reached.addAll(['Share', 'Delete', 'Copy to…', 'Move to…']);
  expect(button('share'), findsOneWidget);
  expect(button('delete'), findsOneWidget);
  expectReached(CommandScope(home.context, home.ref), [
    ...CommandMenus.itemStrip,
    ...CommandMenus.item,
    ...AppCommands.transfer.children!(CommandScope(home.context, home.ref)),
  ]);

  shell.pane(0).clearSelection();
  await settle('nothing selected');
  reached.clear();
  await open('new', 'new');
  await open('sort', 'sort');
  await open('view', 'view');
  await open('more', 'more');
  final s = CommandScope(home.context, home.ref);
  // For something selected, as checked above.
  const forFiles = {
    'cut',
    'copy',
    'rename',
    'share',
    'delete',
    'selectNone',
    'invertSelection',
    'copyTo',
    'moveTo',
  };
  expectReached(s, [
    for (final group in [
      ...CommandMenus.bar,
      ...CommandMenus.overflow,
      ...CommandMenus.folder,
      ...AppCommands.newMenu.children!(s),
      ...AppCommands.sort.children!(s),
      ...AppCommands.view.children!(s),
      ...AppCommands.thumbnails.children!(s),
      ...AppCommands.transfer.children!(s),
    ])
      [
        for (final c in group)
          if (!forFiles.contains(c.id) &&
              c != AppCommands.newMenu &&
              c != AppCommands.sort &&
              c != AppCommands.view)
            c,
      ],
  ]);

  await t.tap(find.byKey(const ValueKey('title')));
  await settle('way');
  await expectTargets('way');
  await close(find.byType(ExplorerCompactMenu));

  await t.tap(find.byKey(const ValueKey('tabs-button')));
  await settle('tabs');
  await expectTargets('tabs');
  await close(find.byType(ExplorerCompactTabs));

  await t.tap(button('transfers'));
  await settle('transfers');
  await expectTargets('transfers');
  await close(find.byType(ExplorerCompactTransfers));

  await t.tap(find.byTooltip('Search work'));
  await settle('search');
  await t.enterText(find.byType(TextField), 'notes');
  await settle('searched');
  await expectTargets('search');
  shell.pane(0).setSearchScope(SearchScope.subfolders);
  await settle('subfolders');
  shell.pane(0).closeSearch();
  await settle('search closed');

  shell.pane(0).setViewMode(ViewMode.grid);
  await settle('icons');
  shell.pane(0).setViewMode(ViewMode.list);
  await settle('details again');
  semantics.dispose();
}

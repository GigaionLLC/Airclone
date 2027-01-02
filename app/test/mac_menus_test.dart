/// The menus of the macOS Style layout: what is in them, in which order, and
/// that a menu keeps to what it was opened for.
library;

import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/build_flavor.dart';
import 'package:airclone/src/state/clipboard_controller.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/commands/entry_target.dart';
import 'package:airclone/src/ui/layout_kit/menu.dart';
import 'package:airclone/src/ui/mac/mac_info.dart';
import 'package:airclone/src/ui/mac/mac_menus.dart';
import 'package:airclone/src/ui/mac/mac_quick_look.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/mac_rig.dart';
import 'support/shell_harness.dart';

/// The rows as text, `-` between groups and submenus as `Name >`.
List<String> _rows(CommandScope s, MacMenu menu) =>
    _text(macMenuRows(s, macMenuGroups(menu)));

List<String> _text(List<KitMenuEntry> rows) => [
  for (final r in rows)
    switch (r) {
      KitMenuSeparator() => '-',
      KitMenuItem(:final label, :final children) =>
        children == null ? label : '$label >',
    },
];

List<String> _under(CommandScope s, MacMenu menu, String label) => _text(
  macMenuRows(
    s,
    macMenuGroups(menu),
  ).whereType<KitMenuItem>().firstWhere((r) => r.label == label).children!(),
);

EntryLoc _entry(Shell shell, String name) {
  final s = shell.state(0);
  return EntryLoc(
    parentPath: '',
    file: s.entries.firstWhere((f) => f.name == name),
    siblings: s.entries,
    visibleSiblings: s.visibleEntries,
  );
}

void main() {
  testWidgets('a file, a folder and several items', (t) async {
    final shell = await pumpMac(t);
    shell.client.features = {'PublicLink': true};
    CommandScope on(String name) => shell.scope(clicked: _entry(shell, name));

    expect(_rows(on('alpha.txt'), MacMenu.item), [
      'Open',
      'Open with Another App\u2026',
      '-',
      'Delete\u2026',
      '-',
      'Get Info',
      'Rename',
      if (subprocessAllowedHere) 'Compress "alpha.txt"\u2026',
      'Duplicate',
      'Quick Look',
      '-',
      'Copy "alpha.txt"',
      'Share\u2026',
      '-',
      'More >',
    ]);
    expect(_rows(on('Photos'), MacMenu.item).take(5), [
      'Open',
      'Open in New Tab',
      'Open on the Other Side',
      '-',
      'Delete\u2026',
    ]);
    for (final name in ['alpha.txt', 'beta.txt', 'Photos']) {
      shell.pane(0).setSelection({...shell.state(0).selected, name});
      if (shell.state(0).viewMode.byPath) shell.pane(0).toggleSelect(name);
    }
    final several = _rows(on('beta.txt'), MacMenu.item);
    expect(several, contains('Copy 3 Items'));
    expect(several.contains('Compress 3 Items\u2026'), subprocessAllowedHere);
    // One that is not selected is on its own, and leaves the selection alone.
    expect(_rows(on('gamma.txt'), MacMenu.item), contains('Copy "gamma.txt"'));
    expect(shell.state(0).selectionCount, 3);
    // Nothing goes to a trash without saying so.
    for (final menu in MacMenu.values) {
      expect(_rows(on('alpha.txt'), menu).join(), isNot(contains('Trash')));
    }
  }, variant: shellPlatform);

  testWidgets('empty space, a place and a tab', (t) async {
    final shell = await pumpMac(t);
    expect(_rows(shell.scope(background: true), MacMenu.folder), [
      'New Folder',
      '-',
      'Get Info',
      '-',
      'Paste',
      'Calculate sizes in this folder',
      '-',
      'View >',
      'Sort By >',
      '-',
      'More >',
    ]);
    final place = shell.scope(place: const CommandPlace(PlaceKind.cloud, kBox));
    final rows = _rows(place, MacMenu.place);
    expect(rows.take(2), ['Open', 'Open in New Tab']);
    expect(rows.last, 'Delete Remote\u2026');
    expect(rows, contains('Get Info'));
    expect(_rows(shell.scope(), MacMenu.tab).take(3), [
      'Close Tab',
      'Close Other Tabs',
      'Close Tabs to the Right',
    ]);
    expect(_rows(shell.scope(), MacMenu.tab), contains('Split orientation >'));
  }, variant: shellPlatform);

  testWidgets('the (...) menu is a menu bar, and View has four views', (
    t,
  ) async {
    final shell = await pumpMac(t);
    final s = shell.scope();
    expect(_rows(s, MacMenu.more), [
      for (final m in [
        'Airclone',
        'File',
        'Edit',
        'View',
        'Go',
        'Window',
        'Help',
      ])
        '$m >',
    ]);
    final view = _under(s, MacMenu.more, 'View');
    expect(view, _rows(s, MacMenu.view));
    expect(view.take(5), [
      'as Icons',
      'as List',
      'as Columns',
      'as Gallery',
      '-',
    ]);
    // The sizes only where they do something.
    expect(view, isNot(contains('Icon Size >')));
    expect(view, containsAll(['Hide Sidebar', 'Show Preview']));
    expect(view, contains('Split orientation >'));
    AppCommands.navPane.call(shell.scope());
    shell.pane(0).setViewMode(ViewMode.grid);
    await t.pumpAndSettle();
    final now = _rows(shell.scope(), MacMenu.view);
    expect(now, containsAll(['Icon Size >', 'Show Sidebar']));
    // One view has the tick, and no "Hide" does. Hidden files are shown.
    expect(
      [
        for (final r in macMenuRows(
          shell.scope(),
          macMenuGroups(MacMenu.view),
        ).whereType<KitMenuItem>())
          if (r.on) r.label,
      ],
      ['as Icons', 'Show Hidden Files'],
    );
    expect(_under(s, MacMenu.more, 'Edit').first, 'Cut');
  }, variant: shellPlatform);

  /// Which commands are in a menu there, submenus included.
  Set<AppCommand> offered(CommandScope s, MacMenu menu) {
    final found = <AppCommand>{};
    void walk(List<List<AppCommand>> groups) {
      for (final c in menuGroups(s, groups).expand((g) => g)) {
        if (found.add(c) && c.children != null) walk(c.children!(s));
      }
    }

    walk(macMenuGroups(menu));
    return found;
  }

  testWidgets(
    'right-click and the (...) menu offer all there is for a target',
    (t) async {
      final shell = await pumpMac(t);
      shell.client.features = {
        'PublicLink': true,
        'CleanUp': true,
        'Move': true,
      };
      // Where the sizes of the icons mean something.
      shell.pane(0).setViewMode(ViewMode.grid);
      shell.pane(0).selectOnly('Photos');
      await t.pumpAndSettle();
      final s = shell.scope();
      final all = {...offered(s, MacMenu.item), ...offered(s, MacMenu.more)};
      // By another name, by keyboard only, or for another target.
      final not = {
        ...[AppCommands.open, AppCommands.editAddress],
        ...[AppCommands.view, AppCommands.show, AppCommands.newMenu],
        AppCommands.deleteForGood,
      };
      expect([
        for (final c in AppCommands.all)
          if (c.isIn(s.spec) &&
              c.applies(s) &&
              !all.contains(c) &&
              !not.contains(c))
            c.id,
      ], isEmpty);
    },
    variant: shellPlatform,
  );

  testWidgets('a menu acts on what it was opened for', (t) async {
    final shell = await pumpMac(t);
    shell.pane(0).selectOnly('beta.txt');
    await t.pumpAndSettle();
    final context = t.element(find.byType(Scaffold).first);
    var closed = false;
    showMacMenu(
      context,
      MacMenu.item,
      shell.scope(clicked: _entry(shell, 'alpha.txt')),
      at: const Offset(400, 200),
    ).then((_) => closed = true);
    await t.pumpAndSettle();
    // It selects nothing; the view draws its ring until the menu has closed.
    expect(shell.state(0).selectedTreeRows.single.file.name, 'beta.txt');
    expect(closed, isFalse);
    // Meanwhile something else is selected.
    shell.pane(0).selectOnly('Photos');
    await t.pumpAndSettle();
    await t.tap(find.text('Delete\u2026'));
    await t.pumpAndSettle();
    expect(closed, isTrue);
    expect(find.textContaining('alpha.txt'), findsWidgets);
    await t.tap(find.widgetWithText(FilledButton, 'Delete'));
    await t.pumpAndSettle();
    expect(
      [
        for (final p in shell.client.sent('operations/deletefile'))
          (p['fs'], p['remote']),
      ],
      [('work:', 'alpha.txt')],
    );
    expect(shell.client.writes, ['operations/deletefile']);
  }, variant: shellPlatform);

  testWidgets('with a folder selected in the columns, Paste goes into the open '
      'one and Delete to the selected one', (t) async {
    final shell = await pumpMac(t);
    shell.pane(0).setViewMode(ViewMode.columns);
    await shell.pane(0).openColumn('Photos');
    await t.pumpAndSettle();
    AppCommands.delete.call(shell.scope());
    await t.pumpAndSettle();
    expect(find.textContaining('Photos'), findsWidgets);
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();

    // The clipboard of the menu for empty space: the folder of the last column.
    shell.pane(0).selectTreeOnly('alpha.txt');
    AppCommands.copy.call(shell.scope());
    expect(
      shell.container.read(clipboardControllerProvider).files.single.name,
      'alpha.txt',
    );
    await shell.pane(0).openColumn('Photos');
    await t.pumpAndSettle();
    final context = t.element(find.byType(Scaffold).first);
    showMacMenu(
      context,
      MacMenu.folder,
      shell.scope(background: true),
      at: const Offset(400, 200),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Paste'));
    await t.pumpAndSettle();
    expect(
      [
        for (final p in shell.client.sent('operations/copyfile'))
          (p['srcRemote'], p['dstRemote']),
      ],
      [('alpha.txt', 'Photos/alpha.txt')],
    );
  }, variant: shellPlatform);

  testWidgets('Alt alone opens the (...) menu, and nothing else does', (
    t,
  ) async {
    await pumpMac(t);
    const alt = LogicalKeyboardKey.altLeft;
    await t.sendKeyEvent(alt);
    await t.pumpAndSettle();
    expect(find.text('Window'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(find.text('Window'), findsNothing);

    // Alt with a key, with Ctrl (which is AltGr), and with a press.
    await t.sendKeyDownEvent(alt);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await t.sendKeyUpEvent(alt);
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(alt);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyDownEvent(alt);
    await t.tapAt(const Offset(640, 26));
    await t.sendKeyUpEvent(alt);
    await t.sendKeyEvent(LogicalKeyboardKey.altRight);
    await t.pumpAndSettle();
    expect(find.text('Window'), findsNothing);
  }, variant: shellPlatform);

  testWidgets('Quick Look and Get Info in the menus open those', (t) async {
    final shell = await pumpMac(t);
    shell.pane(0).selectOnly('beta.txt');
    await t.pumpAndSettle();
    final s = shell.scope(clicked: _entry(shell, 'Photos'));
    AppCommands.preview.call(s);
    AppCommands.getInfo.call(s);
    await t.pumpAndSettle();
    for (final panel in [MacQuickLookPanel, MacInfoPanel]) {
      expect(
        find.descendant(of: find.byType(panel), matching: find.text('Photos')),
        findsWidgets,
        reason: '$panel',
      );
    }
  }, variant: shellPlatform);
}

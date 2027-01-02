/// The path bar and the status bar of the macOS Style layout, and that title,
/// tab, path and status always mean the same folder.
library;

import 'dart:async';

import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/pane_layout.dart';
import 'package:airclone/src/state/shell_layout.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/mac/mac_enter_hint.dart';
import 'package:airclone/src/ui/mac/mac_path_bar.dart';
import 'package:airclone/src/ui/mac/mac_place_drop.dart';
import 'package:airclone/src/ui/mac/mac_status_bar.dart';
import 'package:airclone/src/ui/mac/mac_tabs.dart';
import 'package:airclone/src/ui/mac/mac_toolbar.dart';
import 'package:airclone/src/ui/native_drag.dart';
import 'package:airclone/src/ui/pane_drag.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/mac_rig.dart';
import 'support/shell_harness.dart';

Map<String, dynamic> _entry(String path, {bool dir = false}) => {
  'Name': path.split('/').last,
  'Path': path,
  'IsDir': dir,
  'Size': dir ? -1 : 2048,
};

/// Knows what a path is, refuses the folder `locked`, and answers only once
/// [gate] is open.
class _Client extends ShellClient {
  _Client() {
    folders = {
      '': [_entry('a', dir: true), _entry('locked', dir: true)],
      'a': [_entry('a/b', dir: true), _entry('a/one.txt')],
      'a/b': [_entry('a/b/two.txt'), _entry('a/b/three.txt')],
    };
  }
  Completer<void>? gate;

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    final path = params?['remote'];
    if (method == 'operations/stat') {
      calls.add((method, params!));
      await gate?.future;
      for (final all in folders!.values) {
        for (final e in all) {
          if (e['Path'] == path) return {'item': e};
        }
      }
      return {'item': null};
    }
    if (method == 'operations/list' && path == 'locked') {
      throw Exception('403 forbidden');
    }
    return super.rpc(method, params);
  }
}

void main() {
  Finder inside(Type part, String text) =>
      find.descendant(of: find.byType(part), matching: find.text(text));
  Finder status(String text) => find.descendant(
    of: find.byType(MacStatusBar),
    matching: find.textContaining(text),
  );
  final field = find.descendant(
    of: find.byType(MacPathBar),
    matching: find.byType(EditableText),
  );

  testWidgets('the same folder in title, tab, path bar and status', (t) async {
    final shell = await pumpMac(t, client: _Client());
    shell.container
        .read(windowTabsProvider.notifier)
        .openNew(remote: kBox, background: true);
    await t.pumpAndSettle();
    void all(String name, String said) {
      expect(inside(MacToolbar, name), findsOneWidget, reason: 'title');
      expect(inside(MacTabs, name), findsOneWidget, reason: 'tab');
      expect(inside(MacPathBar, name), findsOneWidget, reason: 'path');
      expect(status(said), findsOneWidget, reason: said);
    }

    all('work', '2 items, 3.0 KB available');
    await shell.pane(0).goTo(kDrive, 'a/b');
    await t.pumpAndSettle();
    all('b', '2 items');
    // A folder that failed is not an empty one.
    await shell.pane(0).goTo(kDrive, 'locked');
    await t.pumpAndSettle();
    all('locked', 'Not loaded');
    expect(status('0 items'), findsNothing);
    // Columns: the open folder, though the selection is beside it.
    await shell.pane(0).goTo(kDrive, '');
    shell.pane(0).setViewMode(ViewMode.columns);
    await shell.pane(0).openColumn('a');
    await shell.pane(0).openColumn('a/b');
    await t.pumpAndSettle();
    all('b', '1 selected in a');
    // Search results are still about the folder that is searched.
    shell.pane(0)
      ..setViewMode(ViewMode.list)
      ..setSearchScope(SearchScope.subfolders)
      ..setFilter('t');
    await t.pumpAndSettle();
    all(macTitle(shell.state(0)), 'match');
    // The start page.
    shell.pane(0).goHome();
    await t.pumpAndSettle();
    all(macHome, '4 items');
  }, variant: shellPlatform);

  testWidgets('what is selected stands at the end of the path', (t) async {
    final shell = await pumpMac(t, client: _Client());
    await shell.pane(0).toggleExpand('a');
    shell.pane(0).selectTreeOnly('a/one.txt');
    await t.pumpAndSettle();
    final xs = [
      for (final name in ['work', 'a', 'one.txt'])
        t.getCenter(inside(MacPathBar, name)).dx,
    ];
    expect(xs, [...xs]..sort());
    // Its menu is that of the file, that of a folder is for the folder.
    await t.tap(inside(MacPathBar, 'one.txt'), buttons: kSecondaryButton);
    await t.pumpAndSettle();
    expect(find.text('Rename'), findsOneWidget);
    await shell.press(LogicalKeyboardKey.escape);
    await t.tap(inside(MacPathBar, 'a'), buttons: kSecondaryButton);
    await t.pumpAndSettle();
    expect(find.text('Rename'), findsNothing);
    expect(find.text('Delete\u2026'), findsNothing);
    await t.tap(find.text('Open in New Tab'));
    await t.pumpAndSettle();
    expect(shell.state(0).path, 'a');
    expect(shell.container.read(windowTabsProvider).tabs, hasLength(2));
  }, variant: shellPlatform);

  testWidgets('a press goes there, and in columns closes what is behind', (
    t,
  ) async {
    final shell = await pumpMac(t, client: _Client());
    await shell.pane(0).goTo(kDrive, 'a/b');
    await t.pumpAndSettle();
    await t.tap(inside(MacPathBar, 'a'));
    await t.pumpAndSettle();
    expect(shell.state(0).path, 'a');
    expect(shell.state(0).hasSelection, isFalse);

    await shell.pane(0).goTo(kDrive, '');
    shell.pane(0).setViewMode(ViewMode.columns);
    await shell.pane(0).openColumn('a');
    await shell.pane(0).openColumn('a/b');
    await t.pumpAndSettle();
    final lists = shell.client.sent('operations/list').length;
    await t.tap(inside(MacPathBar, 'a'));
    await t.pumpAndSettle();
    expect(shell.state(0).columnPaths, ['', 'a']);
    expect(shell.state(0).hasSelection, isFalse);
    expect(shell.client.sent('operations/list').length, lists);
  }, variant: shellPlatform);

  testWidgets('a drop on a part of the path goes into that folder', (t) async {
    final shell = await pumpMac(t, client: _Client());
    await shell.pane(0).goTo(kDrive, 'a/b');
    await t.pumpAndSettle();
    final two = shell.state(0).entries.firstWhere((f) => f.name == 'two.txt');
    final part = find.ancestor(
      of: inside(MacPathBar, 'a'),
      matching: find.byType(MacPlaceDropArea),
    );
    t
        .widget<NativePaneDropRegion>(
          find.descendant(
            of: part,
            matching: find.byType(NativePaneDropRegion),
          ),
        )
        .onDrop!(PaneDragData(kBox, 'x', [two]));
    await t.pumpAndSettle();
    final sent = shell.client.sent('operations/copyfile').single;
    expect((sent['srcFs'], sent['srcRemote']), ('box:', 'x/two.txt'));
    expect((sent['dstFs'], sent['dstRemote']), ('work:', 'a/two.txt'));
    expect(shell.client.writes, ['operations/copyfile']);
  }, variant: shellPlatform);

  testWidgets('a long path: the middle turns to icons, then it scrolls', (
    t,
  ) async {
    final names = [for (var i = 0; i < 9; i++) 'a rather long folder name $i'];
    final client = ShellClient()
      ..folders = {
        '': [_entry('x')],
        names.join('/'): [_entry('${names.join('/')}/file.txt')],
      };
    final shell = await pumpMac(t, client: client);
    await shell.pane(0).goTo(kDrive, names.join('/'));
    await shell.resize(const Size(900, 600));
    expect(t.takeException(), isNull);
    expect(inside(MacPathBar, names.last), findsOneWidget);
    expect(inside(MacPathBar, names[1]), findsNothing);
    expect(find.byTooltip(names[1]), findsOneWidget);
    await shell.resize(const Size(700, 600));
    expect(t.takeException(), isNull);
    final end = t.getRect(inside(MacPathBar, names.last));
    expect(end.right, lessThanOrEqualTo(700));
    expect(end.left, greaterThan(200));
  }, variant: shellPlatform);

  testWidgets('Go to Folder: a folder, a file, a mistake, and Esc', (t) async {
    final client = _Client();
    final shell = await pumpMac(t, client: client);
    Future<void> ask() =>
        shell.press(LogicalKeyboardKey.keyG, ctrl: true, shift: true);
    Future<void> type(String to) async {
      await t.enterText(field, to);
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pumpAndSettle();
    }

    await ask();
    final text = t.widget<EditableText>(field).controller;
    expect(text.text, 'work:');
    expect(text.selection, const TextSelection(baseOffset: 0, extentOffset: 5));
    await type('nowhere:x');
    expect(find.textContaining('no remote called'), findsOneWidget);
    await shell.press(LogicalKeyboardKey.escape);
    expect(field, findsNothing);
    expect(shell.state(0).path, '');

    await ask();
    await type('work:a/b');
    expect(shell.state(0).path, 'a/b');
    expect(field, findsNothing);
    expect(shell.state(0).hasSelection, isFalse);
    // A file: its folder, with the file selected, and nothing opened.
    await ask();
    await type('a/one.txt');
    expect(shell.state(0).path, 'a');
    expect(macTrail(shell.state(0)).item?.name, 'one.txt');
    expect(shell.scope().one?.parentPath, 'a');
    expect(find.byType(Dialog), findsNothing);

    // Slow, and by then in another tab: that tab is left alone.
    await ask();
    client.gate = Completer();
    await t.enterText(field, 'work:a/b/two.txt');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pump();
    shell.container.read(windowTabsProvider.notifier).openNew(remote: kBox);
    await t.pumpAndSettle();
    client.gate!.complete();
    await t.pumpAndSettle();
    expect((shell.state(0).remote, shell.state(0).path), (kBox, ''));
    expect(shell.state(0).hasSelection, isFalse);
    expect(client.writes, isEmpty);
  }, variant: shellPlatform);

  testWidgets('a hidden path bar comes only to be typed in', (t) async {
    final shell = await pumpMac(t);
    AppCommands.pathBar.call(shell.scope());
    await t.pumpAndSettle();
    expect(find.byType(MacPathBar), findsNothing);
    // Also from the command of layouts with an address bar.
    AppCommands.editAddress.call(shell.scope());
    await t.pumpAndSettle();
    expect(field, findsOneWidget);
    expect(shell.container.read(pathBarVisibleProvider), isFalse);
    await shell.press(LogicalKeyboardKey.escape);
    expect(find.byType(MacPathBar), findsNothing);
    // A window without this layout has no bar at all.
    await shell.resize(const Size(590, 800));
    AppCommands.goToFolder.call(shell.scope());
    await t.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(shell.container.read(macPathEditingProvider), isNull);
  }, variant: shellPlatform);

  testWidgets('two sides have a path each, and share the rest', (t) async {
    final shell = await pumpMac(t, dual: true);
    shell.set(activePaneProvider, 0);
    await t.pumpAndSettle();
    expect(find.byType(MacPathBar), findsNWidgets(2));
    expect(inside(MacPathBar, 'work'), findsOneWidget);
    expect(inside(MacPathBar, 'box'), findsOneWidget);
    expect(inside(MacToolbar, 'work'), findsOneWidget);
    // Empty space of the other side makes it the active one, and selects
    // nothing.
    await t.tapAt(
      t.getRect(find.byType(MacPathBar).last).topCenter - const Offset(0, 40),
    );
    await t.pumpAndSettle();
    expect(shell.container.read(activePaneProvider), 1);
    expect(inside(MacToolbar, 'box'), findsOneWidget);
    expect(shell.state(1).hasSelection, isFalse);
    await shell.press(LogicalKeyboardKey.keyG, ctrl: true, shift: true);
    expect(t.widget<EditableText>(field).controller.text, 'box:');
    shell.set(singlePaneProvider, true);
    await t.pumpAndSettle();
    expect(find.byType(MacPathBar), findsOneWidget);
    expect(t.takeException(), isNull);
  }, variant: shellPlatform);

  testWidgets('that Enter renames is said once', (t) async {
    final shell = await pumpMac(t, prefs: {'mac_enter_hint_seen': false});
    final hint = find.text('In macOS Style, Enter renames. Ctrl+Down opens.');
    expect(hint, findsOneWidget);
    await t.tap(find.text('OK'));
    await t.pumpAndSettle();
    expect(hint, findsNothing);
    AppCommands.settings.call(shell.scope());
    await t.pumpAndSettle();
    await t.scrollUntilVisible(
      find.byType(MacEnterSettingsRow),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Enter opens'), findsOneWidget);
  }, variant: shellPlatform);
}

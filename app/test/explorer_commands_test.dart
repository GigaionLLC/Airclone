/// What the menus of the Explorer layout offer and what their rows do, in the
/// real window, and the words of its keys on every keyboard.
library;

import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/explorer_view.dart';
import 'package:airclone/src/state/layout_options.dart';
import 'package:airclone/src/state/os_integration.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/commands/command_menus.dart';
import 'package:airclone/src/ui/explorer/explorer_keys.dart';
import 'package:airclone/src/ui/explorer/explorer_menu_commands.dart';
import 'package:airclone/src/ui/home_screen.dart';
import 'package:airclone/src/ui/layout_kit/drag_keys_held.dart';
import 'package:airclone/src/ui/layout_kit/menu_panel.dart';
import 'package:airclone/src/ui/layouts/layout_spec.dart';
import 'package:airclone/src/ui/shortcuts_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/shell_harness.dart';

class _Os extends OsIntegration {
  final opened = <String>[];
  bool hasApp = true;

  @override
  Future<bool> openWithDefaultApp(String absPath) async {
    opened.add(absPath);
    return hasApp;
  }
}

final _windows = TargetPlatformVariant.only(TargetPlatform.windows);
final _mac = TargetPlatformVariant.only(TargetPlatform.macOS);

Future<(Shell, _Os)> _pump(WidgetTester t, {bool local = false}) async {
  final os = _Os();
  final shell = await pumpShell(
    t,
    open: local ? kDisk.remote : kDrive,
    prefs: {'show_experimental_layouts': true, 'layout_desktop': 'explorer'},
    overrides: [osIntegrationProvider.overrideWithValue(os)],
  );
  return (shell, os);
}

CommandScope _scope(WidgetTester t, {bool background = false}) {
  final home = t.element(find.byType(HomeScreen));
  return CommandScope(home, home as WidgetRef, background: background);
}

/// The rows of a menu, with a line between groups.
List<String> _rows(CommandScope s, List<List<AppCommand>> groups) => [
  for (final row in explorerMenuRows(s, groups))
    row is KitMenuItem ? row.label : '-',
];

Future<void> _hold(
  WidgetTester t,
  List<LogicalKeyboardKey> keys,
  Future<void> Function() body,
) async {
  for (final k in keys) {
    await t.sendKeyDownEvent(k);
  }
  await body();
  for (final k in keys.reversed) {
    await t.sendKeyUpEvent(k);
  }
  await t.pumpAndSettle();
}

void main() {
  testWidgets('the View menu, Show and Sort', (t) async {
    await _pump(t);
    final s = _scope(t);
    expect(_rows(s, AppCommands.view.children!(s)), [
      ...['Extra large icons', 'Large icons', 'Medium icons', 'Small icons'],
      ...['List', 'Details', 'Tiles', 'Content', 'Media gallery', 'Tree'],
      ...['-', 'Details pane'],
      if (s.spec.parts.contains(LayoutPart.previewPane)) 'Preview pane',
      ...['-', 'Thumbnails', 'Show', 'Split'],
    ]);
    expect(_rows(s, AppCommands.show.children!(s)).take(8), [
      ...['Navigation pane', '-', 'Compact view', 'Item check boxes'],
      ...['File name extensions', 'Hidden items', '-', 'Transfers'],
    ]);
    expect(_rows(s, AppCommands.sort.children!(s)), [
      ...['Name', 'Date modified', 'Type', 'Size', '-'],
      ...['Ascending', 'Descending', '-', 'Group by'],
    ]);
    expect(_rows(s, AppCommands.groupBy.children!(s)), [
      ...['(None)', 'Name', 'Date modified', 'Type', 'Size'],
    ]);
    final folder = _scope(t, background: true);
    expect(_rows(folder, CommandMenus.folder).take(4), [
      ...['View', 'Sort by', 'Group by', 'Refresh'],
    ]);
    expect(
      _rows(folder, AppCommands.sort.children!(folder)),
      isNot(contains('Group by')),
      reason: 'it is right below',
    );
  }, variant: _windows);

  testWidgets('the other styles do not get the Explorer-only view rows', (
    t,
  ) async {
    for (final layout in [
      if (AppLayout.mac.isInBuild) AppLayout.mac,
      if (AppLayout.linux.isInBuild) AppLayout.linux,
    ]) {
      await pumpShell(t, open: null, prefs: {'layout_desktop': layout.name});
      final s = _scope(t);
      final all = [
        ..._rows(s, AppCommands.view.children!(s)),
        ..._rows(s, AppCommands.show.children!(s)),
        ..._rows(s, AppCommands.sort.children!(s)),
        ..._rows(s, CommandMenus.folder),
      ];
      for (final word in [
        ...['Group by', 'Content', 'Compact view', 'Item check boxes'],
        ...['File name extensions', 'Hidden items'],
      ]) {
        expect(all, isNot(contains(word)), reason: '${layout.name}: $word');
      }
    }
  }, variant: _windows);

  testWidgets('the four switches turn, and are remembered', (t) async {
    final (shell, _) = await _pump(t);
    const start = LayoutOptions();
    for (final (command, changed) in [
      (AppCommands.compactView, start.copyWith(compact: true)),
      (AppCommands.checkBoxes, start.copyWith(checkBoxes: true)),
      (AppCommands.extensions, start.copyWith(extensions: false)),
      (AppCommands.hiddenItems, start.copyWith(hiddenItems: false)),
    ]) {
      final was = command.isOn!(_scope(t));
      command.call(_scope(t));
      await t.pumpAndSettle();
      expect(shell.container.read(layoutOptionsProvider), changed);
      expect(command.isOn!(_scope(t)), !was, reason: command.id);
      final p = await SharedPreferences.getInstance();
      expect(p.getString('layout_options_v1'), isNotNull);
      command.call(_scope(t));
      expect(shell.container.read(layoutOptionsProvider), start);
    }
  }, variant: _windows);

  testWidgets('what is for a mouse is not offered to fingers', (t) async {
    for (final (device, mouse) in [
      (DeviceForm.phone, false),
      (DeviceForm.tablet, false),
      (DeviceForm.tv, false),
      (DeviceForm.desktop, true),
    ]) {
      final (shell, _) = await _pump(t);
      shell.container.read(deviceFormProvider.notifier).state = device;
      final s = _scope(t);
      for (final c in [AppCommands.compactView, AppCommands.checkBoxes]) {
        expect(c.applies(s), mouse, reason: '$device ${c.id}');
      }
      for (final c in [AppCommands.hiddenItems, AppCommands.extensions]) {
        expect(c.applies(s), isTrue, reason: '$device ${c.id}');
      }
      await t.pumpWidget(const SizedBox());
    }
  }, variant: _windows);

  testWidgets('groups work in Details and Content', (t) async {
    final (shell, _) = await _pump(t);
    final views = shell.container.read(explorerViewProvider.notifier);
    for (final v in ExplorerView.values) {
      views.choose(0, v);
      await t.pumpAndSettle();
      expect(
        AppCommands.groupBy.blocked(_scope(t)),
        v == ExplorerView.details || v == ExplorerView.content
            ? isNull
            : 'Groups work in Details and Content',
        reason: v.name,
      );
    }
    views.choose(0, ExplorerView.details);
    final byType = AppCommands.groupings[ExplorerGroupBy.type.index];
    byType.call(_scope(t));
    expect(views.groupByIn(shell.state(0)), ExplorerGroupBy.type);
    expect(byType.isOn!(_scope(t)), isTrue);
    await t.pumpAndSettle();
  }, variant: _windows);

  testWidgets('a file on this computer opens in its app', (t) async {
    final (shell, os) = await _pump(t, local: true);
    shell.pane(0).selectOnly('alpha.txt');
    final s = _scope(t);
    final rows = _rows(s, explorerOpening(s, CommandMenus.item));
    expect(rows.take(2), ['Open', 'Preview']);
    expect(rows, isNot(contains('Open with default app')));
    AppCommands.openFile.call(s);
    await t.pumpAndSettle();
    expect(os.opened, ['X:/alpha.txt']);
    expect(find.text('alpha.txt'), findsOneWidget);
    os.hasApp = false;
    AppCommands.openFile.call(s);
    await t.pump(const Duration(milliseconds: 300));
    await t.pump(const Duration(milliseconds: 300));
    expect(os.opened, hasLength(2));
    expect(find.text('alpha.txt'), findsNWidgets(2), reason: 'the preview');
  }, variant: _windows);

  testWidgets('a file on a remote opens in the preview', (t) async {
    final (shell, os) = await _pump(t);
    shell.pane(0).selectOnly('alpha.txt');
    final s = _scope(t);
    final rows = _rows(s, explorerOpening(s, CommandMenus.item));
    expect(rows.take(2), ['Open', 'Open in another app…']);
    expect(rows, isNot(contains('Preview')));
    AppCommands.openFile.call(s);
    await t.pump(const Duration(milliseconds: 300));
    expect(os.opened, isEmpty);
    expect(find.text('alpha.txt'), findsNWidgets(2), reason: 'and its title');
  }, variant: _windows);

  test('the file manager of the system by its name', () {
    expect(revealLabel(TargetPlatform.windows), 'Show in File Explorer');
    expect(revealLabel(TargetPlatform.macOS), 'Show in Finder');
    expect(revealLabel(TargetPlatform.linux), 'Show in file manager');
  });

  test('keys a browser keeps are not told in one', () {
    List<String> words(String id, bool web) =>
        explorerKeys.wordsOf(id, inBrowser: web);
    for (final (id, web) in [
      ('newTab', const <String>[]),
      ('closeTab', const <String>[]),
      ('reopenTab', const <String>[]),
      ('newFolder', const <String>[]),
      ('copy', ['Ctrl+C']),
      ('view.list', ['Ctrl+Shift+6']),
      ('back', ['Alt+Left', 'Backspace']),
    ]) {
      expect(words(id, true), web, reason: id);
      expect(words(id, false), isNotEmpty, reason: id);
    }
  });

  testWidgets('F1 and the tooltips on Windows', (t) async {
    await _pump(t);
    final lines = [
      for (final (_, rows) in layoutShortcuts(_scope(t)))
        for (final (keys, _) in rows) keys,
    ];
    expect(
      lines,
      containsAll(['Ctrl+Tab', 'Ctrl+1 to 8', 'Ctrl+Wheel', 'Ctrl+Space']),
    );
    expect(lines.where((k) => k.contains('Cmd')), isEmpty);
    expect(find.byTooltip('New tab (Ctrl+T)'), findsOneWidget);
    expect(find.byTooltip('Close tab (Ctrl+W)'), findsOneWidget);
  }, variant: _windows);

  testWidgets('a Mac: words, tabs and dragging', (t) async {
    final (shell, _) = await _pump(t);
    final lines = [
      for (final (_, rows) in layoutShortcuts(_scope(t)))
        for (final (keys, _) in rows) keys,
    ];
    expect(lines, containsAll(['Cmd+1 to 8', 'Cmd+9', 'Cmd+Wheel', 'Cmd+C']));
    // Tabs stay on Ctrl+Tab; the system has Cmd+Tab, and Cmd+Shift+3 to 6 take
    // pictures of the screen.
    expect(lines.where((k) => k.contains('Ctrl') || k.contains('Alt')), [
      ...['Ctrl+Tab', 'Ctrl+Shift+Tab'],
      for (var i = 3; i < 7; i++) 'Ctrl+Shift+$i',
    ]);
    expect(find.byTooltip('New tab (Cmd+T)'), findsOneWidget);
    expect(find.byTooltip('Close tab (Cmd+W)'), findsOneWidget);

    final tabs = shell.container.read(windowTabsProvider.notifier)..openNew();
    await t.pumpAndSettle();
    int current() => shell.container.read(windowTabsProvider).current;
    for (final held in [
      LogicalKeyboardKey.metaLeft,
      LogicalKeyboardKey.controlLeft,
    ]) {
      await _hold(t, [held], () => t.sendKeyEvent(LogicalKeyboardKey.digit1));
      expect(current(), 0);
      await _hold(t, [held], () => t.sendKeyEvent(LogicalKeyboardKey.digit9));
      expect(current(), 1);
    }
    await _hold(t, [
      LogicalKeyboardKey.controlLeft,
    ], () => t.sendKeyEvent(LogicalKeyboardKey.tab));
    expect(current(), 0);
    expect(tabs, isNotNull);

    ({bool ctrl, bool shift}) held() => heldForDrag(HardwareKeyboard.instance);
    await _hold(t, [LogicalKeyboardKey.altLeft], () async {
      expect(held(), (ctrl: true, shift: false), reason: 'Option copies');
    });
    await _hold(t, [LogicalKeyboardKey.metaLeft], () async {
      expect(held(), (ctrl: false, shift: true), reason: 'Command moves');
    });
  }, variant: _mac);

  testWidgets('dragging on Windows knows only Ctrl and Shift', (t) async {
    await _hold(t, [LogicalKeyboardKey.altLeft], () async {
      expect(heldForDrag(HardwareKeyboard.instance), (
        ctrl: false,
        shift: false,
      ));
    });
    await _hold(t, [LogicalKeyboardKey.controlLeft], () async {
      expect(heldForDrag(HardwareKeyboard.instance).ctrl, isTrue);
    });
  }, variant: _windows);
}

/// The keys of the macOS Style layout: the whole table on both keyboards, and
/// what Enter, F2, Space, Delete and Ctrl+Down do here and in another layout.
library;

import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/ui/layout_kit/rename_field.dart';
import 'package:airclone/src/ui/mac/mac_keys.dart';
import 'package:airclone/src/ui/mac/mac_options.dart';
import 'package:airclone/src/ui/mac/mac_quick_look.dart';
import 'package:airclone/src/ui/shortcuts_dialog.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/mac_look_client.dart';
import 'support/mac_rig.dart';
import 'support/shell_harness.dart';

/// Command, on a Windows keyboard, on an Apple one.
const _table = {
  'rename': (['Enter', 'F2'], ['Enter']),
  'openItem': (['Ctrl+Down', 'Ctrl+O'], ['Cmd+Down', 'Cmd+O']),
  'preview': (['Space'], ['Space', 'Cmd+Y']),
  'view.grid': (['Ctrl+1'], ['Cmd+1']),
  'view.folders': (['Ctrl+2'], ['Cmd+2']),
  'view.columnView': (['Ctrl+3'], ['Cmd+3']),
  'view.gallery': (['Ctrl+4'], ['Cmd+4']),
  'up': (['Ctrl+Up', 'Alt+Up', 'Backspace'], ['Cmd+Up']),
  'back': (['Ctrl+[', 'Alt+Left'], ['Cmd+[']),
  'forward': (['Ctrl+]', 'Alt+Right'], ['Cmd+]']),
  'delete': (['Ctrl+Del', 'Del'], ['Cmd+Backspace']),
  'deleteForGood': (
    ['Shift+Del', 'Ctrl+Alt+Backspace'],
    ['Cmd+Option+Backspace'],
  ),
  'copy': (['Ctrl+C'], ['Cmd+C']),
  'cut': (['Ctrl+X'], <String>[]),
  'paste': (['Ctrl+V'], ['Cmd+V']),
  'moveHere': (['Ctrl+Alt+V'], ['Cmd+Option+V']),
  'duplicate': (['Ctrl+D'], ['Cmd+D']),
  'getInfo': (['Ctrl+I', 'Alt+Enter'], ['Cmd+I']),
  'newFolder': (['Ctrl+Shift+N'], ['Cmd+Shift+N']),
  'goToFolder': (['Ctrl+Shift+G', 'Ctrl+L', 'F4'], ['Cmd+Shift+G']),
  'navPane': (['Ctrl+Alt+S'], ['Ctrl+Cmd+S', 'Cmd+Option+S']),
  'pathBar': (['Ctrl+Alt+P'], ['Cmd+Option+P']),
  'statusBar': (['Ctrl+/'], ['Cmd+/']),
  'hiddenFiles': (['Ctrl+Shift+.'], ['Cmd+Shift+.']),
  'previewPane': (['Ctrl+Shift+P'], ['Cmd+Shift+P']),
  'copyPath': (['Ctrl+Alt+C'], ['Cmd+Option+C']),
  'selectAll': (['Ctrl+A'], ['Cmd+A']),
  'selectNone': (['Ctrl+Alt+A'], ['Cmd+Option+A']),
  'newTab': (['Ctrl+T'], ['Cmd+T']),
  'closeTab': (['Ctrl+W'], ['Cmd+W']),
  'reopenTab': (['Ctrl+Shift+T'], ['Cmd+Shift+T']),
  'splitView': (['Ctrl+Shift+S'], ['Cmd+Shift+S']),
  'console': (['Ctrl+J'], ['Cmd+J']),
  'nextTab': (['Ctrl+Tab'], ['Ctrl+Tab']),
  'previousTab': (['Ctrl+Shift+Tab'], ['Ctrl+Shift+Tab']),
  'search': (['Ctrl+F', 'F3'], ['Cmd+F']),
  'searchSubfolders': (['Ctrl+Shift+F'], ['Cmd+Shift+F']),
  'refresh': (['Ctrl+R', 'F5'], ['Cmd+R', 'F5']),
  'palette': (['Ctrl+K'], ['Cmd+K']),
  'console': (['Ctrl+J'], ['Cmd+J']),
  'nextRegion': (['F6'], ['F6']),
  'previousRegion': (['Shift+F6'], ['Shift+F6']),
  'keyboardHelp': (['F1'], ['F1']),
  'settings': (['Ctrl+,'], ['Cmd+,']),
};

void main() {
  test('the whole table', () {
    expect(macKeys.table.keys, unorderedEquals(_table.keys));
    for (final system in [
      TargetPlatform.windows,
      TargetPlatform.linux,
      TargetPlatform.macOS,
      TargetPlatform.iOS,
    ]) {
      debugDefaultTargetPlatformOverride = system;
      final apple =
          system == TargetPlatform.macOS || system == TargetPlatform.iOS;
      try {
        for (final MapEntry(key: id, value: (other, mac)) in _table.entries) {
          expect(
            [for (final k in macKeys.of(id)) k.words],
            apple ? mac : other,
            reason: '$id on ${system.name}',
          );
        }
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    }
    // In a browser its own keys are not named: `CommandKey.isBrowsers`.
    expect(macKeys.hidesBrowserKeys, isTrue);
  });

  const enter = LogicalKeyboardKey.enter;
  const down = LogicalKeyboardKey.arrowDown;

  /// Selects [name] with the keyboard in no row, which has keys of its own while
  /// the views are stand-ins.
  Future<void> select(Shell shell, String name) async {
    shell.pane(0).selectOnly(name);
    await keyboardInWindow(shell.tester);
  }

  bool asks() => find.byType(Dialog).evaluate().isNotEmpty;

  Future<void> escape(Shell shell) async {
    await shell.press(LogicalKeyboardKey.escape);
    expect(asks(), isFalse);
  }

  testWidgets('Enter, F2, Space, Delete and Ctrl+Down, here and in the '
      'Windows Style layout', (t) async {
    final client = LookClient();
    final shell = await pumpMac(t, client: client);
    await select(shell, 'Photos');
    for (final key in [enter, LogicalKeyboardKey.f2]) {
      await shell.press(key);
      expect(find.byType(KitRenameField), findsOneWidget, reason: '$key');
      expect(shell.state(0).path, '');
      await escape(shell);
      await select(shell, 'Photos');
    }
    await shell.press(LogicalKeyboardKey.space);
    expect(find.byType(MacQuickLookPanel), findsOneWidget);
    await shell.press(LogicalKeyboardKey.space);
    expect(find.byType(MacQuickLookPanel), findsNothing);
    for (final ctrl in [false, true]) {
      await select(shell, 'Photos');
      await shell.press(LogicalKeyboardKey.delete, ctrl: ctrl);
      expect(asks(), isTrue, reason: 'Delete always asks');
      await escape(shell);
    }
    await select(shell, 'Photos');
    await shell.press(down, ctrl: true);
    expect(shell.state(0).path, 'Photos');

    await shell.use(AppLayout.explorer);
    shell.pane(0).goHome();
    await shell.pane(0).goTo(kDrive, '');
    await t.pumpAndSettle();
    await select(shell, 'Photos');
    await shell.press(LogicalKeyboardKey.space);
    expect(find.byType(MacQuickLookPanel), findsNothing);
    expect(client.writes, isEmpty);
  }, variant: shellPlatform);

  testWidgets('"Enter opens" swaps two lines, in the window and in the list of '
      'keys', (t) async {
    addTearDown(() => macKeys.enterOpens = false);
    final shell = await pumpMac(t);
    final option = shell.container.read(macEnterOpensProvider.notifier);
    await option.set(true);
    await t.pumpAndSettle();
    expect(macKeys.wordsOf('rename'), ['F2']);
    expect(macKeys.wordsOf('openItem').first, 'Enter');
    List<String> keysFor(String what) => [
      for (final (_, rows) in layoutShortcuts(shell.scope()))
        for (final (keys, label) in rows)
          if (label == what) keys,
    ];
    expect(keysFor('Rename'), ['F2']);

    await select(shell, 'Photos');
    await shell.press(LogicalKeyboardKey.f2);
    expect(find.byType(KitRenameField), findsOneWidget);
    await escape(shell);
    await select(shell, 'Photos');
    await shell.press(enter);
    expect(shell.state(0).path, 'Photos');

    await option.set(false);
    await t.pumpAndSettle();
    expect(keysFor('Rename'), ['Enter', 'F2']);
  }, variant: shellPlatform);

  testWidgets('the switch is read at the start', (t) async {
    addTearDown(() => macKeys.enterOpens = false);
    await pumpMac(t, prefs: {'mac_enter_opens': true});
    expect(macKeys.wordsOf('rename'), ['F2']);
  }, variant: shellPlatform);

  testWidgets('with several items selected Enter does nothing', (t) async {
    final shell = await pumpMac(t);
    shell.pane(0).selectAll();
    await keyboardInWindow(t);
    await shell.press(enter);
    expect(asks(), isFalse);
    expect(shell.state(0).path, '');
    expect(shell.state(0).selectionCount, greaterThan(1));
  }, variant: shellPlatform);

  testWidgets('in the search field the keys of the files are letters', (
    t,
  ) async {
    final shell = await pumpMac(t);
    shell.pane(0).setViewMode(ViewMode.grid);
    shell.pane(0).selectOnly('alpha.txt');
    await t.pumpAndSettle();
    await shell.press(LogicalKeyboardKey.keyF, ctrl: true);
    await t.enterText(find.byType(EditableText).first, 'a');
    await t.pumpAndSettle();
    for (final key in [
      LogicalKeyboardKey.delete,
      LogicalKeyboardKey.backspace,
      LogicalKeyboardKey.space,
    ]) {
      await shell.press(key);
      expect(asks(), isFalse, reason: '$key');
      expect(find.byType(MacQuickLookPanel), findsNothing);
    }
    expect(shell.state(0).path, '');
    expect(shell.client.writes, isEmpty);
  }, variant: shellPlatform);
}

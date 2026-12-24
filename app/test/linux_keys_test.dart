/// The keys of the Linux Style layout: the whole table on both keyboards, and
/// what those do here that mean something else in the Windows Style layout.
library;

import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/ui/inspector_panel.dart'
    show inspectorVisibleProvider;
import 'package:airclone/src/ui/linux/linux_keys.dart';
import 'package:airclone/src/ui/linux/linux_menus.dart';
import 'package:airclone/src/ui/linux/linux_preview.dart';
import 'package:airclone/src/ui/linux/linux_properties.dart';
import 'package:airclone/src/ui/layout_kit/menu.dart';
import 'package:airclone/src/ui/shortcuts_dialog.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/linux_look_client.dart';
import 'support/linux_rig.dart';
import 'support/shell_harness.dart';

typedef _K = LogicalKeyboardKey;

/// Command, on a Windows or Linux keyboard, on an Apple one where it is not the
/// same with Cmd and Option.
const _table = <String, (List<String>, List<String>?)>{
  'openItem': (['Enter', 'Ctrl+O', 'Alt+Down'], null),
  'openNewTab': (['Ctrl+Enter'], null),
  'preview': (['Space'], null),
  'rename': (['F2'], null),
  'delete': (['Del'], ['Cmd+Backspace', 'Del']),
  'deleteForGood': (['Shift+Del'], ['Cmd+Option+Backspace', 'Shift+Del']),
  'newFolder': (['Ctrl+Shift+N'], null),
  'getInfo': (['Alt+Enter', 'Ctrl+I'], null),
  'copy': (['Ctrl+C', 'Ctrl+Insert'], null),
  'cut': (['Ctrl+X'], null),
  'paste': (['Ctrl+V', 'Shift+Insert'], null),
  'selectAll': (['Ctrl+A'], null),
  'invertSelection': (['Ctrl+Shift+I'], null),
  'selectPattern': (['Ctrl+S'], null),
  'pin': (['Ctrl+D'], null),
  'back': (['Alt+Left'], null),
  'forward': (['Alt+Right'], null),
  'up': (['Alt+Up'], null),
  'goHome': (['Alt+Home'], null),
  'editAddress': (['Ctrl+L', '/', 'Shift+/', 'Shift+~'], null),
  'search': (['Ctrl+F'], null),
  'searchSubfolders': (['Ctrl+Shift+F'], null),
  'palette': (['Ctrl+K'], null),
  'console': (['Ctrl+J'], null),
  'folderMenu': (['F10'], null),
  'refresh': (['F5', 'Ctrl+R'], null),
  'view.folders': (['Ctrl+1'], null),
  'view.grid': (['Ctrl+2'], null),
  'hiddenFiles': (['Ctrl+H'], []),
  'navPane': (['F9'], null),
  'newTab': (['Ctrl+T'], null),
  'closeTab': (['Ctrl+W'], null),
  'reopenTab': (['Ctrl+Shift+T'], null),
  'splitView': (['Ctrl+Shift+S'], null),
  'console': (['Ctrl+J'], null),
  'nextTab': (['Ctrl+Page Down', 'Ctrl+Tab'], ['Cmd+Page Down', 'Ctrl+Tab']),
  'previousTab': (
    ['Ctrl+Page Up', 'Ctrl+Shift+Tab'],
    ['Cmd+Page Up', 'Ctrl+Shift+Tab'],
  ),
  'moveTabLeft': (['Ctrl+Shift+Page Up'], null),
  'moveTabRight': (['Ctrl+Shift+Page Down'], null),
  'tabOverview': (['Ctrl+Shift+O'], null),
  'settings': (['Ctrl+,'], null),
  'nextRegion': (['F6'], null),
  'previousRegion': (['Shift+F6'], null),
};

/// Written with signs of several keyboards.
const _others = {'iconsLarger', 'iconsSmaller', 'iconsNormal', 'keyboardHelp'};

void main() {
  test('the whole table', () {
    final tabs = {for (var n = 1; n <= 9; n++) 'tab.$n'};
    expect(
      linuxKeys.table.keys,
      unorderedEquals([..._table.keys, ..._others, ...tabs]),
    );
    for (final system in [
      TargetPlatform.windows,
      TargetPlatform.linux,
      TargetPlatform.macOS,
      TargetPlatform.iOS,
    ]) {
      final apple =
          system == TargetPlatform.macOS || system == TargetPlatform.iOS;
      List<String> words(String id) => [
        for (final k in linuxKeys.of(id)) k.words,
      ];
      debugDefaultTargetPlatformOverride = system;
      try {
        for (final MapEntry(key: id, value: (other, mac)) in _table.entries) {
          final wanted = !apple
              ? other
              : mac ??
                    [
                      for (final k in other)
                        k
                            .replaceFirst('Ctrl', 'Cmd')
                            .replaceFirst('Alt', 'Option'),
                    ];
          expect(words(id), wanted, reason: '$id on ${system.name}');
        }
        for (final id in _others) {
          expect(words(id), isNotEmpty, reason: id);
        }
        expect(words('tab.4'), [apple ? 'Option+4' : 'Alt+4']);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    }
    // In a browser its own keys are not named: `CommandKey.isBrowsers`.
    expect(linuxKeys.hidesBrowserKeys, isTrue);
  });

  testWidgets('Ctrl+I, Alt+Enter, Backspace and Ctrl+1, here and in Windows '
      'Style', (t) async {
    final client = LookClient();
    final shell = await pumpLinux(t, client: client);
    bool details() => shell.container.read(inspectorVisibleProvider);
    await shell.pane(0).navigateTo('Photos');
    shell.pane(0).selectOnly('two.txt');
    await t.pumpAndSettle();
    for (final alt in [false, true]) {
      await shell.press(alt ? _K.enter : _K.keyI, ctrl: !alt, alt: alt);
      expect(find.byType(LinuxProperties), findsOneWidget);
      expect(details(), isFalse);
      await shell.press(_K.escape);
      expect(find.byType(LinuxProperties), findsNothing);
    }
    await shell.press(_K.backspace);
    expect(shell.state(0).path, 'Photos');
    shell.container.read(windowTabsProvider.notifier).openNew();
    shell.container.read(windowTabsProvider.notifier).previous();
    await t.pumpAndSettle();
    shell.pane(0).setViewMode(ViewMode.grid);
    await shell.press(_K.digit1, ctrl: true);
    expect(shell.state(0).viewMode, ViewMode.list);
    expect(shell.container.read(windowTabsProvider).current, 0);

    await shell.use(AppLayout.explorer);
    shell.pane(0).selectOnly('two.txt');
    await t.pumpAndSettle();
    final before = details();
    await shell.press(_K.keyI, ctrl: true);
    expect(find.byType(LinuxProperties), findsNothing);
    expect(details(), !before);
    await shell.press(_K.backspace);
    expect(shell.state(0).path, '');
    expect(client.writes, isEmpty);
  }, variant: shellPlatform);

  testWidgets('Space, F10, Ctrl+S and both Delete keys', (t) async {
    final client = LookClient();
    final shell = await pumpLinux(t, client: client);
    shell.pane(0).selectOnly('a.txt');
    await t.pumpAndSettle();
    await shell.press(_K.space);
    expect(find.byType(LinuxPreview), findsOneWidget);
    await shell.press(_K.space);
    expect(find.byType(LinuxPreview), findsNothing);
    await shell.press(_K.f10);
    expect(find.text('Select items matching\u2026'), findsOneWidget);
    await shell.press(_K.escape);
    await shell.press(_K.keyS, ctrl: true);
    expect(find.text('Select items matching'), findsOneWidget);
    await shell.press(_K.escape);
    for (final shift in [false, true]) {
      shell.pane(0).selectOnly('a.txt');
      await t.pumpAndSettle();
      await shell.press(_K.delete, shift: shift);
      expect(find.widgetWithText(FilledButton, 'Delete'), findsOneWidget);
      // The focus is not on Delete.
      await shell.press(_K.enter);
      expect(client.writes, isEmpty);
      await shell.press(_K.escape);
    }
    expect(client.writes, isEmpty);
  }, variant: shellPlatform);

  testWidgets('menus and the list of keys read the table', (t) async {
    final shell = await pumpLinux(t);
    shell.pane(0).selectOnly('alpha.txt');
    await t.pumpAndSettle();
    final rows = {
      for (final r in linuxMenuRows(
        shell.scope(),
        linuxMenuGroups(LinuxMenu.item),
      ).whereType<KitMenuItem>())
        r.label: r.shortcut,
    };
    expect(rows['Open'], 'Enter');
    expect(rows['Preview'], 'Space');
    expect(rows['Delete\u2026'], 'Del');
    expect(rows['Properties'], 'Alt+Enter');
    final named = {
      for (final (_, lines) in layoutShortcuts(shell.scope()))
        for (final (keys, _) in lines) keys,
    };
    expect(named, containsAll(['Ctrl+D', 'Ctrl+S', 'F10', 'Alt+Home']));
    expect(named, isNot(contains('Backspace')));
  }, variant: shellPlatform);
}

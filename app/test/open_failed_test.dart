/// "Open with default app" and "Show in Explorer" say so when they fail, in
/// every look and from every menu.
library;

import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/os_integration.dart';
import 'package:airclone/src/state/pane_layout.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/home_screen.dart';
import 'package:airclone/src/ui/inspector_panel.dart';
import 'package:airclone/src/ui/settings_screen.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/shell_harness.dart';

class _Os extends OsIntegration {
  _Os({required this.works});
  final bool works;
  final asked = <String>[];

  @override
  Future<bool> openWithDefaultApp(String path) async {
    asked.add('open $path');
    return works;
  }

  @override
  Future<bool> revealInFileManager(String path) async {
    asked.add('show $path');
    return works;
  }
}

const _notOpened = 'Could not open the file.';
const _notShown = 'Could not open the file manager.';

void main() {
  Future<Shell> start(WidgetTester t, String layout, _Os os) async {
    final shell = await pumpShell(
      t,
      prefs: {'show_experimental_layouts': true, 'layout_desktop': layout},
      size: const Size(1400, 900),
      open: kDisk.remote,
      overrides: [osIntegrationProvider.overrideWithValue(os)],
    );
    shell.pane(0).selectOnly('alpha.txt');
    await t.pumpAndSettle();
    return shell;
  }

  for (final layout in ['airclone', 'explorer', 'mac', 'linux']) {
    testWidgets('$layout: the commands', (t) async {
      final os = _Os(works: false);
      await start(t, layout, os);
      for (final (command, says) in [
        (AppCommands.openWith, _notOpened),
        (AppCommands.reveal, _notShown),
      ]) {
        final home = t.element(find.byType(HomeScreen));
        final scope = CommandScope(home, home as WidgetRef, pane: 0);
        expect(command.applies(scope), isTrue);
        command.call(scope);
        await t.pumpAndSettle();
        expect(find.text(says), findsOneWidget, reason: command.id);
        ScaffoldMessenger.of(home).clearSnackBars();
        await t.pumpAndSettle();
      }
      expect(os.asked, ['open X:/alpha.txt', 'show X:/alpha.txt']);
    }, variant: shellPlatform);
  }

  for (final layout in ['airclone', 'explorer', 'mac', 'linux']) {
    testWidgets('$layout: with two sides it is the file of the side in use', (
      t,
    ) async {
      final os = _Os(works: false);
      final shell = await start(t, layout, os);
      shell.set(singlePaneProvider, false);
      await shell.pane(1).open(kDisk.remote, path: 'Photos');
      await t.pumpAndSettle();
      final name = shell.state(1).entries.firstWhere((f) => !f.isDir).name;
      shell.pane(1).selectOnly(name);
      shell.set(activePaneProvider, 1);
      await t.pumpAndSettle();
      final home = t.element(find.byType(HomeScreen));
      AppCommands.reveal.call(CommandScope(home, home as WidgetRef, pane: 1));
      await t.pumpAndSettle();
      expect(os.asked, ['show X:/Photos/$name']);
      expect(find.text(_notShown), findsOneWidget);
    }, variant: shellPlatform);
  }

  for (final works in [false, true]) {
    testWidgets('the menu of the old look, when it works: $works', (t) async {
      final os = _Os(works: works);
      await start(t, 'airclone', os);
      for (final (row, says) in [
        ('Open with default app', _notOpened),
        ('Show in File Explorer', _notShown),
      ]) {
        await t.tapAt(
          t.getCenter(find.text('alpha.txt').first),
          buttons: kSecondaryButton,
        );
        await t.pumpAndSettle();
        await t.tap(find.text(row));
        await t.pumpAndSettle();
        expect(find.text(says), works ? findsNothing : findsOneWidget);
        if (works) continue;
        ScaffoldMessenger.of(t.element(find.text(says))).clearSnackBars();
        await t.pumpAndSettle();
      }
      expect(os.asked, hasLength(2));
    }, variant: shellPlatform);
  }

  testWidgets('the folder of the config file, in Settings', (t) async {
    final os = _Os(works: false);
    await start(t, 'explorer', os);
    showSettingsDialog(t.element(find.byType(HomeScreen))).ignore();
    await t.pumpAndSettle();
    final button = find.byTooltip('Open containing folder');
    await t.ensureVisible(button);
    await t.pumpAndSettle();
    await t.tap(button);
    await t.pumpAndSettle();
    expect(os.asked.single, startsWith('show '));
    expect(find.text(_notShown), findsOneWidget);
  }, variant: shellPlatform);

  testWidgets('the details panel of the old look', (t) async {
    final shell = await start(t, 'airclone', _Os(works: false));
    shell.set(inspectorVisibleProvider, true);
    await t.pumpAndSettle();
    for (final (pill, says) in [
      ('Open', _notOpened),
      ('Show in folder', _notShown),
    ]) {
      await t.tap(
        find.descendant(
          of: find.byType(InspectorPanel),
          matching: find.text(pill),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text(says), findsOneWidget);
      ScaffoldMessenger.of(t.element(find.text(says))).clearSnackBars();
      await t.pumpAndSettle();
    }
  }, variant: shellPlatform);
}

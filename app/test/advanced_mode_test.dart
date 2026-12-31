/// Advanced mode is always on. The simple mode and its switch are deprecated and
/// hidden; the last group keeps them working for as long as the code is there.
library;

import 'package:airclone/src/state/advanced_mode.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/home_screen.dart';
import 'package:airclone/src/ui/settings_screen.dart';
import 'package:airclone/src/ui/transfer_options_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/shell_harness.dart';

const _commands = ['Saved tasks', 'Serve on network…', 'Mount as drive…'];

CommandScope _scope(Shell shell) {
  final home = shell.tester.element(find.byType(HomeScreen));
  return CommandScope(home, home as WidgetRef);
}

Future<void> _openPalette(WidgetTester t, Shell shell) async {
  AppCommands.palette.call(_scope(shell));
  await t.pumpAndSettle();
}

Future<void> _closePalette(WidgetTester t) async {
  await t.sendKeyEvent(LogicalKeyboardKey.escape);
  await t.pumpAndSettle();
}

Future<void> _settings(WidgetTester t) async {
  showSettingsDialog(t.element(find.byType(HomeScreen)));
  await t.pumpAndSettle();
}

Future<void> _transfer(WidgetTester t) async {
  showTransferOptionsDialog(
    t.element(find.byType(HomeScreen)),
    fromLabel: 'work:',
    toLabel: 'box:',
    isRunNow: true,
  ).ignore();
  await t.pumpAndSettle();
}

/// Rows of Settings that the simple mode leaves out.
final _rows = ['Concurrent transfers', 'Engine flags', 'Media capabilities'];

void main() {
  for (final stored in [null, false, true]) {
    testWidgets('stored $stored: it is on, and there is no switch', (t) async {
      final prefs = {'advanced_mode': ?stored};
      final shell = await pumpShell(t, prefs: prefs);
      await _openPalette(t, shell);
      for (final command in _commands) {
        expect(find.text(command), findsOneWidget, reason: command);
      }
      await _closePalette(t);
      await _settings(t);
      expect(find.text('Advanced mode'), findsNothing);
      for (final row in _rows) {
        expect(find.text(row), findsOneWidget);
      }
      // Nothing turns it off, and what was stored stays as it was.
      final mode = shell.container.read(advancedModeProvider.notifier);
      await mode.set(false);
      expect(shell.container.read(advancedModeProvider), isTrue);
      final p = await SharedPreferences.getInstance();
      expect(p.get('advanced_mode'), stored);
    }, variant: shellPlatform);
  }

  testWidgets('Serve with an engine that offers no protocol says so', (
    t,
  ) async {
    final shell = await pumpShell(t);
    await _openPalette(t, shell);
    final serve = find.text('Serve on network…');
    await t.ensureVisible(serve);
    await t.pumpAndSettle();
    await t.tap(serve);
    await t.pumpAndSettle();
    expect(find.textContaining('cannot start a server'), findsOneWidget);
    expect(t.takeException(), isNull);
  }, variant: shellPlatform);

  testWidgets('Two-way is offered, and says what it does', (t) async {
    await pumpShell(t);
    await _transfer(t);
    await t.tap(find.text('Two-way sync'));
    await t.pumpAndSettle();
    expect(find.textContaining('deletions go both ways'), findsOneWidget);
    expect(find.textContaining('Airclone asks before'), findsOneWidget);
  }, variant: shellPlatform);

  group('the simple mode', () {
    final overrides = <Override>[
      advancedModeSwitchProvider.overrideWithValue(true),
    ];

    testWidgets('is what one starts in, and the switch ends it', (t) async {
      final shell = await pumpShell(t, overrides: overrides);
      await _openPalette(t, shell);
      for (final command in _commands) {
        expect(find.text(command), findsNothing, reason: command);
      }
      await _closePalette(t);
      await _settings(t);
      expect(find.text('Advanced mode'), findsOneWidget);
      for (final row in _rows) {
        expect(find.text(row), findsNothing);
      }
      await t.tap(
        find.descendant(
          of: find
              .ancestor(
                of: find.text('Advanced mode'),
                matching: find.byType(Row),
              )
              .first,
          matching: find.byType(Switch),
        ),
      );
      await t.pumpAndSettle();
      expect(shell.container.read(advancedModeProvider), isTrue);
      for (final row in _rows) {
        expect(find.text(row), findsOneWidget);
      }
      final p = await SharedPreferences.getInstance();
      expect(p.get('advanced_mode'), isTrue);
    }, variant: shellPlatform);

    testWidgets('has what was stored', (t) async {
      final shell = await pumpShell(
        t,
        prefs: {'advanced_mode': true},
        overrides: overrides,
      );
      expect(shell.container.read(advancedModeProvider), isTrue);
      await _openPalette(t, shell);
      expect(find.text('Mount as drive…'), findsOneWidget);
    }, variant: shellPlatform);

    testWidgets('leaves out Two-way', (t) async {
      await pumpShell(t, overrides: overrides);
      await _transfer(t);
      expect(find.text('Sync'), findsOneWidget);
      expect(find.text('Two-way sync'), findsNothing);
    }, variant: shellPlatform);
  });
}

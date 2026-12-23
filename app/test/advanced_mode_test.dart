/// Advanced mode is always on. The simple mode and its switch are deprecated and
/// hidden; the last group keeps them working for as long as the code is there.
library;

import 'package:airclone/src/state/advanced_mode.dart';
import 'package:airclone/src/ui/home_screen.dart';
import 'package:airclone/src/ui/settings_screen.dart';
import 'package:airclone/src/ui/transfer_options_dialog.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind, kSecondaryButton;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/shell_harness.dart';

const _buttons = ['Saved tasks', 'Serve / Share on LAN', 'Mount as a drive'];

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
      for (final button in _buttons) {
        expect(find.byTooltip(button), findsOneWidget);
      }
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
    await pumpShell(t);
    await t.tap(find.byTooltip('Serve / Share on LAN'));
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

  testWidgets('a file menu longer than the window can be scrolled', (t) async {
    final shell = await pumpShell(t, size: const Size(1280, 800));
    shell.set(jobsDockExpandedProvider, false);
    t.view.physicalSize = const Size(1280, 320);
    await t.pumpAndSettle();
    await t.tapAt(
      t.getCenter(find.text('Photos')),
      buttons: kSecondaryButton,
      kind: PointerDeviceKind.mouse,
    );
    await t.pumpAndSettle();
    expect(find.text('Set as sync source'), findsOneWidget);
    await t.ensureVisible(find.text('Delete'));
    await t.pumpAndSettle();
    expect(find.text('Delete').hitTestable(), findsOneWidget);
    expect(t.takeException(), isNull);
  }, variant: shellPlatform);

  group('the simple mode', () {
    final overrides = <Override>[
      advancedModeSwitchProvider.overrideWithValue(true),
    ];

    testWidgets('is what one starts in, and the switch ends it', (t) async {
      final shell = await pumpShell(t, overrides: overrides);
      for (final button in _buttons) {
        expect(find.byTooltip(button), findsNothing);
      }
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
      expect(find.byTooltip('Mount as a drive'), findsOneWidget);
    }, variant: shellPlatform);

    testWidgets('leaves out Two-way', (t) async {
      await pumpShell(t, overrides: overrides);
      await _transfer(t);
      expect(find.text('Sync'), findsOneWidget);
      expect(find.text('Two-way sync'), findsNothing);
    }, variant: shellPlatform);
  });
}

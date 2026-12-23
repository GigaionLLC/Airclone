/// The keys the Explorer layout got from its key table, pressed in the real
/// window: each does what the menu row that names it does.
library;

import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/commands/primary_key.dart';
import 'package:airclone/src/ui/home_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/shell_harness.dart';

Future<Shell> _pump(WidgetTester t) async {
  final shell = await pumpShell(
    t,
    prefs: {'show_experimental_layouts': true, 'layout_desktop': 'explorer'},
  );
  await t.tap(find.text('alpha.txt'));
  await t.pumpAndSettle(const Duration(milliseconds: 400));
  expect(shell.state(0).selected, {'alpha.txt'});
  return shell;
}

CommandScope _scope(WidgetTester t) {
  final home = t.element(find.byType(HomeScreen));
  return CommandScope(home, home as WidgetRef);
}

Future<void> _press(WidgetTester t, CommandKey k) async {
  final held = [
    if (k.primary)
      isAppleKeys
          ? LogicalKeyboardKey.metaLeft
          : LogicalKeyboardKey.controlLeft,
    if (k.control) LogicalKeyboardKey.controlLeft,
    if (k.alt) LogicalKeyboardKey.altLeft,
    if (k.shift) LogicalKeyboardKey.shiftLeft,
  ];
  for (final m in held) {
    await t.sendKeyDownEvent(m);
  }
  await t.sendKeyEvent(k.trigger);
  for (final m in held.reversed) {
    await t.sendKeyUpEvent(m);
  }
  await t.pumpAndSettle();
}

final _both = TargetPlatformVariant({
  TargetPlatform.windows,
  TargetPlatform.macOS,
});

void main() {
  testWidgets('a view key shows the view its row in the View menu names', (
    t,
  ) async {
    await _pump(t);
    final spec = _scope(t).spec;
    var keys = 0;
    for (final c in AppCommands.views.reversed) {
      for (final k in spec.keys.of(c.id)) {
        await _press(t, k);
        expect(c.isOn!(_scope(t)), isTrue, reason: '${c.id} $k');
        expect(
          AppCommands.views.where((v) => v.isIn(spec) && v.isOn!(_scope(t))),
          [c],
        );
        keys++;
      }
    }
    expect(keys, 8);
  }, variant: _both);

  testWidgets('every Delete key asks, and deletes nothing by itself', (
    t,
  ) async {
    final shell = await _pump(t);
    for (final k in _scope(t).spec.keys.of('delete')) {
      await _press(t, k);
      expect(find.textContaining('alpha.txt'), findsWidgets);
      expect(find.widgetWithText(TextButton, 'Cancel'), findsOneWidget);
      await t.tap(find.widgetWithText(TextButton, 'Cancel'));
      await t.pumpAndSettle();
      expect(shell.client.writes, isEmpty, reason: '$k');
      expect(shell.state(0).selected, {'alpha.txt'});
    }
  }, variant: _both);

  testWidgets('search and refresh keys', (t) async {
    final shell = await _pump(t);
    final spec = _scope(t).spec;
    for (final k in spec.keys.of('refresh')) {
      shell.client.calls.clear();
      await _press(t, k);
      expect(shell.client.sent('operations/list'), hasLength(1), reason: '$k');
    }
    final box = shell.container.read(paneFilterFocusProvider(0));
    for (final k in spec.keys.of('search')) {
      expect(box.hasFocus, isFalse);
      await _press(t, k);
      expect(box.hasFocus, isTrue, reason: '$k');
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
    }
    await _press(t, spec.keys.of('search').first);
    // In the search box they never touch the files.
    await t.enterText(find.byType(EditableText).first, 'a');
    for (final k in spec.keys.of('delete')) {
      await _press(t, k);
      expect(find.widgetWithText(TextButton, 'Cancel'), findsNothing);
    }
    expect(shell.client.writes, isEmpty);
  }, variant: _both);

  testWidgets('a key for a part it does not have does nothing', (t) async {
    final shell = await _pump(t);
    final before = shell.state(0);
    for (final k in _scope(t).spec.keys.of('previewPane')) {
      await _press(t, k);
    }
    expect(shell.state(0), same(before));
    expect(t.takeException(), isNull);
  }, variant: _both);
}

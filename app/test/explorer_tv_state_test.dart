/// The television form of the Explorer layout when things change under the
/// remote control: a selection that is left for a moment, an engine that stops,
/// a console, a key that is held too long.
library;

import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/ui/console_pane.dart';
import 'package:airclone/src/ui/engine_gate.dart';
import 'package:airclone/src/ui/explorer/explorer_details_pane.dart';
import 'package:airclone/src/ui/explorer/explorer_tv_menu.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/tv_remote.dart';

void _test(String name, Future<void> Function(TvRemote r) body) =>
    testWidgets(name, (t) async {
      await body(await TvRemote.start(t, prefs: {'advanced_mode': true}));
      await endTv(t);
    }, variant: tvPlatform);

Future<void> _openWork(TvRemote r) async {
  await r.left();
  await r.goTo('work');
  await r.ok();
  expect(r.pane.remote?.name, 'work');
}

void main() {
  _test('looking at one more file keeps what was selected', (r) async {
    await _openWork(r);
    await r.goTo('Meeting notes 1.md');
    await r.menu();
    await r.goTo('Select');
    await r.ok();
    await r.down();
    await r.ok();
    const both = {'Meeting notes 1.md', 'Meeting notes 2.md'};
    expect(r.pane.selected, both);
    await r.down();
    await r.menu();
    await r.goTo('Properties');
    await r.ok();
    expect(find.byType(ExplorerDetailsPane), findsOneWidget);
    expect(r.pane.selected, {'Meeting notes 3.md'});
    await r.back();
    expect(find.byType(ExplorerDetailsPane), findsNothing);
    expect(r.pane.selected, both);
    expect(r.at, startsWith('Meeting notes 3.md'));
    // OK still adds to it.
    await r.ok();
    expect(r.pane.selected, {...both, 'Meeting notes 3.md'});
    await r.back();
    expect(r.pane.selected, isEmpty);
  });

  _test('a held Left closes a menu and stays with the files', (r) async {
    await _openWork(r);
    await r.goTo('Budget');
    await r.menu();
    expect(find.byType(ExplorerTvMenuPanel), findsOneWidget);
    await r.t.sendKeyDownEvent(LogicalKeyboardKey.arrowLeft);
    for (var i = 0; i < 10; i++) {
      await r.t.pump(const Duration(milliseconds: 50));
      await r.t.sendKeyRepeatEvent(LogicalKeyboardKey.arrowLeft);
    }
    await r.t.sendKeyUpEvent(LogicalKeyboardKey.arrowLeft);
    await r.settle();
    expect(find.byType(ExplorerTvMenuPanel), findsNothing);
    expect(r.at, startsWith('Budget'));
    await r.left();
    expect(r.at, startsWith('work'));
  });

  _test('an engine that stops can be started again', (r) async {
    await _openWork(r);
    await r.goTo('Budget');
    final engine = r.container.read(engineControllerProvider.notifier);
    final running = r.container.read(engineControllerProvider);
    // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
    void become(EngineUi to) => engine.state = to;
    become(const EngineUi(phase: EnginePhase.error, message: 'It stopped'));
    await r.settle();
    expect(find.byType(EngineGate), findsOneWidget);
    r.expectFocus('with the engine down');
    expect(
      FocusManager.instance.primaryFocus!.context!
          .findAncestorWidgetOfExactType<EngineGate>(),
      isNotNull,
    );
    await r.left();
    await r.right();
    become(running);
    await r.settle();
    expect(find.byType(EngineGate), findsNothing);
    r.expectFocus('with the engine back');
    expect(r.pane.remote?.name, 'work');
  });

  _test('a console can be left with the arrows and with Back', (r) async {
    await _openWork(r);
    await r.goTo('More');
    await r.ok();
    // Past the rows that open more of them.
    for (var i = 0; i < 30 && r.at != 'New console tab'; i++) {
      await r.down();
    }
    expect(r.at, 'New console tab');
    await r.ok();
    expect(find.byType(ConsolePane), findsOneWidget);
    final reached = <String>{};
    for (final key in [
      LogicalKeyboardKey.arrowUp,
      LogicalKeyboardKey.arrowLeft,
      LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.arrowLeft,
      LogicalKeyboardKey.arrowUp,
      LogicalKeyboardKey.arrowLeft,
      LogicalKeyboardKey.arrowLeft,
    ]) {
      await r.press(key);
      reached.add(r.at);
    }
    expect(reached.where((a) => a != 'a text field'), isNotEmpty);
    expect(await r.back(), isTrue);
    expect(find.byType(ConsolePane), findsNothing);
    expect(r.container.read(windowTabsProvider).tabs, hasLength(1));
    expect(r.pane.remote?.name, 'work');
  });
}

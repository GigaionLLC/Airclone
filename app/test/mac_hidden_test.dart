/// Hidden files in macOS Style: not shown, counted, and never part of anything
/// that is done to "all" files or to the next one.
library;

import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/layout_options.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/commands/entry_target.dart';
import 'package:airclone/src/ui/mac/mac_column.dart';
import 'package:airclone/src/ui/mac/mac_entries.dart';
import 'package:airclone/src/ui/mac/mac_keys.dart';
import 'package:airclone/src/ui/mac/mac_message.dart';
import 'package:airclone/src/ui/mac/mac_quick_look.dart';
import 'package:airclone/src/ui/mac/mac_region.dart';
import 'package:airclone/src/ui/mac/mac_status_bar.dart';
import 'package:airclone/src/ui/mac/mac_touch_select.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/mac_files.dart';
import 'support/mac_rig.dart';
import 'support/mac_touch_rig.dart';
import 'support/shell_harness.dart';
import 'support/tv_remote.dart';

typedef _K = LogicalKeyboardKey;

const _hide = {'layout_options_v1': '{"hiddenItems":false}'};

/// Hidden ones first, last and between the others, and one in every folder.
FilesClient _client() => FilesClient()
  ..folders = {
    '': [
      file('.cache', dir: true),
      file('Archive', dir: true),
      file('Photos', dir: true),
      file('.env', size: 1),
      file('alpha.pdf', size: 300),
      file('beta.txt', size: 20),
      file('.zshrc', size: 1),
    ],
    '.cache': [file('.cache/one.txt')],
    'Photos': [
      file('Photos/.nomedia'),
      file('Photos/.a.jpg'),
      file('Photos/one.jpg'),
      file('Photos/two.jpg'),
    ],
    'Archive': [file('Archive/.keep'), file('Archive/.old', dir: true)],
    'Archive/.old': [],
  };

const _shown = ['Archive', 'Photos', 'alpha.pdf', 'beta.txt'];

/// Everything the engine was asked to take away.
List<Object?> _gone(Shell shell) => [
  for (final (m, p) in shell.client.calls)
    if (m == 'operations/deletefile' || m == 'operations/purge') p['remote'],
];

/// The large picture of the gallery goes on loading: nobody answers it.
Future<void> _rest(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _press(
  WidgetTester t,
  _K key, {
  bool ctrl = false,
  bool shift = false,
}) async {
  if (ctrl) await t.sendKeyDownEvent(_K.controlLeft);
  if (shift) await t.sendKeyDownEvent(_K.shiftLeft);
  await t.sendKeyEvent(key);
  if (shift) await t.sendKeyUpEvent(_K.shiftLeft);
  if (ctrl) await t.sendKeyUpEvent(_K.controlLeft);
  await _rest(t);
}

Future<void> _agree(WidgetTester t) async {
  await t.tap(find.widgetWithText(FilledButton, 'Delete'));
  await _rest(t);
}

String _status(WidgetTester t) => t
    .widget<Text>(
      find
          .descendant(
            of: find.byType(MacStatusBar),
            matching: find.byType(Text),
          )
          .first,
    )
    .data!;

/// The names on screen, in any view.
Set<String> _names(WidgetTester t) => {
  for (final w in t.widgetList(
    find.byWidgetPredicate((w) => w is MacItemSemantics || w is MacColumnRow),
  ))
    if (w is MacItemSemantics)
      w.item.file.name
    else
      (w as MacColumnRow).file.name,
};

/// The name of the one entry that is selected.
String _picked(Shell shell) =>
    selectionGroups(shell.state(0)).single.files.single.name;

const _views = [
  ViewMode.tree,
  ViewMode.grid,
  ViewMode.columns,
  ViewMode.gallery,
];

Future<Shell> _pump(
  WidgetTester t,
  ViewMode view, {
  Map<String, Object> prefs = _hide,
}) async {
  final shell = await pumpMac(t, client: _client(), prefs: prefs);
  shell.pane(0).setViewMode(view);
  await _rest(t);
  macFocusFiles(shell.scope().ref);
  await _rest(t);
  return shell;
}

void main() {
  for (final view in _views) {
    group(view.name, () {
      testWidgets('Select All and Delete take what is on screen', (t) async {
        final shell = await _pump(t, view);
        expect(_names(t), _shown.toSet());
        expect(_status(t), startsWith('4 items, 3 hidden'));
        await _press(t, _K.keyA, ctrl: true);
        expect(shell.state(0).selectionCount, 4);
        expect(_status(t), startsWith('4 of 4 selected, 3 hidden'));
        await _press(t, _K.delete);
        expect(_gone(shell), isEmpty);
        await _agree(t);
        expect(_gone(shell), unorderedEquals(_shown));
      }, variant: shellPlatform);

      testWidgets('the keys show them, and hiding them lets them go', (
        t,
      ) async {
        final shell = await _pump(t, view);
        await _press(t, _K.period, ctrl: true, shift: true);
        expect(_names(t), {..._shown, '.cache', '.env', '.zshrc'});
        expect(_status(t), isNot(contains('hidden')));
        await _press(t, _K.keyA, ctrl: true);
        expect(shell.state(0).selectionCount, 7);
        await _press(t, _K.period, ctrl: true, shift: true);
        expect(shell.state(0).selectionCount, 4);
        expect(_names(t), _shown.toSet());
        await _press(t, _K.delete);
        await _agree(t);
        expect(_gone(shell), unorderedEquals(_shown));
      }, variant: shellPlatform);

      testWidgets('one that is hidden while selected is not deleted', (
        t,
      ) async {
        final shell = await _pump(t, view, prefs: const {});
        shell.pane(0).selectOnly('.env');
        await _rest(t);
        await _press(t, _K.period, ctrl: true, shift: true);
        expect(shell.state(0).hasSelection, isFalse);
        await _press(t, _K.delete);
        expect(find.widgetWithText(FilledButton, 'Delete'), findsNothing);
        expect(_gone(shell), isEmpty);
      }, variant: shellPlatform);

      testWidgets('typing and the arrow keys pass them by', (t) async {
        final shell = await _pump(t, view);
        await t.sendKeyEvent(_K.period, character: '.');
        await t.pump(const Duration(milliseconds: 100));
        await t.sendKeyEvent(_K.keyE, character: 'e');
        await t.pump(const Duration(seconds: 2));
        expect(shell.state(0).hasSelection, isFalse);
        final next = view == ViewMode.tree || view == ViewMode.columns
            ? _K.arrowDown
            : _K.arrowRight;
        final seen = <String>[];
        for (var i = 0; i < 6; i++) {
          await _press(t, next);
          seen.add(_picked(shell));
        }
        expect(seen.toSet(), everyElement(isIn(_shown)));
        expect(seen.last, 'beta.txt');
      }, variant: shellPlatform);

      testWidgets('Quick Look goes on to files that are shown', (t) async {
        final shell = await _pump(t, view);
        await shell.pane(0).goTo(kDrive, 'Photos');
        await _rest(t);
        final s = shell.state(0);
        s.viewMode.byPath
            ? shell.pane(0).selectTreeOnly('Photos/one.jpg')
            : shell.pane(0).selectOnly('one.jpg');
        await _rest(t);
        await _press(t, _K.space);
        final panel = find.byType(MacQuickLookPanel);
        expect(panel, findsOneWidget);
        expect(
          find.descendant(of: panel, matching: find.text('one.jpg')),
          findsWidgets,
        );
        final (back, on) = view == ViewMode.tree || view == ViewMode.columns
            ? (_K.arrowUp, _K.arrowDown)
            : (_K.arrowLeft, _K.arrowRight);
        // Before it are only hidden ones, and after it one file.
        for (final (key, name) in [
          (back, 'one.jpg'),
          (on, 'two.jpg'),
          (on, 'two.jpg'),
        ]) {
          await t.sendKeyEvent(key);
          await t.pump(const Duration(milliseconds: 400));
          expect(
            find.descendant(of: panel, matching: find.text(name)),
            findsWidgets,
            reason: '$key',
          );
        }
        await _press(t, _K.space);
      }, variant: shellPlatform);
    });
  }

  testWidgets('a folder with nothing else says so, and can show them', (
    t,
  ) async {
    for (final view in _views) {
      final shell = await _pump(t, view);
      await shell.pane(0).goTo(kDrive, 'Archive');
      await t.pumpAndSettle();
      expect(find.text('2 hidden items'), findsOneWidget, reason: view.name);
      expect(find.text('Empty folder'), findsNothing);
      expect(_status(t), startsWith('0 items, 2 hidden'));
      await t.tap(find.widgetWithText(OutlinedButton, 'Show hidden files'));
      await t.pumpAndSettle();
      expect(_names(t), containsAll(['.keep', '.old']), reason: view.name);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 10));
    }
  }, variant: shellPlatform);

  testWidgets('below an open folder too, and those are counted', (t) async {
    final shell = await _pump(t, ViewMode.tree);
    await shell.pane(0).expandNode('Photos');
    await t.pumpAndSettle();
    expect(_names(t), {..._shown, 'one.jpg', 'two.jpg'});
    expect(_status(t), startsWith('6 items, 5 hidden'));
    await shell.press(_K.keyA, ctrl: true);
    await shell.press(_K.delete);
    await _agree(t);
    expect(_gone(shell).where((p) => '$p'.contains('.nomedia')), isEmpty);
    expect(_gone(shell).where((p) => '$p'.startsWith('.')), isEmpty);
  }, variant: shellPlatform);

  testWidgets('a column beside the open one', (t) async {
    final shell = await _pump(t, ViewMode.columns);
    shell.pane(0).clickInColumns('Photos');
    await t.pumpAndSettle();
    expect(_names(t), {..._shown, 'one.jpg', 'two.jpg'});
    expect(_status(t), startsWith('1 selected in work, 2 hidden in Photos'));
  }, variant: shellPlatform);

  testWidgets('a search leaves them out and says how many', (t) async {
    final shell = await _pump(t, ViewMode.tree);
    shell.pane(0)
      ..setFilter('a')
      ..setSearchScope(SearchScope.subfolders);
    await t.pumpAndSettle();
    expect(shell.state(0).search.leftOut, greaterThan(0));
    final n = shell.state(0).search.leftOut;
    expect(_names(t).where((n) => n.startsWith('.')), isEmpty);
    expect(_status(t), contains(', $n hidden'));
    // Nothing but hidden ones match.
    shell.pane(0).setFilter('zshrc');
    await t.pumpAndSettle();
    expect(find.text('Nothing found'), findsOneWidget);
    expect(find.textContaining('1 hidden item is not shown'), findsOneWidget);
  }, variant: shellPlatform);

  testWidgets('a hidden folder that was folded out goes with all it has', (
    t,
  ) async {
    final shell = await _pump(t, ViewMode.tree, prefs: const {});
    await shell.pane(0).expandNode('.cache');
    await t.pumpAndSettle();
    shell.pane(0).selectTreeOnly('.cache/one.txt');
    await t.pumpAndSettle();
    expect(_names(t), contains('one.txt'));
    await shell.press(_K.period, ctrl: true, shift: true);
    expect(_names(t), _shown.toSet());
    expect(shell.state(0).hasSelection, isFalse);
    expect(_status(t), startsWith('4 items, 3 hidden'));
  }, variant: shellPlatform);

  testWidgets('a name that is taken by a hidden file is refused', (t) async {
    final shell = await _pump(t, ViewMode.tree);
    shell.pane(0).selectOnly('beta.txt');
    await t.pumpAndSettle();
    await shell.press(_K.f2);
    await t.enterText(find.byType(EditableText).last, '.env');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(shell.client.writes, isEmpty);
    expect(find.textContaining('hidden file named ".env"'), findsWidgets);
  }, variant: shellPlatform);

  testWidgets('shown, they are paler', (t) async {
    await _pump(t, ViewMode.tree, prefs: const {});
    for (final w in t.widgetList<MacItemSemantics>(
      find.byType(MacItemSemantics),
    )) {
      expect(w.item.faded, w.item.file.name.startsWith('.'));
    }
  }, variant: shellPlatform);

  testWidgets('the menu has the switch, with how many are here', (t) async {
    final shell = await _pump(t, ViewMode.tree);
    final c = MoreCommands.hiddenItems;
    expect(c.isIn(shell.scope().spec), isTrue);
    expect(c.label(shell.scope()), 'Show hidden files (3 here)');
    expect(c.isOn!(shell.scope()), isFalse);
    // One switch, not two that say the same.
    expect(AppCommands.hiddenItems.isIn(shell.scope().spec), isFalse);
    expect(macKeys.wordsOf(c.id), ['Ctrl+Shift+.']);
  }, variant: shellPlatform);

  testWidgets('the keys work with the sign that Shift makes of the dot', (
    t,
  ) async {
    await t.sendKeyDownEvent(_K.controlLeft);
    await t.sendKeyDownEvent(_K.shiftLeft);
    const press = KeyDownEvent(
      logicalKey: _K.greater,
      physicalKey: PhysicalKeyboardKey.period,
      timeStamp: Duration.zero,
    );
    expect(
      macKeys
          .of(MoreCommands.hiddenItems.id)
          .any((k) => k.accepts(press, HardwareKeyboard.instance)),
      isTrue,
    );
    await t.sendKeyUpEvent(_K.shiftLeft);
    await t.sendKeyUpEvent(_K.controlLeft);
  });

  testWidgets('on a phone the files end with how many are not shown', (
    t,
  ) async {
    final shell = await pumpMacTouch(t, client: _client(), prefs: _hide);
    expect(namesOf(t), _shown);
    expect(find.text('3 hidden items are not shown'), findsOneWidget);
    MacTouchCommands.select.call(shell.scope());
    await t.pumpAndSettle();
    shell.pane(0).selectAll();
    await t.pumpAndSettle();
    expect(shell.state(0).selected, _shown.toSet());
    macStopPicking(shell.scope().ref, 0);
    await t.pumpAndSettle();
    await shell.pane(0).goTo(kDrive, 'Archive');
    await t.pumpAndSettle();
    // The message says it, once.
    expect(find.text('2 hidden items'), findsOneWidget);
    expect(find.textContaining('not shown'), findsNothing);
    expect(MacTouchCommands.select.blocked(shell.scope()), isNotNull);
    expect(find.byType(MacMessage), findsOneWidget);
  }, variant: shellPlatform);

  testWidgets('on a television', (t) async {
    final r = await TvRemote.start(t, layout: AppLayout.mac, prefs: _hide);
    r.client.folders = _client().folders;
    await r.left();
    await r.goTo('work');
    await r.ok();
    expect(find.textContaining('3 hidden'), findsOneWidget);
    expect(find.text('.env'), findsNothing);
    await r.menu();
    await r.goTo('This Folder');
    await r.ok();
    await r.goTo('View');
    await r.ok();
    await r.goTo('Show Hidden Files (3 here)');
    await r.ok();
    expect(r.container.read(layoutOptionsProvider).hiddenItems, isTrue);
    expect(find.text('.env'), findsOneWidget);
    await endTv(t);
  }, variant: tvPlatform);
}

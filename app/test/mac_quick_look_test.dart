/// Quick Look in the macOS Style layout: it follows what is selected, in every
/// view and without the preview pane, and what is deleted in it is the one it
/// shows.
library;

import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/folder_outcome.dart';
import 'package:airclone/src/state/shell_layout.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/commands/entry_target.dart';
import 'package:airclone/src/ui/mac/mac_button.dart';
import 'package:airclone/src/ui/mac/mac_quick_look.dart';
import 'package:airclone/src/ui/mac/mac_style.dart';
import 'package:airclone/src/ui/preview_dialog.dart';
import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/mac_look_client.dart';
import 'support/mac_rig.dart';
import 'support/shell_harness.dart';

const _space = LogicalKeyboardKey.space;

final _panel = find.byType(MacQuickLookPanel);

/// The name on the panel, and what file it has open.
bool _names(String name) => find
    .descendant(
      of: _panel,
      matching: find.byWidgetPredicate(
        (w) => w is Text && w.semanticsLabel == name,
      ),
    )
    .evaluate()
    .isNotEmpty;

Iterable<String> _open(WidgetTester t) => [
  for (final w in t.widgetList<PreviewContent>(
    find.descendant(of: _panel, matching: find.byType(PreviewContent)),
  ))
    w.file.name,
];

Future<Shell> _start(
  WidgetTester t, {
  LookClient? client,
  String select = 'a.txt',
}) async {
  final shell = await pumpMac(t, client: client ?? LookClient());
  shell.pane(0).selectOnly(select);
  await keyboardInWindow(t);
  return shell;
}

Future<void> _agree(WidgetTester t) async {
  await t.tap(find.widgetWithText(FilledButton, 'Delete'));
  await t.pumpAndSettle();
}

List<Object?> _deleted(Shell shell) => [
  for (final (m, p) in shell.client.calls)
    if (m == 'operations/deletefile' || m == 'operations/purge')
      (p['fs'], p['remote']),
];

void main() {
  testWidgets('it follows the selection in all four views, without the preview '
      'pane', (t) async {
    final shell = await _start(t);
    expect(shell.container.read(previewPaneVisibleProvider), isFalse);
    for (final mode in [
      ViewMode.list,
      ViewMode.grid,
      ViewMode.columns,
      ViewMode.gallery,
    ]) {
      shell.pane(0).setViewMode(mode);
      shell.pane(0).selectOnly('a.txt');
      await keyboardInWindow(t);
      await shell.press(_space);
      expect(_names('a.txt'), isTrue, reason: '$mode');
      expect(_open(t), ['a.txt']);
      shell.pane(0).selectOnly('c.txt');
      await t.pump();
      expect(_names('c.txt'), isTrue, reason: '$mode');
      await t.pump(MacStyle.keyWait);
      await t.pumpAndSettle();
      expect(_open(t), ['c.txt']);
      // A folder and a kind without a preview have a card.
      for (final name in ['Photos', 'd.bin']) {
        shell.pane(0).selectOnly(name);
        await t.pumpAndSettle();
        expect(_names(name), isTrue, reason: '$mode $name');
        expect(_open(t), isEmpty);
      }
      await shell.press(LogicalKeyboardKey.escape);
      expect(_panel, findsNothing);
      expect(shell.state(0).hasSelection, isTrue);
    }
    expect(t.takeException(), isNull);
  }, variant: shellPlatform);

  testWidgets('a file in a folded-out folder is the one in that folder', (
    t,
  ) async {
    final client = LookClient();
    final shell = await _start(t, client: client);
    await shell.pane(0).toggleExpand('Photos');
    shell.pane(0).selectTreeOnly('Photos/two.txt');
    await t.pumpAndSettle();
    await shell.press(_space);
    expect(client.looked, ['Photos/two.txt']);
    await shell.press(LogicalKeyboardKey.delete);
    await _agree(t);
    expect(_deleted(shell), [('work:', 'Photos/two.txt')]);
    // And the other one there is next.
    expect(shell.state(0).tree.selected, {'Photos/one.txt'});
    expect(_names('one.txt'), isTrue);
  }, variant: shellPlatform);

  testWidgets('Space opens once and closes once, also with a button focused', (
    t,
  ) async {
    final shell = await _start(t);
    // Held down: it does not flicker.
    await t.sendKeyDownEvent(_space);
    await t.sendKeyRepeatEvent(_space);
    await t.sendKeyRepeatEvent(_space);
    await t.sendKeyUpEvent(_space);
    await t.pumpAndSettle();
    expect(_panel, findsOneWidget);
    final list = shell.state(0).viewMode;
    final button = find.byWidgetPredicate(
      (w) => w is MacToolbarButton && w.label == 'Icons',
    );
    Focus.of(
      t.element(
        find.descendant(of: button, matching: find.byType(Container)).first,
      ),
    ).requestFocus();
    await t.pumpAndSettle();
    await shell.press(_space);
    expect(_panel, findsNothing);
    expect(shell.state(0).viewMode, list, reason: 'the button was not pressed');
    // Closed, Space is for the button, and does not open Quick Look as well.
    await shell.press(_space);
    expect(_panel, findsNothing);
    expect(shell.state(0).viewMode, ViewMode.grid);
  }, variant: shellPlatform);

  testWidgets('holding Down loads one file', (t) async {
    final client = LookClient({
      '': [for (var i = 0; i < 20; i++) LookClient.entry('n$i.txt')],
    });
    final shell = await _start(t, client: client, select: 'n0.txt');
    await shell.press(_space);
    expect(client.looked, ['n0.txt']);
    for (var i = 1; i < 20; i++) {
      shell.pane(0).selectOnly('n$i.txt');
      await t.pump(const Duration(milliseconds: 33));
      expect(_names('n$i.txt'), isTrue);
    }
    expect(client.looked, ['n0.txt']);
    await t.pump(MacStyle.keyWait);
    await t.pumpAndSettle();
    expect(client.looked, ['n0.txt', 'n19.txt']);
  }, variant: shellPlatform);

  testWidgets('several: the arrows stay within them, and Delete takes the one '
      'that is shown', (t) async {
    final shell = await _start(t);
    shell.pane(0).setViewMode(ViewMode.grid);
    shell.pane(0).setSelection({'a.txt', 'c.txt', 'd.bin'});
    await t.pumpAndSettle();
    await shell.press(_space);
    expect(_names('a.txt'), isTrue);
    expect(find.text('1 of 3'), findsOneWidget);
    for (final (key, name) in [
      (LogicalKeyboardKey.arrowRight, 'c.txt'),
      (LogicalKeyboardKey.arrowDown, 'd.bin'),
      (LogicalKeyboardKey.arrowRight, 'd.bin'),
      (LogicalKeyboardKey.arrowLeft, 'c.txt'),
    ]) {
      await shell.press(key);
      expect(_names(name), isTrue, reason: name);
      expect(shell.state(0).selectionCount, 3);
    }
    await shell.press(LogicalKeyboardKey.delete);
    expect(find.textContaining('c.txt'), findsWidgets);
    await _agree(t);
    expect(_deleted(shell), [('work:', 'c.txt')]);
    expect(shell.state(0).selected, {'a.txt', 'd.bin'});
    expect(_names('d.bin'), isTrue);
    expect(find.text('2 of 2'), findsOneWidget);
  }, variant: shellPlatform);

  testWidgets('Delete asks, then the next one is shown and selected', (
    t,
  ) async {
    final shell = await _start(t, select: 'b.txt');
    await shell.press(_space);
    await shell.press(LogicalKeyboardKey.delete);
    // No is no.
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(_names('b.txt'), isTrue);
    expect(shell.client.writes, isEmpty);

    await shell.press(LogicalKeyboardKey.delete, ctrl: true);
    // What is selected by the time of the answer does not change the question.
    shell.pane(0).selectOnly('a.txt');
    await t.pumpAndSettle();
    await _agree(t);
    expect(_deleted(shell), [('work:', 'b.txt')]);
    expect(_names('a.txt'), isTrue);

    await shell.press(LogicalKeyboardKey.delete);
    await _agree(t);
    expect(_deleted(shell).last, ('work:', 'a.txt'));
    expect(_names('c.txt'), isTrue);
    expect(shell.state(0).selectedTreeRows.single.file.name, 'c.txt');
  }, variant: shellPlatform);

  testWidgets(
    'a file that disappears by itself is no reason to show the next',
    (t) async {
      for (final other in [false, true]) {
        final client = LookClient();
        final shell = await _start(t, client: client, select: 'b.txt');
        await shell.press(_space);
        if (other) {
          // The user deleted something here before that.
          shell.container.read(folderOutcomeProvider.notifier).state =
              const FolderOutcome.deleted('work:', '', {'a.txt'});
          client.folders![''] = [
            for (final f in client.folders!['']!)
              if (f['Name'] != 'a.txt') f,
          ];
          await shell.pane(0).refresh();
          await t.pumpAndSettle();
          expect(_names('b.txt'), isTrue);
        }
        client.folders![''] = [
          for (final f in client.folders!['']!)
            if (f['Name'] != 'b.txt') f,
        ];
        await shell.pane(0).refresh();
        await t.pumpAndSettle();
        expect(_names('c.txt'), isFalse);
        expect(shell.state(0).hasSelection, isFalse);
        await shell.press(LogicalKeyboardKey.delete);
        expect(find.widgetWithText(FilledButton, 'Delete'), findsNothing);
        expect(_deleted(shell), isEmpty);
        await t.pumpWidget(const SizedBox());
      }
    },
    variant: shellPlatform,
  );

  testWidgets('a new file is not the one that disappeared', (t) async {
    for (final view in [ViewMode.list, ViewMode.grid, ViewMode.columns]) {
      final client = LookClient();
      final shell = await _start(t, client: client, select: 'b.txt');
      shell.pane(0).setViewMode(view);
      await t.pumpAndSettle();
      shell.pane(0).selectOnly('b.txt');
      await t.pumpAndSettle();
      await shell.press(_space);
      expect(_names('b.txt'), isTrue, reason: view.name);
      // Alike in all but its name, as after a rename elsewhere.
      client.folders![''] = [
        for (final f in client.folders!['']!)
          if (f['Name'] != 'b.txt') f,
        LookClient.entry('bb.txt'),
      ];
      await shell.pane(0).refresh();
      await t.pumpAndSettle();
      expect(shell.state(0).entries.map((f) => f.name), contains('bb.txt'));
      expect(_names('bb.txt'), isFalse, reason: view.name);
      await shell.press(LogicalKeyboardKey.delete);
      expect(find.widgetWithText(FilledButton, 'Delete'), findsNothing);
      expect(_deleted(shell), isEmpty, reason: view.name);
      await t.pumpWidget(const SizedBox());
    }
  }, variant: shellPlatform);

  testWidgets('one that was clicked and is not selected, until something is '
      'selected', (t) async {
    final shell = await _start(t);
    final s = shell.state(0);
    AppCommands.preview.call(
      shell.scope(
        clicked: EntryLoc(
          parentPath: '',
          file: s.entries.firstWhere((f) => f.name == 'b.txt'),
          siblings: s.entries,
          visibleSiblings: s.visibleEntries,
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(_names('b.txt'), isTrue);
    expect(s.selectedTreeRows.single.file.name, 'a.txt');
    await shell.press(LogicalKeyboardKey.delete);
    await _agree(t);
    expect(_deleted(shell), [('work:', 'b.txt')]);
    expect(_names('c.txt'), isTrue);
    expect(shell.state(0).selectedTreeRows.single.file.name, 'a.txt');
    shell.pane(0).selectOnly('Photos');
    await t.pumpAndSettle();
    expect(_names('Photos'), isTrue);
  }, variant: shellPlatform);

  testWidgets(
    'it keeps its size and place, moves, grows and fills the window',
    (t) async {
      final shell = await _start(t);
      await shell.press(_space);
      final first = t.getRect(_panel);
      final room = t.getSize(find.byType(Scaffold).first);
      expect(first.width, lessThanOrEqualTo(room.width * .8));
      expect(first.height, lessThanOrEqualTo(room.height * .8 + .01));
      shell.pane(0).selectOnly('Photos');
      await t.pumpAndSettle();
      expect(t.getRect(_panel), first);

      await t.dragFrom(
        first.topCenter + const Offset(0, 16),
        const Offset(50, 0),
      );
      await t.pumpAndSettle();
      expect(t.getRect(_panel).left, greaterThan(first.left));
      expect(t.getRect(_panel).size, first.size);
      final moved = t.getRect(_panel);
      await t.dragFrom(
        moved.bottomRight - const Offset(3, 3),
        const Offset(60, 40),
      );
      await t.pumpAndSettle();
      expect(t.getRect(_panel).topLeft, moved.topLeft);
      expect(t.getRect(_panel).width, greaterThan(moved.width));
      // Never out of a smaller window.
      await shell.resize(const Size(700, 420));
      expect(t.takeException(), isNull);
      final small = t.getRect(_panel);
      expect(small.right, lessThanOrEqualTo(700));
      expect(small.bottom, lessThanOrEqualTo(420));
      await t.tap(find.byTooltip('Fill the Window'));
      await t.pumpAndSettle();
      expect(t.getRect(_panel).size, const Size(700, 420));
      await t.tap(find.byTooltip('Close'));
      await t.pumpAndSettle();
      expect(_panel, findsNothing);
    },
    variant: shellPlatform,
  );

  testWidgets('it takes the shape of the first picture, and keeps it', (
    t,
  ) async {
    final wide = (await t.runAsync(
      () => createTestImage(width: 1600, height: 400),
    ))!;
    final tall = (await t.runAsync(
      () => createTestImage(width: 100, height: 800),
    ))!;
    for (final (name, image) in [('wide.png', wide), ('tall.png', tall)]) {
      imageCache.putIfAbsent(
        NetworkImage('http://127.0.0.1:1/$name', headers: const {}),
        () => OneFrameImageStreamCompleter(
          SynchronousFuture(ImageInfo(image: image)),
        ),
      );
    }
    addTearDown(imageCache.clear);
    final shell = await _start(
      t,
      client: LookClient({
        '': [
          for (final name in ['tall.png', 'wide.png']) LookClient.entry(name),
        ],
      }),
      select: 'wide.png',
    );
    await shell.press(_space);
    final first = t.getSize(_panel);
    expect(first.width, closeTo(1280 * .8, 1));
    // As high as the picture is then, with the row on top.
    expect(first.height, closeTo(1280 * .8 / 4 + 36, 5));
    shell.pane(0).selectOnly('tall.png');
    await t.pump();
    await t.pump(MacStyle.keyWait);
    await t.pumpAndSettle();
    expect(_open(t), ['tall.png']);
    expect(t.getSize(_panel), first);
  }, variant: shellPlatform);

  testWidgets('its arrows select the next one, in the columns too', (t) async {
    final shell = await _start(t);
    shell.pane(0).setViewMode(ViewMode.columns);
    await shell.pane(0).openColumn('Photos');
    await t.pumpAndSettle();
    await shell.press(_space);
    await t.tap(find.byTooltip('Next'));
    await t.pumpAndSettle();
    expect(_names('a.txt'), isTrue);
    // The folder is closed with it: New Folder and Paste go where the file is.
    expect(shell.state(0).openFolder, '');
    await t.tap(find.byTooltip('Previous'));
    await t.pumpAndSettle();
    expect(shell.state(0).openFolder, 'Photos');
    expect(shell.state(0).tree.selected, {'Photos'});
  }, variant: shellPlatform);
}

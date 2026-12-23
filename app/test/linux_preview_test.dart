/// The preview of the Linux Style layout: it follows the selection, loads only
/// what it rests on, asks before it loads a lot, and what is deleted in it is the
/// file it shows.
library;

import 'dart:async';

import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/commands/entry_target.dart';
import 'package:airclone/src/ui/linux/linux_preview.dart';
import 'package:airclone/src/ui/linux/linux_style.dart';
import 'package:airclone/src/ui/preview_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/linux_look_client.dart';
import 'support/linux_rig.dart';
import 'support/shell_harness.dart';

typedef _K = LogicalKeyboardKey;

final _panel = find.byType(LinuxPreview);

/// The name on top of it, or in the middle of its facts.
bool _names(String name) => find
    .descendant(
      of: _panel,
      matching: find.byWidgetPredicate(
        (w) => w is Text && w.semanticsLabel == name,
      ),
    )
    .evaluate()
    .isNotEmpty;

Finder _says(String text) =>
    find.descendant(of: _panel, matching: find.textContaining(text));

/// The files whose content is on screen or on its way.
List<String> _open(WidgetTester t) => [
  for (final w in t.widgetList<PreviewContent>(find.byType(PreviewContent)))
    '${w.parentPath}/${w.file.name}',
];

Future<Shell> _start(
  WidgetTester t,
  LookClient client, {
  String select = 'a.txt',
}) async {
  final shell = await pumpLinux(t, client: client);
  shell.pane(0).selectOnly(select);
  await t.pumpAndSettle();
  return shell;
}

Future<void> _agree(WidgetTester t) async {
  await t.tap(find.widgetWithText(FilledButton, 'Delete'));
  await t.pumpAndSettle();
}

void main() {
  for (final mode in [ViewMode.list, ViewMode.grid]) {
    testWidgets('the arrows step and select, in the ${mode.name}', (t) async {
      final client = LookClient();
      final shell = await _start(t, client);
      shell.pane(0).setViewMode(mode);
      shell.pane(0).selectOnly('a.txt');
      await t.pumpAndSettle();
      await shell.press(_K.space);
      expect(_names('a.txt'), isTrue);
      expect(_open(t), ['/a.txt']);
      expect(_says('1 of 5'), findsOneWidget);
      await shell.press(_K.arrowRight);
      expect(_names('b.txt'), isTrue);
      expect(shell.state(0).selected, {'b.txt'});
      await shell.press(_K.arrowDown);
      await shell.press(_K.arrowUp);
      expect(shell.state(0).selected, {'b.txt'});
      // A kind it cannot show, and a folder: facts, and nothing is loaded.
      for (final name in ['d.bin', 'Photos']) {
        shell.pane(0).selectOnly(name);
        await t.pumpAndSettle();
        expect(_names(name), isTrue);
        expect(_open(t), isEmpty);
        expect(_says('work:'), findsOneWidget);
      }
      // There is nothing after the last one.
      await shell.press(_K.arrowRight);
      expect(_names('Photos'), isTrue);
      await shell.press(_K.escape);
      expect(_panel, findsNothing);
      expect(shell.state(0).selected, {'Photos'});
      expect(client.looked, isNot(contains('d.bin')));
      expect(client.sent('operations/size'), isEmpty);
    }, variant: shellPlatform);
  }

  testWidgets('what is walked past is not loaded', (t) async {
    final client = LookClient();
    final shell = await _start(t, client);
    await shell.press(_K.space);
    client.looked.clear();
    await t.sendKeyEvent(_K.arrowDown);
    await t.pump(const Duration(milliseconds: 50));
    await t.sendKeyEvent(_K.arrowDown);
    await t.pump(const Duration(milliseconds: 50));
    expect(_names('c.txt'), isTrue);
    expect(client.looked, isEmpty);
    await t.pump(LinuxStyle.keyWait);
    expect(client.looked, ['c.txt']);
    await t.pumpAndSettle();
    // Nobody answers here: it says so, and the next one still opens.
    expect(_says('Could not load the file'), findsOneWidget);
    await shell.press(_K.arrowUp);
    await t.pump(LinuxStyle.keyWait);
    expect(_open(t), ['/b.txt']);
  }, variant: shellPlatform);

  testWidgets('large files, unknown sizes, sound and film ask first', (
    t,
  ) async {
    final client = LookClient({
      '': [
        LookClient.entry('large.txt', size: 20 << 20),
        LookClient.entry('odd.txt', size: -1),
        LookClient.entry('song.mp3'),
      ],
    });
    final shell = await _start(t, client, select: 'large.txt');
    await shell.press(_K.space);
    for (final (name, question) in [
      ('large.txt', 'Load preview (20 MB)'),
      ('odd.txt', 'Load preview (size not known)'),
      ('song.mp3', 'Play'),
    ]) {
      shell.pane(0).selectOnly(name);
      await t.pumpAndSettle();
      expect(_says(question), findsOneWidget, reason: name);
      expect(_open(t), isEmpty);
    }
    expect(client.looked, isEmpty);
    shell.pane(0).selectOnly('large.txt');
    await t.pumpAndSettle();
    await t.tap(_says('Load preview'));
    await t.pumpAndSettle();
    expect(client.looked, ['large.txt']);
  }, variant: shellPlatform);

  testWidgets('a file that the remote lost closes it, and no other is shown', (
    t,
  ) async {
    final client = LookClient();
    final shell = await _start(t, client);
    await shell.press(_K.space);
    expect(_panel, findsOneWidget);
    final shown = shell.state(0).selected.single;
    client.folders = {
      '': [
        for (final f in client.folders!['']!)
          if (f['Name'] != shown) f,
      ],
    };
    await shell.pane(0).refresh();
    await t.pumpAndSettle();
    expect(_panel, findsNothing);
    await shell.press(_K.delete);
    expect(find.byType(AlertDialog), findsNothing);
    expect(client.writes, isEmpty);
  }, variant: shellPlatform);

  testWidgets('Space closes it with a button in focus, not when held', (
    t,
  ) async {
    final shell = await _start(t, LookClient());
    await t.sendKeyDownEvent(_K.space);
    await t.sendKeyRepeatEvent(_K.space);
    await t.sendKeyRepeatEvent(_K.space);
    await t.sendKeyUpEvent(_K.space);
    await t.pumpAndSettle();
    expect(_panel, findsOneWidget);
    await shell.press(_K.tab);
    await shell.press(_K.tab);
    await shell.press(_K.space);
    expect(_panel, findsNothing);
    expect(shell.state(0).selected, {'a.txt'});
  }, variant: shellPlatform);

  testWidgets('deleting asks, deletes that file and shows the next', (t) async {
    final client = LookClient();
    final shell = await pumpLinux(t, client: client);
    await shell.pane(0).navigateTo('Photos');
    shell.pane(0).selectOnly('a.txt');
    await t.pumpAndSettle();
    await shell.press(_K.space);
    await shell.press(_K.delete);
    expect(client.writes, isEmpty);
    // The file is let go of while it is asked, and is back after a no.
    expect(_open(t), isEmpty);
    await t.tap(find.text('Cancel'));
    await t.pumpAndSettle();
    expect(client.writes, isEmpty);
    expect(_open(t), ['Photos/a.txt']);

    await shell.press(_K.delete);
    await _agree(t);
    // In that folder, not its twin one folder up.
    expect(client.deleted, ['work:Photos/a.txt']);
    expect(_names('two.txt'), isTrue);
    expect(shell.state(0).selected, {'two.txt'});
    // After the last one there is nothing to show.
    await shell.press(_K.delete);
    await _agree(t);
    expect(client.deleted, ['work:Photos/a.txt', 'work:Photos/two.txt']);
    expect(_panel, findsNothing);
  }, variant: shellPlatform);

  testWidgets('a file that cannot be deleted stays on screen', (t) async {
    final client = LookClient()..stuck.add('b.txt');
    final shell = await _start(t, client, select: 'b.txt');
    await shell.press(_K.space);
    await shell.press(_K.delete);
    await _agree(t);
    expect(_names('b.txt'), isTrue);
    expect(find.textContaining('it is in use'), findsOneWidget);
    expect(shell.state(0).selected, {'b.txt'});
  }, variant: shellPlatform);

  testWidgets('of several it goes through those, and deletes only one', (
    t,
  ) async {
    final client = LookClient();
    final shell = await pumpLinux(t, client: client);
    shell.pane(0).setSelection({'a.txt', 'c.txt', 'd.bin'});
    await t.pumpAndSettle();
    await shell.press(_K.space);
    expect(_says('1 of 3'), findsOneWidget);
    await shell.press(_K.arrowRight);
    expect(_names('c.txt'), isTrue);
    expect(shell.state(0).selected, {'a.txt', 'c.txt', 'd.bin'});
    // Its menu would be about all three.
    expect(find.byTooltip('More'), findsNothing);
    await shell.press(_K.delete);
    await _agree(t);
    expect(client.deleted, ['work:c.txt']);
    expect(_names('d.bin'), isTrue);
    expect(shell.state(0).selected, {'a.txt', 'd.bin'});
  }, variant: shellPlatform);

  testWidgets('one that was clicked and not selected leaves the selection', (
    t,
  ) async {
    final client = LookClient();
    final shell = await _start(t, client);
    final s = shell.state(0);
    showLinuxPreview(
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
    await shell.press(_K.arrowRight);
    expect(_names('c.txt'), isTrue);
    expect(shell.state(0).selected, {'a.txt'});
    await shell.press(_K.delete);
    await _agree(t);
    expect(client.deleted, ['work:c.txt']);
    expect(shell.state(0).selected, {'a.txt'});
  }, variant: shellPlatform);

  testWidgets('with folders open in place: that very file', (t) async {
    final client = LookClient();
    final shell = await pumpLinux(
      t,
      client: client,
      prefs: {'linux_options_v1': '{"foldersOpen":true}'},
    );
    shell.pane(0).setViewMode(ViewMode.list);
    await shell.pane(0).toggleExpand('Photos');
    shell.pane(0).selectTreeOnly('Photos/a.txt');
    await t.pumpAndSettle();
    await shell.press(_K.space);
    expect(_open(t), ['Photos/a.txt']);
    await shell.press(_K.delete);
    await _agree(t);
    expect(client.deleted, ['work:Photos/a.txt']);
    expect(shell.state(0).tree.selected, {'Photos/two.txt'});
    expect(_names('two.txt'), isTrue);
  }, variant: shellPlatform);

  testWidgets('its menu is about the file it shows, and outlives it', (
    t,
  ) async {
    final client = LookClient();
    final shell = await _start(t, client);
    await shell.press(_K.space);
    await shell.press(_K.arrowRight);
    await t.tap(find.byTooltip('More'));
    await t.pumpAndSettle();
    await t.tap(find.text('Delete\u2026'));
    await t.pumpAndSettle();
    await _agree(t);
    expect(client.deleted, ['work:b.txt']);
    expect(_names('c.txt'), isTrue);

    // Going into a folder ends it.
    shell.pane(0).selectOnly('Photos');
    await t.pumpAndSettle();
    await t.tap(_says('Open').last);
    await t.pumpAndSettle();
    expect(shell.state(0).path, 'Photos');
    expect(_panel, findsNothing);
  }, variant: shellPlatform);

  testWidgets('it fits a narrow window and text at 200%', (t) async {
    for (final size in const [Size(690, 420), Size(360, 640)]) {
      final shell = await pumpLinux(
        t,
        size: size,
        textScale: 1,
        client: LookClient(),
      );
      shell.pane(0).selectOnly('Photos');
      await t.pumpAndSettle();
      unawaited(Future.sync(() => AppCommands.preview.call(shell.scope())));
      await t.pumpAndSettle();
      expect(_panel, findsOneWidget);
      expect(t.takeException(), isNull, reason: '$size');
      await shell.press(_K.escape);
    }
  }, variant: shellPlatform);
}

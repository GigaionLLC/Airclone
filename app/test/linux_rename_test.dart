/// Renaming in Linux Style: the bubble at the item, what it says while one
/// types, and which path gets the new name.
library;

import 'dart:async';

import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/commands/entry_target.dart';
import 'package:airclone/src/ui/linux/linux_bubble.dart';
import 'package:airclone/src/ui/linux/linux_rename_bubble.dart';
import 'package:airclone/src/ui/linux/linux_style.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/linux_files_rig.dart';
import 'support/linux_rig.dart';
import 'support/shell_harness.dart';

typedef _K = LogicalKeyboardKey;

/// Renames for real, in its own memory.
class _Client extends LinuxFilesClient {
  _Client() {
    folders = linuxFiles().folders;
  }

  /// What the next rename fails with, and what it waits for.
  String? fails;
  Completer<void>? gate;

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    final p = params ?? const {};
    if (method == 'operations/movefile') {
      calls.add((method, p));
      await gate?.future;
      if (fails case final why?) throw RcloneException(method, why);
      final from = p['srcRemote'] as String;
      final to = p['dstRemote'] as String;
      final folder = from.contains('/')
          ? from.substring(0, from.lastIndexOf('/'))
          : '';
      folders![folder] = [
        for (final f in folders![folder]!)
          if (f['Path'] == from) linuxEntry(to) else f,
      ];
      return {};
    }
    if (method == 'operations/stat') return {'item': null};
    return super.rpc(method, params);
  }
}

void main() {
  RcloneFile file(String name, {bool dir = false}) =>
      RcloneFile.fromJson(linuxEntry(name, dir: dir));

  group('what a name may be', () {
    LinuxNameRules rules({
      bool windows = false,
      bool anyCase = false,
      RcloneFile? of,
    }) => LinuxNameRules(
      file: of ?? file('a.txt'),
      siblings: [file('a.txt'), file('Beach', dir: true), file('.secret')],
      isHidden: (f) => f.name.startsWith('.'),
      windowsDisk: windows,
      ignoresCase: anyCase,
    );

    test('taken, also by what is not shown, and by case', () {
      expect(rules().problemWith('a.txt'), isNull);
      expect(rules().problemWith('b.txt'), isNull);
      expect(rules().problemWith('Beach'), contains('already exists'));
      expect(rules().problemWith('.secret'), contains('hidden file'));
      expect(rules().problemWith('beach'), isNull);
      expect(rules(anyCase: true).problemWith('beach'), contains('"Beach"'));
      // Only its own letters change.
      expect(rules(anyCase: true).problemWith('A.TXT'), isNull);
    });

    test('empty, and what a path cannot hold', () {
      for (final bad in ['', '.', '..', 'a/b']) {
        expect(rules().problemWith(bad), isNotNull, reason: bad);
      }
      for (final bad in ['a:b', 'a?', 'end.', 'CON', 'nul.txt', r'a\b']) {
        expect(rules().problemWith(bad), isNull, reason: bad);
        expect(rules(windows: true).problemWith(bad), isNotNull, reason: bad);
      }
      expect(rules(windows: true).problemWith('console.txt'), isNull);
    });

    test('a dot in front is said, and allowed', () {
      expect(rules().problemWith('.a'), isNull);
      expect(rules().warningFor('.a'), contains('hidden file'));
      expect(rules(windows: true).warningFor('.a'), isNull);
      expect(rules(of: file('.secret')).warningFor('.b'), isNull);
    });
  });

  Finder field() => find.descendant(
    of: find.byType(LinuxRenameForm),
    matching: find.byType(TextField),
  );
  TextEditingValue text(WidgetTester t) =>
      t.widget<TextField>(field()).controller!.value;

  Future<(Shell, _Client)> pump(WidgetTester t, {bool grid = true}) async {
    final client = _Client();
    final shell = await pumpLinux(t, client: client);
    if (grid) await shell.grid();
    return (shell, client);
  }

  testWidgets('the bubble points at the item, without the ending selected', (
    t,
  ) async {
    final (shell, client) = await pump(t);
    await shell.click('coast.jpg');
    await shell.press(_K.f2);
    final bubble = t.getRect(find.byType(LinuxBubble));
    final tile = t.getRect(shell.item('coast.jpg'));
    expect(bubble.width, LinuxSizes.renameBubble);
    expect(bubble.top, moreOrLessEquals(tile.bottom));
    expect(bubble.center.dx, moreOrLessEquals(tile.center.dx));
    expect(text(t).selection.textInside(text(t).text), 'coast');
    // Delete is for the text.
    await shell.press(_K.delete);
    expect(find.text('Cancel'), findsNothing);
    expect(shell.selected, {'coast.jpg'});
    await shell.press(_K.escape);
    expect(find.byType(LinuxBubble), findsNothing);
    expect(client.writes, isEmpty);

    // A folder has no ending.
    await shell.click('Beach');
    await shell.press(_K.f2);
    expect(find.text('Rename folder'), findsOneWidget);
    expect(text(t).selection.textInside(text(t).text), 'Beach');
  }, variant: shellPlatform);

  testWidgets('Enter renames, selects the new name and opens nothing', (
    t,
  ) async {
    final (shell, client) = await pump(t);
    await shell.click('coast.jpg');
    await shell.press(_K.f2);
    await t.enterText(field(), 'harbour.jpg');
    await shell.press(_K.enter);
    final sent = client.sent('operations/movefile').single;
    expect(
      (sent['srcRemote'], sent['dstRemote']),
      ('coast.jpg', 'harbour.jpg'),
    );
    expect(find.byType(LinuxBubble), findsNothing);
    expect(shell.selected, {'harbour.jpg'});
    expect(shell.state(0).path, '');
    // The keyboard is in the files again.
    await shell.press(_K.arrowLeft);
    expect(shell.selected, isNot({'harbour.jpg'}));
  }, variant: shellPlatform);

  testWidgets('in a folder open in place: the one there, not its twin', (
    t,
  ) async {
    final (shell, client) = await pump(t, grid: false);
    await shell.options((o) => o.copyWith(foldersOpen: true));
    await shell.pane(0).expandNode('Beach');
    await t.pumpAndSettle();
    await shell.click('Beach/apple.txt');
    await shell.press(_K.f2);
    await t.enterText(field(), 'sand.txt');
    await t.pump();
    expect(find.textContaining('already exists'), findsOneWidget);
    // Free there, though the open folder has one.
    await t.enterText(field(), 'dune.txt');
    await shell.press(_K.enter);
    final sent = client.sent('operations/movefile').single;
    expect(
      (sent['srcRemote'], sent['dstRemote']),
      ('Beach/apple.txt', 'Beach/dune.txt'),
    );
    expect(shell.selected, {'Beach/dune.txt'});
  }, variant: shellPlatform);

  testWidgets('a taken name: said while typing, and Enter does nothing', (
    t,
  ) async {
    final (shell, client) = await pump(t);
    await shell.click('coast.jpg');
    await shell.press(_K.f2);
    await t.enterText(field(), 'dune.txt');
    await t.pump();
    expect(find.textContaining('already exists'), findsOneWidget);
    await shell.press(_K.enter);
    expect(find.byType(LinuxBubble), findsOneWidget);
    expect(client.writes, isEmpty);
    // Somebody else took this one meanwhile.
    await t.enterText(field(), 'new.txt');
    await t.pump();
    expect(find.textContaining('already exists'), findsNothing);
    client.folders!['']!.insert(0, linuxEntry('new.txt'));
    await shell.pane(0).refresh();
    await t.pumpAndSettle();
    expect(find.textContaining('already exists'), findsOneWidget);
    expect(text(t).text, 'new.txt');
  }, variant: shellPlatform);

  testWidgets('it follows its item when the folder is listed again', (t) async {
    final (shell, client) = await pump(t);
    await shell.click('coast.jpg');
    await shell.press(_K.f2);
    client.folders!['']!.insert(0, linuxEntry('a first one.txt'));
    await shell.pane(0).refresh();
    await t.pumpAndSettle();
    expect(
      t.getRect(find.byType(LinuxBubble)).center.dx,
      moreOrLessEquals(t.getCenter(shell.item('coast.jpg')).dx),
    );
    expect(shell.names.indexOf('coast.jpg'), 3);
  }, variant: shellPlatform);

  testWidgets('a rename that fails stays, with the reason', (t) async {
    final (shell, client) = await pump(t);
    client.fails = 'permission denied';
    await shell.click('coast.jpg');
    await shell.press(_K.f2);
    await t.enterText(field(), 'x.jpg');
    await t.pump();
    await t.tap(find.widgetWithText(TextButton, 'Rename'));
    await t.pumpAndSettle();
    expect(
      find.textContaining('You do not have permission to change it.'),
      findsOneWidget,
    );
    expect(text(t).text, 'x.jpg');
    client.fails = null;
    await shell.press(_K.enter);
    expect(shell.selected, {'x.jpg'});
  }, variant: shellPlatform);

  testWidgets('closed while it runs, a failure is still told', (t) async {
    final (shell, client) = await pump(t);
    client
      ..gate = Completer()
      ..fails = 'permission denied';
    await shell.click('coast.jpg');
    await shell.press(_K.f2);
    await t.enterText(field(), 'x.jpg');
    await t.sendKeyEvent(_K.enter);
    await t.pump();
    await t.sendKeyEvent(_K.escape);
    await t.pump();
    expect(find.byType(LinuxBubble), findsNothing);
    client.gate!.complete();
    await t.pumpAndSettle();
    expect(find.textContaining('Not renamed: coast.jpg.'), findsOneWidget);
  }, variant: shellPlatform);

  testWidgets('not of two at once', (t) async {
    final (shell, _) = await pump(t);
    await shell.click('coast.jpg');
    await shell.click('dune.txt', hold: _K.controlLeft);
    await shell.press(_K.f2);
    expect(find.byType(LinuxBubble), findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
  }, variant: shellPlatform);

  testWidgets('where no bubble can open, a dialog asks', (t) async {
    final (shell, client) = await pump(t);
    await shell.click('coast.jpg');
    final names = <String>[
      for (final f in shell.state(0).entries)
        if (f.name == 'dune.txt') f.name,
    ];
    // Clicked, and not selected.
    final other = shell.state(0).entries.firstWhere((f) => f.name == names[0]);
    AppCommands.rename.call(
      shell.scope(
        clicked: EntryLoc(
          parentPath: '',
          file: other,
          siblings: shell.state(0).entries,
          visibleSiblings: shell.state(0).entries,
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.byType(LinuxBubble), findsNothing);
    expect(find.widgetWithText(TextField, 'dune.txt'), findsOneWidget);
    await shell.press(_K.escape);

    // Photos by date.
    shell.pane(0).setViewMode(ViewMode.media);
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    shell.pane(0).selectOnly('coast.jpg');
    await t.pumpAndSettle();
    await shell.press(_K.f2);
    expect(find.byType(LinuxBubble), findsNothing);
    expect(find.widgetWithText(TextField, 'coast.jpg'), findsOneWidget);
    await shell.press(_K.escape);
    await shell.grid();

    // A narrow window has the bubble too.
    await shell.resize(const Size(600, 800));
    await t.pumpAndSettle();
    shell.pane(0).selectOnly('coast.jpg');
    await t.pumpAndSettle();
    AppCommands.rename.call(shell.scope());
    await t.pumpAndSettle();
    expect(find.byType(LinuxBubble), findsOneWidget);
    expect(find.widgetWithText(TextField, 'coast.jpg'), findsOneWidget);
    expect(client.writes, isEmpty);
  }, variant: shellPlatform);
}

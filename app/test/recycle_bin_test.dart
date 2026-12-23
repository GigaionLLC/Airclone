// What goes to the bin of the system, what is asked before a file is gone for
// good, and which path the bin gets.
import 'dart:async';

import 'package:airclone/src/native/recycle_bin_paths.dart';
import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/recycle_bin.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/mac/mac_menus.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/fake_bin.dart';
import 'support/mac_rig.dart';
import 'support/shell_harness.dart';

const _disk = Remote(name: 'Disk', type: 'local', fs: '/d/', isLocal: true);
const _del = LogicalKeyboardKey.delete;

Future<Shell> _pump(
  WidgetTester t,
  FakeBin bin, {
  AppLayout layout = AppLayout.explorer,
  Remote remote = _disk,
  List<String> pick = const ['alpha.txt'],
}) async {
  final shell = await pumpShell(
    t,
    open: remote,
    prefs: {'show_experimental_layouts': true, 'mac_enter_hint_seen': true},
    overrides: [recycleBinProvider.overrideWithValue(bin)],
  );
  await shell.use(layout);
  pick.forEach(shell.pane(0).toggleSelect);
  await t.pumpAndSettle();
  return shell;
}

final _question = find.byType(AlertDialog);
Future<void> _answer(WidgetTester t, String button) async {
  await t.tap(find.descendant(of: _question, matching: find.text(button)));
  await t.pumpAndSettle();
}

Finder _says(String text) =>
    find.descendant(of: _question, matching: find.textContaining(text));

void main() {
  group('on a disk of this computer', () {
    for (final layout in AppLayout.values) {
      testWidgets('${layout.name}: Delete goes to the bin without a question, '
          'Shift+Delete asks', (t) async {
        final bin = FakeBin();
        final shell = await _pump(t, bin, layout: layout);
        await shell.press(_del);
        expect(_question, findsNothing);
        expect(bin.held, ['/d/|alpha.txt']);
        expect(shell.client.writes, isEmpty);
        expect(find.text('Moved to Trash'), findsOneWidget);

        shell.pane(0).selectOnly('beta.txt');
        await t.pumpAndSettle();
        await shell.press(_del, shift: true);
        expect(_says('permanently'), findsWidgets);
        await _answer(t, 'Cancel');
        expect(shell.client.writes, isEmpty);
        await shell.press(_del, shift: true);
        await _answer(t, 'Delete');
        expect(shell.client.writes, ['operations/deletefile']);
        expect(bin.held, hasLength(1));
      }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
    }

    testWidgets('macOS Style on a Mac: Option+Command+Delete asks', (t) async {
      final bin = FakeBin();
      final shell = await _pump(t, bin, layout: AppLayout.mac);
      await t.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await shell.press(LogicalKeyboardKey.backspace, alt: true);
      expect(_says('permanently'), findsWidgets);
      await _answer(t, 'Cancel');
      expect(bin.held, isEmpty);
      await shell.press(LogicalKeyboardKey.backspace);
      await t.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      expect(_question, findsNothing);
      expect(bin.held, ['/d/|alpha.txt']);
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

    testWidgets('several, folders included, and how many', (t) async {
      final bin = FakeBin(name: 'Recycle Bin');
      final shell = await _pump(t, bin, pick: ['Photos', 'alpha.txt']);
      await shell.press(_del);
      expect(bin.held, unorderedEquals(['/d/|Photos/', '/d/|alpha.txt']));
      expect(shell.client.writes, isEmpty);
      expect(find.text('Moved 2 items to Recycle Bin.'), findsOneWidget);
    });

    testWidgets('a place without a bin asks and says why', (t) async {
      final shell = await _pump(t, FakeBin(name: null));
      await shell.press(_del);
      expect(_says('No Trash here.'), findsOneWidget);
      expect(_says('permanently'), findsWidgets);
      await _answer(t, 'Cancel');
      expect(shell.client.writes, isEmpty);
      await shell.press(_del);
      await _answer(t, 'Delete');
      expect(shell.client.writes, ['operations/deletefile']);
    });

    testWidgets('one of several does not fit: one question, and Cancel leaves '
        'all of them', (t) async {
      final bin = FakeBin(
        answers: {'beta.txt': const BinCheck.no('It is too big.')},
      );
      final shell = await _pump(t, bin, pick: ['alpha.txt', 'beta.txt']);
      await shell.press(_del);
      expect(_says('beta.txt'), findsOneWidget);
      expect(_says('It is too big.'), findsOneWidget);
      expect(_says('"alpha.txt" goes to the Trash.'), findsOneWidget);
      await _answer(t, 'Cancel');
      expect([...bin.held, ...shell.client.writes], isEmpty);
      await shell.press(_del);
      await _answer(t, 'Delete');
      expect(bin.held, ['/d/|alpha.txt']);
      expect(
        shell.client.sent('operations/deletefile').single['remote'],
        'beta.txt',
      );
    });

    testWidgets(
      'a bin that says no at the last moment: the rest goes, and that '
      'one stays until a question is answered',
      (t) async {
        final bin = FakeBin(
          fails: {'alpha.txt': const BinRefused('It is full.')},
        );
        final shell = await _pump(t, bin, pick: ['alpha.txt', 'beta.txt']);
        await shell.press(_del);
        expect(bin.held, ['/d/|beta.txt']);
        expect(shell.client.writes, isEmpty);
        expect(_says('It is full.'), findsOneWidget);
        expect(_says('"alpha.txt"'), findsOneWidget);
        await _answer(t, 'Cancel');
        expect(shell.client.writes, isEmpty);
        expect(
          find.text(
            'Moved 1 item to Trash. Not deleted: alpha.txt. It is full.',
          ),
          findsOneWidget,
        );
        await shell.press(_del); // Still selected.
        await _answer(t, 'Delete');
        expect(
          shell.client.sent('operations/deletefile').single['remote'],
          'alpha.txt',
        );
      },
    );

    testWidgets('one that another program has open is named, not offered for '
        'good', (t) async {
      final bin = FakeBin(
        fails: {'alpha.txt': const BinFailed('Another program is using it.')},
      );
      final shell = await _pump(t, bin, pick: ['alpha.txt', 'beta.txt']);
      await shell.press(_del);
      expect(_question, findsNothing);
      expect(bin.held, ['/d/|beta.txt']);
      expect(shell.client.writes, isEmpty);
      expect(
        find.textContaining("Trash. Couldn't delete alpha.txt"),
        findsOneWidget,
      );
    });

    testWidgets('a folder the system needs stays, whatever the key', (t) async {
      final bin = FakeBin(answers: {'Photos': const BinCheck.never('Needed.')});
      final shell = await _pump(t, bin, pick: ['Photos', 'alpha.txt']);
      for (final shift in [false, true]) {
        await shell.press(_del, shift: shift);
        expect(_question, findsNothing);
        expect([...bin.held, ...shell.client.writes], isEmpty);
        expect(find.textContaining('Needed.'), findsOneWidget);
      }
    });

    testWidgets('in the tree: Shift+Delete asks, and a key that is held takes '
        'one', (t) async {
      final bin = FakeBin();
      final shell = await _pump(t, bin, layout: AppLayout.airclone, pick: []);
      shell.pane(0).setViewMode(ViewMode.tree);
      await t.pumpAndSettle();
      await t.tap(find.text('alpha.txt'));
      await t.pumpAndSettle();
      await shell.press(_del, shift: true);
      expect(_says('permanently'), findsWidgets);
      await _answer(t, 'Cancel');
      expect([...bin.held, ...shell.client.writes], isEmpty);
      await t.sendKeyDownEvent(_del);
      await t.pumpAndSettle();
      await t.tap(find.text('beta.txt'));
      await t.pumpAndSettle();
      await t.sendKeyRepeatEvent(_del);
      await t.sendKeyUpEvent(_del);
      await t.pumpAndSettle();
      expect(bin.held, ['/d/|alpha.txt']);
    });

    testWidgets('a second press while it is on its way does nothing', (
      t,
    ) async {
      final gate = Completer<void>();
      final bin = FakeBin()..wait = gate.future;
      final shell = await _pump(t, bin);
      await shell.press(_del);
      await shell.press(_del);
      await shell.press(_del, shift: true);
      expect(_question, findsNothing);
      gate.complete();
      await t.pumpAndSettle();
      expect(bin.held, ['/d/|alpha.txt']);
    });
  });

  for (final remote in const [
    kDrive,
    // An alias or a crypt over a folder of this computer is a remote too.
    Remote(name: 'secret', type: 'crypt', fs: 'secret:'),
  ]) {
    testWidgets('${remote.type}: as ever, the question and no bin', (t) async {
      final bin = FakeBin();
      final shell = await _pump(t, bin, remote: remote);
      await shell.press(_del);
      expect(_says('permanently'), findsWidgets);
      await _answer(t, 'Delete');
      expect(bin.held, isEmpty);
      expect(shell.client.writes, ['operations/deletefile']);
    });
  }

  testWidgets('without a bin, as on a phone: the question', (t) async {
    final shell = await pumpShell(t, open: _disk);
    expect(shell.container.read(recycleBinProvider), isA<NoBin>());
    shell.pane(0).toggleSelect('alpha.txt');
    await t.pumpAndSettle();
    await shell.press(_del);
    expect(_says('permanently'), findsWidgets);
    await _answer(t, 'Delete');
    expect(shell.client.writes, ['operations/deletefile']);
  });

  testWidgets('menus promise the bin only where it is true', (t) async {
    final bin = FakeBin();
    final shell = await _pump(t, bin, layout: AppLayout.mac);
    String mac() => macCommandLabel(AppCommands.delete, shell.scope());
    String plain() => AppCommands.delete.label(shell.scope());
    expect((mac(), plain()), ('Move to Trash', 'Move to Trash'));
    // What a shell that draws the commands does with watchCommands.
    shell.container.listen(binNameProvider((fs: '/d/', folder: '')), (_, _) {});
    await shell.use(AppLayout.linux);
    expect(plain(), 'Move to Trash');
    await shell.use(AppLayout.explorer);
    expect(plain(), 'Delete');
    await shell.use(AppLayout.mac);
    bin.name = null;
    shell.container.invalidate(binNameProvider);
    await t.pumpAndSettle();
    expect((mac(), plain()), ('Delete\u2026', 'Delete'));
    bin.name = 'Trash';
    shell.container.invalidate(binNameProvider);
    await shell.pane(0).open(kDrive);
    shell.pane(0).toggleSelect('alpha.txt');
    await t.pumpAndSettle();
    expect((mac(), plain()), ('Delete\u2026', 'Delete'));
  });

  group('the path', () {
    String win(String fs, String path, [List<String> there = const []]) =>
        exactPath(fs, path, windows: true, namesIn: (_) => there);
    String nix(String fs, String path, [List<String> there = const []]) =>
        exactPath(fs, path, windows: false, namesIn: (_) => there);
    final fails = throwsA(isA<BinFailed>());

    test('of an ordinary name is that name', () {
      expect(win('C:/', 'a/b c.txt'), r'\\?\C:\a\b c.txt');
      expect(win('//nas/share/', 'a'), r'\\?\UNC\nas\share\a');
      expect(nix('/', 'etc x/ünï 🎈'), '/etc x/ünï 🎈');
      expect(nix('/home/me/', 'A'), '/home/me/A');
      for (final name in ['*', '?', '[a]', '-rf', ' a. ', r'a\b', 'NUL', '~']) {
        expect(nix('/d', name), '/d/$name');
      }
      expect(win('C:/', 'NUL'), r'\\?\C:\NUL');
    });

    test('never leaves its folder', () {
      for (final path in ['', '.', '..', 'a/..', '../a', 'a//b', '/a', 'a/']) {
        expect(() => win('C:/', path), fails, reason: path);
        expect(() => nix('/d/', path), fails, reason: path);
      }
      expect(() => nix('/d/', 'a\x00b'), fails);
      // One name with a backslash in it, not two.
      expect(() => win('C:/', r'..\..\Windows', ['Windows']), fails);
      for (final fs in ['drive:', '', 'C:', 'C:x/', 'C:/a/../b/', '/d/../e/']) {
        expect(() => win(fs, 'a'), fails, reason: fs);
      }
      expect(() => nix('C:/', 'a'), fails);
      expect(() => nix('/d/../e', 'a'), fails);
    });

    test('of a name shown with other signs is looked up', () {
      expect(
        win('C:/', 'a?.txt', ['a\uFF1F.txt', 'ab.txt']),
        r'\\?\C:\a'
        '\uFF1F.txt',
      );
      expect(win('C:/', 'a.', ['a.', 'a']), r'\\?\C:\a.');
      expect(
        win('C:/', 'a.', ['a\uFF0E']),
        r'\\?\C:\a'
        '\uFF0E',
      );
      expect(nix('/d', 'a\u240Ab', ['a\nb']), '/d/a\nb');
      // Not there, or two that look the same.
      expect(() => win('C:/', '*.txt', ['a.txt', 'b.txt']), fails);
      expect(() => win('C:/', 'a.', ['a.', 'a\uFF0E']), fails);
      expect(() => win('C:/', 'a?/b', ['x']), fails);
      // A byte that is no text. "aFE" is another file.
      expect(
        () => nix('/d', 'a\u201BFE', ['aFE', 'a\uFFFD']),
        throwsA(isA<BinRefused>()),
      );
    });

    test('of what the system needs is known', () {
      bool win(String p) =>
          isProtected(p, const [r'C:\Windows', r'C:\Users\me'], windows: true);
      for (final p in [
        r'C:\',
        r'c:\windows',
        r'C:\USERS',
        r'\\?\C:\Users\me',
      ]) {
        expect(win(p), isTrue, reason: p);
      }
      for (final p in [r'C:\Windows.old', r'C:\Users\me\a', r'D:\Windows']) {
        expect(win(p), isFalse, reason: p);
      }
      final folders = protectedFolders({'HOME': '/home/me'}, windows: false);
      bool nix(String p) => isProtected(p, folders, windows: false);
      for (final p in ['/', '/usr', '/home', '/home/me', '/tmp']) {
        expect(nix(p), isTrue, reason: p);
      }
      for (final p in ['/home/me/a', '/tmp/a', '/usr2', '/HOME']) {
        expect(nix(p), isFalse, reason: p);
      }
    });

    test('in a bin does not go to the bin again', () {
      expect(
        isInBin(r'\\?\C:\$RECYCLE.BIN\S-1\$R1.txt', windows: true),
        isTrue,
      );
      expect(isInBin(r'\\?\C:\Trash\a', windows: true), isFalse);
      for (final p in [
        '/home/me/.local/share/Trash/files/a',
        '/media/stick/.Trash-1000/files/a',
        '/Users/me/.Trash/a',
      ]) {
        expect(isInBin(p, windows: false), isTrue, reason: p);
      }
      expect(isInBin('/home/me/Trash/a', windows: false), isFalse);
    });
  });
}

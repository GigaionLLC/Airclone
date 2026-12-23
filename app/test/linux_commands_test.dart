/// The commands only Linux Style has, its keys, its tabs and unmounting, run
/// through the shared code. The menus they stand in: linux_menus_test.dart.
library;

import 'dart:async';

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/bookmarks_controller.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/linux_options.dart';
import 'package:airclone/src/state/mount_controller.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/ui/column_header.dart' show SortKey;
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/commands/unmount_action.dart';
import 'package:airclone/src/ui/linux/linux_keys.dart';
import 'package:airclone_rc/airclone_rc.dart' show RcloneException;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/linux_rig.dart';
import 'support/shell_harness.dart';

typedef _K = LogicalKeyboardKey;

/// A remote that is mounted, with files on their way up.
class _Mounted extends ShellClient {
  int waiting = 0;
  bool silent = false;
  bool busy = false;
  final mounted = {'X:': 'work:', 'Y:': 'other:'};

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    if (method == 'mount/listmounts') {
      return {
        'mountPoints': [
          for (final MapEntry(:key, :value) in mounted.entries)
            {'MountPoint': key, 'Fs': value},
        ],
      };
    }
    calls.add((method, params ?? const {}));
    if (method == 'vfs/stats') {
      if (silent) throw RcloneException(method, 'no such VFS');
      return {
        'diskCache': {'uploadsInProgress': waiting, 'uploadsQueued': 0},
      };
    }
    if (method == 'mount/unmount') {
      if (busy) throw RcloneException(method, 'the drive is in use');
      mounted.remove(params!['mountPoint']);
      return {};
    }
    calls.removeLast();
    return super.rpc(method, params);
  }

  List<Object?> get unmounted => [
    for (final p in sent('mount/unmount')) p['mountPoint'],
  ];
}

void main() {
  group('keys', () {
    testWidgets('Ctrl+D pins the open folder and deletes nothing', (t) async {
      final shell = await pumpLinux(t);
      await shell.pane(0).navigateTo('Photos');
      shell.pane(0).selectOnly('one.txt');
      await t.pumpAndSettle();
      List<String> pins() => [
        for (final b in shell.container.read(bookmarksProvider)) b.path,
      ];
      await shell.press(_K.keyD, ctrl: true);
      expect(pins(), ['Photos']);
      // The second press takes nothing away.
      await shell.press(_K.keyD, ctrl: true);
      expect(pins(), ['Photos']);
      expect(find.byType(Dialog), findsNothing);
      expect(find.byType(AlertDialog), findsNothing);
      expect(shell.client.writes, isEmpty);

      // In Windows Style the same key asks whether to delete.
      await shell.use(AppLayout.explorer);
      await shell.press(_K.keyD, ctrl: true);
      expect(find.textContaining('one.txt'), findsWidgets);
      expect(find.text('Cancel'), findsOneWidget);
      expect(shell.client.writes, isEmpty);
    }, variant: shellPlatform);

    testWidgets('Backspace does nothing, Alt+Left goes back', (t) async {
      final shell = await pumpLinux(t);
      await shell.pane(0).navigateTo('Photos');
      await t.pumpAndSettle();
      await shell.press(_K.backspace);
      expect(shell.state(0).path, 'Photos');
      await shell.press(_K.arrowLeft, alt: true);
      expect(shell.state(0).path, '');
    }, variant: shellPlatform);

    testWidgets('Ctrl+1 and 2 are views, Ctrl+plus a size of each', (t) async {
      final shell = await pumpLinux(t);
      await shell.press(_K.digit2, ctrl: true);
      expect(shell.state(0).viewMode, ViewMode.grid);
      shell.pane(0).setGridSize(96);
      await shell.press(_K.equal, ctrl: true);
      expect(shell.state(0).gridSize, 168);
      await shell.press(_K.equal, ctrl: true);
      await shell.press(_K.equal, ctrl: true);
      expect(shell.state(0).gridSize, 256);
      expect(shell.state(0).viewMode, ViewMode.grid);
      await shell.press(_K.digit1, ctrl: true);
      expect(shell.state(0).viewMode, ViewMode.list);
      await shell.press(_K.minus, ctrl: true);
      expect((shell.state(0).listSize, shell.state(0).gridSize), (16, 256));
      await shell.press(_K.digit0, ctrl: true);
      expect((shell.state(0).listSize, shell.state(0).gridSize), (32, 256));
    }, variant: shellPlatform);

    testWidgets('signs are text while something is typed', (t) async {
      final shell = await pumpLinux(t);
      final node = FocusNode();
      addTearDown(node.dispose);
      final before = shell.container.read(pathEditRequestProvider(0));
      // Any text field: a dialog of the app has one.
      unawaited(
        showDialog<void>(
          context: shell.scope().context,
          builder: (_) => AlertDialog(
            content: Focus(
              onKeyEvent: (_, e) => runCommandKey(e, shell.scope),
              child: TextField(focusNode: node, autofocus: true),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(node.hasFocus, isTrue);
      await shell.press(_K.slash);

      expect(shell.container.read(pathEditRequestProvider(0)), before);
      await shell.press(_K.keyL, ctrl: true);
      expect(shell.container.read(pathEditRequestProvider(0)), before + 1);
    }, variant: shellPlatform);

    test('are its own table', () {
      expect(linuxKeys.table['back'], hasLength(1));
      expect(
        linuxKeys.table['delete']!.map((k) => k.trigger),
        isNot(contains(_K.keyD)),
      );
      expect(linuxKeys.table['details'], isNull);
      expect(linuxKeys.wordsOf('getInfo'), contains('Ctrl+I'));
    });
  });

  group('tabs', () {
    testWidgets('a new one shows the same folder, not listed again', (t) async {
      final shell = await pumpLinux(t);
      await shell.pane(0).navigateTo('Photos');
      shell.pane(0).selectOnly('one.txt');
      await t.pumpAndSettle();
      final asked = shell.client.sent('operations/list').length;
      await shell.press(_K.keyT, ctrl: true);
      final s = shell.state(0);
      expect((s.remote, s.path), (kDrive, 'Photos'));
      expect([for (final f in s.entries) f.name], ['one.txt', 'two.txt']);
      expect(s.hasSelection, isFalse);
      expect(shell.client.sent('operations/list'), hasLength(asked));
      WindowTabsState tabs() => shell.container.read(windowTabsProvider);
      expect((tabs().tabs.length, tabs().current), (2, 1));

      await shell.press(_K.digit1, alt: true);
      expect(tabs().current, 0);
      expect(shell.state(0).selected, {'one.txt'});
      final id = tabs().tabs[0].id;
      await shell.press(_K.pageDown, ctrl: true, shift: true);
      expect((tabs().current, tabs().tabs[1].id), (1, id));
      expect(
        MoreCommands.moveTabRight.blocked(shell.scope()),
        contains('last'),
      );
      // There is no ninth.
      await shell.press(_K.digit9, alt: true);
      expect(tabs().current, 1);
    }, variant: shellPlatform);

    testWidgets('a folder opened in one stays behind', (t) async {
      final shell = await pumpLinux(t);
      shell.pane(0).selectOnly('Photos');
      await t.pumpAndSettle();
      await shell.press(_K.enter, ctrl: true);
      final tabs = shell.container.read(windowTabsProvider);
      expect((tabs.tabs.length, tabs.current), (2, 0));
      expect(tabs.tabs[1].label, 'Photos');
    }, variant: shellPlatform);
  });

  testWidgets('the six orders, and the switches', (t) async {
    final shell = await pumpLinux(t);
    for (final (n, wanted) in const [
      (SortKey.name, true),
      (SortKey.name, false),
      (SortKey.modified, false),
      (SortKey.modified, true),
      (SortKey.size, false),
      (SortKey.type, true),
    ].indexed) {
      MoreCommands.orders[n].call(shell.scope());
      final s = shell.state(0);
      expect((s.sortKey, s.ascending), wanted);
      expect([
        for (final o in MoreCommands.orders) o.isOn!(shell.scope()),
      ], List.generate(6, (i) => i == n));
    }
    MoreCommands.foldersFirst.call(shell.scope());
    expect(shell.container.read(linuxOptionsProvider).foldersFirst, isTrue);
    await t.pumpAndSettle();
  }, variant: shellPlatform);

  testWidgets('no other layout has it, but for the switch macOS Style shares', (
    t,
  ) async {
    final shell = await pumpLinux(t);
    for (final layout in AppLayout.values) {
      await shell.use(layout);
      final s = shell.scope();
      for (final c in MoreCommands.all) {
        final has =
            layout == AppLayout.linux ||
            layout == AppLayout.mac &&
                layout.isInBuild &&
                c == MoreCommands.hiddenItems;
        expect(c.isIn(s.spec), has, reason: '${layout.name} ${c.id}');
        if (!has) expect(c.applies(s), isFalse);
      }
    }
  }, variant: shellPlatform);

  group('unmount', () {
    Future<Shell> mount(WidgetTester t, _Mounted client) async {
      final shell = await pumpLinux(t, client: client);
      shell.container.read(mountControllerProvider);
      await t.pump(const Duration(seconds: 3));
      return shell;
    }

    CommandScope at(Shell shell, [Remote remote = kDrive]) =>
        shell.scope(place: CommandPlace(PlaceKind.cloud, remote));

    testWidgets('only what is mounted, and only that remote', (t) async {
      final client = _Mounted();
      final shell = await mount(t, client);
      const none = Remote(name: 'none', type: 's3', fs: 'none:');
      expect(MoreCommands.unmount.applies(at(shell, none)), isFalse);
      expect(MoreCommands.unmount.applies(at(shell)), isTrue);
      MoreCommands.unmount.call(at(shell));
      await t.pumpAndSettle();
      expect(client.unmounted, ['X:']);
      expect(client.mounted.keys, ['Y:']);
    }, variant: shellPlatform);

    testWidgets('waits for uploads, and says so', (t) async {
      final client = _Mounted()..waiting = 2;
      final shell = await mount(t, client);
      MoreCommands.unmount.call(at(shell));
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      expect(find.textContaining('2 files have been uploaded'), findsOneWidget);
      expect(shell.container.read(unmountWaitsProvider), {'X:': 2});
      await t.pump(kUnmountPoll * 2);
      expect(client.unmounted, isEmpty);
      client.waiting = 0;
      await t.pump(kUnmountPoll);
      await t.pumpAndSettle();
      expect(client.unmounted, ['X:']);
      expect(shell.container.read(unmountWaitsProvider), isEmpty);
    }, variant: shellPlatform);

    testWidgets('chosen again while it waits, it stays', (t) async {
      final client = _Mounted()..waiting = 1;
      final shell = await mount(t, client);
      MoreCommands.unmount.call(at(shell));
      await t.pump(const Duration(milliseconds: 100));
      expect(MoreCommands.unmount.label(at(shell)), 'Keep mounted');
      MoreCommands.unmount.call(at(shell));
      client.waiting = 0;
      await t.pump(kUnmountPoll * 3);
      await t.pumpAndSettle();
      expect(client.unmounted, isEmpty);
      expect(find.textContaining('stays mounted'), findsOneWidget);
    }, variant: shellPlatform);

    testWidgets('not when it cannot be known, and says why not', (t) async {
      final client = _Mounted()..silent = true;
      final shell = await mount(t, client);
      MoreCommands.unmount.call(at(shell));
      await t.pumpAndSettle();
      expect(client.unmounted, isEmpty);
      expect(find.textContaining('could not be checked'), findsOneWidget);

      client
        ..silent = false
        ..busy = true;
      MoreCommands.unmount.call(at(shell));
      await t.pumpAndSettle();
      expect(client.mounted.keys, contains('X:'));
      expect(find.textContaining('the drive is in use'), findsOneWidget);
    }, variant: shellPlatform);
  });
}

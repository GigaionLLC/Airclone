/// The path field of the Linux Style layout: its parts, typing a path, what is
/// offered meanwhile, and that a drop goes into the folder it was let go on.
library;

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/remotes_provider.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/ui/layout_kit/address.dart';
import 'package:airclone/src/ui/layout_kit/menu_panel.dart';
import 'package:airclone/src/ui/layout_kit/place_drop.dart';
import 'package:airclone/src/ui/linux/linux_header.dart';
import 'package:airclone/src/ui/linux/linux_path_field.dart';
import 'package:airclone/src/ui/linux/linux_path_text.dart';
import 'package:airclone/src/ui/native_drag.dart';
import 'package:airclone/src/ui/pane_drag.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/linux_rig.dart';
import 'support/shell_harness.dart';

typedef _K = LogicalKeyboardKey;

Map<String, dynamic> _entry(String path, {bool dir = false}) => {
  'Name': path.split('/').last,
  'Path': path,
  'IsDir': dir,
  'Size': dir ? -1 : 2048,
};

class _Tree extends ShellClient {
  /// Folders nobody may look into.
  final closed = <String>{};

  /// Folders that are not there, asked for by name.
  final gone = <String>{};

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    if (method == 'operations/list') {
      if (closed.contains(params?['remote'])) {
        calls.add((method, params!));
        throw Exception('403 forbidden');
      }
      if (gone.contains(params?['remote'])) {
        calls.add((method, params!));
        throw Exception('directory not found');
      }
    }
    return super.rpc(method, params);
  }
}

_Tree _tree() => _Tree()
  ..folders = {
    '': [
      _entry('Pets', dir: true),
      _entry('Photos', dir: true),
      _entry('.hidden', dir: true),
      _entry('plan.txt'),
    ],
    'Photos': [
      _entry('Photos/2026', dir: true),
      _entry('Photos/Photos', dir: true),
      _entry('Photos/sea.jpg'),
    ],
    'Photos/2026': [
      _entry('Photos/2026/May', dir: true),
      _entry('Photos/2026/sun.jpg'),
    ],
    'Photos/2026/May': [_entry('Photos/2026/May/dune.jpg')],
  };

final _header = find.byType(LinuxHeader);
Finder _part(String name) =>
    find.descendant(of: _header, matching: find.text(name));
final _field = find.descendant(
  of: find.byType(LinuxPathField),
  matching: find.byType(TextField),
);
TextEditingValue _typed(WidgetTester t) =>
    t.widget<TextField>(_field).controller!.value;

int _lists(ShellClient c) => c.sent('operations/list').length;

Future<void> _type(WidgetTester t, Shell shell, String text) async {
  await shell.press(_K.keyL, ctrl: true);
  await t.enterText(_field, text);
  await t.pumpAndSettle();
}

void main() {
  group('as text', () {
    const work = Remote(name: 'work', type: 'drive', fs: 'work:');
    const disk = Remote(name: 'C', type: 'local', fs: 'C:/', isLocal: true);
    const root = Remote(name: '/', type: 'local', fs: '/', isLocal: true);
    const home = Remote(
      name: 'Home',
      type: 'local',
      fs: 'C:/Users/me',
      isLocal: true,
    );

    test('cut before the last name, on every system', () {
      ({String head, String part}) cut(String typed, [Remote? at]) =>
          cutTyped(typed, current: at);
      expect(cut('work:Ph', work), (head: 'work:', part: 'Ph'));
      expect(cut('work:a/b:c', work), (head: 'work:a/', part: 'b:c'));
      expect(cut('/home/me', root), (head: '/home/', part: 'me'));
      expect(cut(r'C:\Users\m', work), (head: r'C:\Users\', part: 'm'));
      expect(cut(r'Users\m', disk), (head: r'Users\', part: 'm'));
      // A name on a remote or on Linux may have one in it.
      expect(cut(r'work:a\b', work), (head: 'work:', part: r'a\b'));
      expect(cut(r'/a\b', root), (head: '/', part: r'a\b'));
      expect(cut('Ph', work), (head: '', part: 'Ph'));
    });

    test('quotes of a copied path, and the own folder', () {
      expect(cleanTyped(r'"C:\My files"'), r'C:\My files');
      expect(cleanTyped('"quoted"'), '"quoted"');
      expect(cleanTyped('~/Music', home: home), 'C:/Users/me/Music');
      expect(cleanTyped('~', home: home), 'C:/Users/me/');
      expect(cleanTyped('~/Music'), '~/Music');
      expect(cleanTyped('~draft', home: home), '~draft');
      expect(cleanTyped(' a '), ' a ');
    });

    test('capitals count, but not on a Windows disk', () {
      expect(findName(disk, ['Users'], 'users'), 'Users');
      expect(findName(disk, ['Users', 'users'], 'users'), 'users');
      expect(findName(work, ['Users'], 'users'), isNull);
      expect(findName(root, ['Users'], 'users'), isNull);
    });

    test('offers only what is known, and remotes by name', () {
      List<String> offer(String typed, {Remote? at = work}) => [
        for (final s in suggestPaths(
          typed,
          current: at,
          places: const [disk, work],
          foldersIn: (r, p) =>
              r == work && p.isEmpty ? ['.git', 'Pets', 'Photos'] : null,
        ))
          s.text,
      ];
      expect(offer('work:p'), ['work:Pets/', 'work:Photos/']);
      expect(offer('work:'), ['work:Pets/', 'work:Photos/']);
      expect(offer('work:.'), ['work:.git/']);
      expect(offer('work:Photos/'), isEmpty);
      expect(offer('w'), ['work:']);
      expect(offer('w', at: null), ['work:']);
      expect(offer(r'C:\'), isEmpty);
    });
  });

  testWidgets('parts open, and the open folder is a way to type', (t) async {
    final shell = await pumpLinux(t, client: _tree());
    await shell.pane(0).navigateTo('Photos/2026/May');
    await t.pumpAndSettle();
    for (final name in ['work', 'Photos', '2026', 'May']) {
      expect(_part(name), findsOneWidget, reason: name);
    }
    await t.tap(_part('Photos'));
    await t.pumpAndSettle();
    expect(shell.state(0).path, 'Photos');
    // The name of the open folder, the empty space beside it, Ctrl+L and "/".
    final empty = t.getRect(find.byType(LinuxPathField)).center;
    for (final edit in <Future<void> Function()>[
      () => t.tap(_part('Photos')),
      () => t.tapAt(empty),
      () => shell.press(_K.keyL, ctrl: true),
      () => t.sendKeyEvent(_K.slash, character: '/'),
    ]) {
      await edit();
      await t.pumpAndSettle();
      expect(_typed(t).text, 'work:Photos');
      expect(_typed(t).selection.textInside(_typed(t).text), 'work:Photos');
      expect(t.widget<TextField>(_field).focusNode!.hasFocus, isTrue);
      await shell.press(_K.escape);
      expect(_field, findsNothing);
      expect(shell.state(0).path, 'Photos');
    }
    // And back to the files: a key is for them again.
    await shell.press(_K.keyA, ctrl: true);
    expect(shell.state(0).selected, hasLength(3));
  }, variant: shellPlatform);

  testWidgets('Enter first takes the suggestion, then goes', (t) async {
    final client = _tree();
    final shell = await pumpLinux(t, client: client);
    final before = _lists(client);
    await _type(t, shell, 'work:Pho');
    expect(find.textContaining('work:Photos/'), findsOneWidget);
    await t.sendKeyEvent(_K.enter);
    await t.pumpAndSettle();
    expect(_typed(t).text, 'work:Photos/');
    expect(shell.state(0).path, '');
    expect(_lists(client), before, reason: 'nothing is asked for it');
    await t.sendKeyEvent(_K.enter);
    await t.pumpAndSettle();
    expect(_field, findsNothing);
    expect(shell.state(0).path, 'Photos');

    // Down picks, Tab takes; a folder that was open before is still known.
    await _type(t, shell, 'work:p');
    await t.sendKeyEvent(_K.arrowDown);
    await t.sendKeyEvent(_K.arrowDown);
    await t.sendKeyEvent(_K.tab);
    await t.pumpAndSettle();
    expect(_typed(t).text, 'work:Photos/');
    // A press on one does the same.
    await t.enterText(_field, 'work:pe');
    await t.pumpAndSettle();
    await t.tap(find.textContaining('work:Pets/'));
    await t.pumpAndSettle();
    expect(_typed(t).text, 'work:Pets/');
    await shell.press(_K.escape);
    expect(shell.state(0).path, 'Photos');
  }, variant: shellPlatform);

  testWidgets('the same address again asks for nothing', (t) async {
    final client = _tree();
    final shell = await pumpLinux(t, client: client);
    final before = _lists(client);
    await shell.press(_K.keyL, ctrl: true);
    await t.sendKeyEvent(_K.enter);
    await t.pumpAndSettle();
    expect(_field, findsNothing);
    expect(_lists(client), before);
  }, variant: shellPlatform);

  testWidgets('a file opens its folder and is selected', (t) async {
    final shell = await pumpLinux(t, client: _tree());
    await _type(t, shell, 'work:Photos/2026/sun.jpg');
    await t.sendKeyEvent(_K.enter);
    await t.pumpAndSettle();
    expect(shell.state(0).path, 'Photos/2026');
    expect(shell.state(0).selected, {'sun.jpg'});
    // One in the folder that is open: nothing else moves.
    await _type(t, shell, 'box:plan.txt');
    await t.sendKeyEvent(_K.enter);
    await t.pumpAndSettle();
    expect(shell.state(0).remote, kBox);
    expect(shell.state(0).selected, {'plan.txt'});
  }, variant: shellPlatform);

  testWidgets('what is not there is said, and the folder stays', (t) async {
    final client = _tree();
    final shell = await pumpLinux(t, client: client);
    await shell.pane(0).navigateTo('Photos');
    shell.pane(0).selectOnly('sea.jpg');
    await t.pumpAndSettle();
    for (final (typed, why) in [
      ('work:Photos/Nope', 'There is no "Nope" in work:Photos.'),
      ('nope:x', 'There is no remote called "nope".'),
      (r'Q:\x', 'There is no disk "Q:".'),
      ('', 'Type a folder, like work:Photos.'),
      ('work:../x', 'Type the whole path, without "." or "..".'),
    ]) {
      await _type(t, shell, typed);
      await t.sendKeyEvent(_K.enter);
      await t.pumpAndSettle();
      expect(find.text(why), findsOneWidget, reason: typed);
      expect(_typed(t).text, typed);
      expect(shell.state(0).path, 'Photos');
      expect(shell.state(0).selected, {'sea.jpg'});
      await shell.press(_K.escape);
      expect(find.text(why), findsNothing);
    }
  }, variant: shellPlatform);

  testWidgets('a folder inside one that may not be listed still opens', (
    t,
  ) async {
    final client = _tree()
      ..closed.add('Photos')
      ..gone.add('Photos/Nope');
    final shell = await pumpLinux(t, client: client);
    await _type(t, shell, 'work:Photos/Nope');
    await t.sendKeyEvent(_K.enter);
    await t.pumpAndSettle();
    expect(find.text('There is no work:Photos/Nope.'), findsOneWidget);
    expect(shell.state(0).path, '');
    await t.enterText(_field, 'work:Photos/2026');
    await t.sendKeyEvent(_K.enter);
    await t.pumpAndSettle();
    expect(shell.state(0).path, 'Photos/2026');
  }, variant: shellPlatform);

  testWidgets(
    'a deep path keeps the open folder in sight; the wheel moves it',
    (t) async {
      final client = _tree();
      final deep = [for (var i = 0; i < 30; i++) 'A long name $i'].join('/');
      client.folders![deep] = [_entry('$deep/x.txt')];
      final shell = await pumpLinux(t, client: client);
      await shell.pane(0).navigateTo(deep);
      await t.pumpAndSettle();
      bool inSight(String name) {
        final field = t.getRect(find.byType(LinuxPathField));
        final r = t.getRect(_part(name));
        return r.left >= field.left && r.right <= field.right;
      }

      expect(inSight('A long name 29'), isTrue);
      expect(inSight('A long name 0'), isFalse);
      expect(inSight('work'), isTrue, reason: 'the remote stays');
      for (final width in [1000.0, 700.0, 1600.0]) {
        await shell.resize(Size(width, 800));
        await t.pumpAndSettle();
        final now = t.getRect(find.byType(LinuxPathField));
        expect(t.getRect(_part('A long name 29')).right, lessThan(now.right));
      }
      final mouse = TestPointer(1, PointerDeviceKind.mouse);
      mouse.hover(t.getCenter(find.byType(LinuxPathField)));
      await t.sendEventToBinding(mouse.scroll(const Offset(0, -9000)));
      await t.pumpAndSettle();
      expect(inSight('A long name 0'), isTrue);
      expect(inSight('work'), isTrue);
      await t.sendEventToBinding(mouse.scroll(const Offset(0, 9000)));
      await t.pumpAndSettle();
      expect(inSight('A long name 29'), isTrue);
    },
    variant: shellPlatform,
  );

  testWidgets('a part has a menu, and the middle button opens a tab behind', (
    t,
  ) async {
    final client = _tree();
    final shell = await pumpLinux(t, client: client);
    await shell.pane(0).navigateTo('Photos/2026');
    await t.pumpAndSettle();
    await t.tap(_part('Photos'), buttons: kSecondaryButton);
    await t.pumpAndSettle();
    final rows = [
      for (final p in t.widgetList<KitMenuPanel>(find.byType(KitMenuPanel)))
        for (final r in p.level.rows.whereType<KitMenuItem>()) r.label,
    ];
    expect(rows, ['Open', 'Open in new tab', 'Properties']);
    await shell.press(_K.escape);
    await t.tap(_part('2026'), buttons: kSecondaryButton);
    await t.pumpAndSettle();
    expect(find.byType(KitMenuPanel), findsNothing);

    final before = _lists(client);
    await t.tap(_part('work'), buttons: kMiddleMouseButton);
    await t.pumpAndSettle();
    final tabs = shell.container.read(windowTabsProvider);
    expect((tabs.tabs.length, tabs.current), (2, 0));
    expect(shell.state(0).path, 'Photos/2026');
    expect(_lists(client), before, reason: 'not listed until it is shown');
  }, variant: shellPlatform);

  testWidgets('a drop on a part goes into that folder, not into the open one', (
    t,
  ) async {
    final client = _tree()..features = {'Move': true, 'Copy': true};
    final shell = await pumpLinux(t, client: client);
    await shell.pane(0).navigateTo('Photos/2026/May');
    await t.pumpAndSettle();
    final files = PaneDragData(kDrive, 'Photos/2026/May', [
      RcloneFile.fromJson(_entry('Photos/2026/May/dune.jpg')),
    ]);
    final area = find.ancestor(
      of: _part('Photos'),
      matching: find.byType(KitPlaceDropArea),
    );
    final state = t.state<KitPlaceDropAreaState>(area);
    state.over(files, t.getCenter(area));
    await t.pump();
    expect(find.text('Move to Photos'), findsOneWidget);
    t
        .widget<NativePaneDropRegion>(
          find.descendant(
            of: area,
            matching: find.byType(NativePaneDropRegion),
          ),
        )
        .onDrop!(files);
    await t.pumpAndSettle();
    final sent = client.sent('operations/movefile').single;
    expect(
      (sent['srcFs'], sent['srcRemote'], sent['dstFs'], sent['dstRemote']),
      ('work:', 'Photos/2026/May/dune.jpg', 'work:', 'Photos/dune.jpg'),
    );
    expect(shell.state(0).path, 'Photos/2026/May');
  }, variant: shellPlatform);

  testWidgets('no remote, and a console', (t) async {
    final shell = await pumpLinux(t, open: null, client: _tree());
    expect(_part(linuxPlaces), findsOneWidget);
    await _type(t, shell, 'work:Photos');
    await t.sendKeyEvent(_K.enter);
    await t.pumpAndSettle();
    expect(shell.state(0).remote, kDrive);
    expect(shell.state(0).path, 'Photos');
    shell.pane(0).newConsoleTab();
    await t.pumpAndSettle();
    await shell.press(_K.keyL, ctrl: true);
    expect(_part('Console'), findsWidgets);
    expect(_field, findsNothing);
    expect(shell.container.read(remotesProvider).hasValue, isTrue);
  }, variant: shellPlatform);
}

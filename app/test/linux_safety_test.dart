/// Attempts to make a key act on something that was not seen or not chosen, in
/// the corners between searching, switching and folders open in place.
library;

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/recycle_bin.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/ui/linux/linux_bubble.dart';
import 'package:airclone/src/ui/linux/linux_preview.dart';
import 'package:airclone/src/ui/linux/linux_search_field.dart';
import 'package:airclone/src/ui/linux/linux_sidebar.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_bin.dart';
import 'support/linux_files_rig.dart';
import 'support/linux_rig.dart';
import 'support/shell_harness.dart';

typedef _K = LogicalKeyboardKey;

/// Also answers a scan of everything below a folder.
class _Client extends LinuxFilesClient {
  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    final deep =
        method == 'operations/list' &&
        '${params?['opt']}'.contains('recurse: true');
    if (!deep) return super.rpc(method, params);
    final from = '${params?['remote']}';
    return {
      'list': [
        for (final MapEntry(:key, :value) in folders!.entries)
          if (from.isEmpty || key == from || key.startsWith('$from/')) ...value,
      ],
    };
  }
}

_Client _files() => _Client()..folders = linuxFiles().folders;

void main() {
  /// Puts [word] in the search as typing does.
  Future<void> search(WidgetTester t, Shell shell, String word) async {
    await shell.press(_K.keyF, ctrl: true);
    await t.enterText(
      find.descendant(
        of: find.byType(LinuxSearchField),
        matching: find.byType(EditableText),
      ),
      word,
    );
    await t.pumpAndSettle();
  }

  Future<void> below(WidgetTester t, Shell shell) async {
    shell.pane(0).setSearchScope(SearchScope.subfolders);
    await t.pumpAndSettle();
  }

  for (final how in ['F5', 'a finished job', 'another tab and back']) {
    testWidgets('a result that was picked is still the one after $how', (
      t,
    ) async {
      final shell = await pumpLinux(t, client: _files());
      await search(t, shell, 'a');
      await below(t, shell);
      await shell.click('Beach/sand.txt');
      expect(shell.state(0).search.selectedPath, 'Beach/sand.txt');
      switch (how) {
        case 'F5':
          await shell.press(_K.f5);
        case 'a finished job':
          await shell.pane(0).refresh();
          await t.pumpAndSettle();
        default:
          await shell.press(_K.keyT, ctrl: true);
          await shell.pane(0).refresh();
          await t.pumpAndSettle();
          await shell.press(_K.pageUp, ctrl: true);
      }
      await t.pumpAndSettle();
      expect(shell.state(0).search.selectedPath, 'Beach/sand.txt');
      await shell.press(_K.delete);
      await shell.sayYes();
      expect(shell.deleted, ['deletefile Beach/sand.txt']);
    }, variant: shellPlatform);
  }

  testWidgets('a result that was picked and is gone leaves none', (t) async {
    final client = _files();
    final shell = await pumpLinux(t, client: client);
    await search(t, shell, 'a');
    await below(t, shell);
    await shell.click('Beach/sand.txt');
    client.folders = {
      for (final MapEntry(:key, :value) in client.folders!.entries)
        key: [
          for (final f in value)
            if (f['Name'] != 'sand.txt') f,
        ],
    };
    await shell.press(_K.f5);
    expect(shell.state(0).search.selectedPath, isNull);
    await shell.press(_K.delete);
    expect(find.text('Delete'), findsNothing);
  }, variant: shellPlatform);

  testWidgets('folders open in place: only what matches is a result', (
    t,
  ) async {
    final shell = await pumpLinux(t, client: _files());
    await shell.options((o) => o.copyWith(foldersOpen: true));
    await shell.pane(0).expandNode('Beach');
    await t.pumpAndSettle();
    await search(t, shell, 'sand');
    // Beach is there to say where it is.
    expect(shell.names, ['Beach', 'Beach/sand.txt']);
    expect(shell.selected, {'Beach/sand.txt'});
    await shell.press(_K.arrowDown);
    await shell.press(_K.keyA, ctrl: true);
    expect(shell.selected, {'Beach/sand.txt'});
    await shell.press(_K.delete);
    await shell.sayYes();
    expect(shell.deleted, ['deletefile Beach/sand.txt']);
  }, variant: shellPlatform);

  testWidgets('a file and a folder with one path, among the results', (
    t,
  ) async {
    final client = _Client()
      ..folders = {
        '': [linuxEntry('Sub', dir: true)],
        'Sub': [linuxEntry('Sub/same', dir: true), linuxEntry('Sub/same')],
        'Sub/same': [linuxEntry('Sub/same/kept.txt')],
      };
    final shell = await pumpLinux(t, client: client);
    await search(t, shell, 'same');
    await below(t, shell);
    final both = shell.item('Sub/same');
    expect(both, findsNWidgets(2));
    Offset at(int i) => t.getTopLeft(both.at(i)) + const Offset(60, 12);
    for (final (i, method) in const [(1, 'deletefile'), (0, 'purge')]) {
      client.calls.clear();
      await shell.clickAt(at(i));
      expect(shell.state(0).search.selectedHit!.entry.isDir, i == 0);
      // Still that one after the folders were looked through again.
      await shell.press(_K.f5);
      expect(shell.state(0).search.selectedHit!.entry.isDir, i == 0);
      await shell.press(_K.delete);
      await shell.sayYes();
      expect(shell.deleted, ['$method Sub/same'], reason: 'result $i');
    }
    // Something picked the path, and did not say which of them.
    shell.pane(0).selectSearchHit('Sub/same');
    await t.pumpAndSettle();
    await shell.press(_K.delete);
    expect(find.text('Delete'), findsNothing);
    for (final (i, method) in const [(1, 'deletefile'), (0, 'purge')]) {
      client.calls.clear();
      await shell.clickAt(at(i), buttons: kSecondaryButton);
      await t.tap(find.text('Delete\u2026'));
      await shell.sayYes();
      expect(shell.deleted, ['$method Sub/same'], reason: 'result $i');
    }
  }, variant: shellPlatform);

  testWidgets('the preview of a file is about the file, not about the folder '
      'with its path', (t) async {
    final client = _Client()
      ..folders = {
        '': [linuxEntry('Sub', dir: true)],
        'Sub': [linuxEntry('Sub/same', dir: true), linuxEntry('Sub/same')],
        'Sub/same': [linuxEntry('Sub/same/kept.txt')],
      };
    final shell = await pumpLinux(t, client: client);
    await search(t, shell, 'same');
    await below(t, shell);
    // The file is the second of the two.
    await shell.clickAt(
      t.getTopLeft(shell.item('Sub/same').at(1)) + const Offset(60, 12),
      buttons: kSecondaryButton,
    );
    await t.tap(find.text('Preview'));
    await t.pumpAndSettle();
    final preview = t.widget<LinuxPreview>(find.byType(LinuxPreview));
    expect(preview.first.file.isDir, isFalse);
    await shell.press(_K.delete);
    await shell.sayYes();
    expect(shell.deleted, ['deletefile Sub/same']);
  }, variant: shellPlatform);

  testWidgets('with the keyboard on a place no key takes files', (t) async {
    final shell = await pumpLinux(t, client: linuxFiles());
    await shell.click('apple.txt');
    bool onPlace() =>
        FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<LinuxSidebar>() !=
        null;
    for (var i = 0; i < 7 && !onPlace(); i++) {
      await shell.press(_K.f6);
    }
    await shell.press(_K.arrowDown);
    expect(onPlace(), isTrue);
    for (final shift in [false, true]) {
      await shell.press(_K.delete, shift: shift);
      expect(find.text('Cancel'), findsNothing, reason: 'Shift: $shift');
    }
    expect(shell.deleted, isEmpty);
  }, variant: shellPlatform);

  testWidgets('Ctrl+Space shows what it takes', (t) async {
    final shell = await pumpLinux(t, client: linuxManyFiles(300));
    await shell.click('file 0.txt');
    final at = shell.at('file 0.txt');
    await t.sendEventToBinding(
      PointerScrollEvent(position: at, scrollDelta: const Offset(0, 4000)),
    );
    await t.pumpAndSettle();
    expect(shell.item('file 0.txt'), findsNothing);
    await shell.press(_K.space, ctrl: true);
    await shell.press(_K.space, ctrl: true);
    expect(shell.selected, {'file 0.txt'});
    expect(shell.item('file 0.txt'), findsOneWidget);
  }, variant: shellPlatform);

  testWidgets('keys with no frame between them', (t) async {
    final shell = await pumpLinux(t, client: _files());
    await shell.click('apple.txt');
    await shell.click('dune.txt', hold: _K.controlLeft);
    // The search, and Delete before it is drawn.
    await t.sendKeyEvent(_K.keyB, character: 'b');
    await t.sendKeyEvent(_K.delete);
    await t.pumpAndSettle();
    expect(find.text('Delete'), findsNothing);
    await shell.press(_K.escape);
    expect(shell.selected, {'apple.txt', 'dune.txt'});
    // Into a folder, and the same keys again before it is there.
    await shell.click('Beach');
    await t.sendKeyEvent(_K.enter);
    await t.sendKeyEvent(_K.enter);
    await t.sendKeyEvent(_K.delete);
    await t.pumpAndSettle();
    expect(shell.state(0).path, 'Beach');
    expect(find.text('Delete'), findsNothing);
    expect(shell.deleted, isEmpty);
    // Twice Delete asks once.
    await shell.click('Beach/sand.txt');
    await t.sendKeyEvent(_K.delete);
    await t.sendKeyEvent(_K.delete);
    await t.pumpAndSettle();
    await shell.press(_K.enter);
    expect(shell.deleted, isEmpty);
    expect(find.text('Delete'), findsNothing);
  }, variant: shellPlatform);

  testWidgets('two sides on one folder: each has its own selection', (t) async {
    final shell = await pumpLinux(t, client: _files(), dual: true);
    await shell.pane(1).open(kDrive);
    await t.pumpAndSettle();
    Finder on(int side, String path) => shell.item(path).at(side);
    Future<void> click(int side, String path) =>
        shell.clickAt(t.getTopLeft(on(side, path)) + const Offset(60, 12));
    await click(0, 'apple.txt');
    await click(1, 'dune.txt');
    // By key to the other side and back, with no frame between.
    await search(t, shell, 'zeb');
    expect(shell.state(0).selected, {'apple.txt'});
    await click(0, 'coast.jpg');
    await shell.press(_K.delete);
    await shell.sayYes();
    expect(shell.deleted, ['deletefile coast.jpg']);
    expect(shell.state(1).selected, {'zebra.pdf'});
    shell.client.calls.clear();
    // The right side ends its search; the left one is not touched by that.
    await click(1, 'zebra.pdf');
    await shell.press(_K.escape);
    await shell.press(_K.delete);
    await shell.sayYes();
    expect(shell.deleted, ['deletefile zebra.pdf']);
  }, variant: shellPlatform);

  testWidgets('a press before a change is drawn is about nothing', (t) async {
    final client = _files();
    final shell = await pumpLinux(t, client: client);
    final tabs = shell.container.read(windowTabsProvider.notifier)
      ..openNew(remote: kBox);
    await t.pumpAndSettle();
    final dune = shell.at('dune.txt');
    // The other remote has a file of that name too.
    tabs.select(shell.container.read(windowTabsProvider).tabs.first.id);
    expect(shell.state(0).remote, kDrive);
    for (final buttons in [kPrimaryButton, kSecondaryButton]) {
      await t.tapAt(dune, buttons: buttons, kind: PointerDeviceKind.mouse);
      await t.sendKeyEvent(_K.arrowDown);
    }
    await t.pumpAndSettle();
    expect(shell.selected, isEmpty);
    expect(find.text('Delete\u2026'), findsNothing);
    expect(shell.state(0).remote, kDrive);

    // Rows moved: another file is where this one is seen.
    client.folders = {
      ...client.folders!,
      '': [linuxEntry('aaa.txt'), ...client.folders!['']!],
    };
    final apple = shell.at('apple.txt');
    await shell.pane(0).refresh();
    expect(shell.state(0).entries.any((f) => f.name == 'aaa.txt'), isTrue);
    await t.tapAt(apple, kind: PointerDeviceKind.mouse);
    await t.sendKeyEvent(_K.delete);
    await t.pumpAndSettle();
    expect(shell.selected, isEmpty);
    expect(find.text('Delete'), findsNothing);
    // And once it is drawn it works.
    await shell.clickAt(apple);
    expect(shell.selected, {'aaa.txt'});
    expect(client.writes, isEmpty);
  }, variant: shellPlatform);

  testWidgets('with a trash, which asks nothing', (t) async {
    const disk = Remote(name: 'Disk', type: 'local', fs: '/d/', isLocal: true);
    final bin = FakeBin();
    final client = _files();
    final shell = await pumpLinux(
      t,
      client: client,
      open: disk,
      overrides: [recycleBinProvider.overrideWithValue(bin)],
    );
    // Delete right after F2 is about the name.
    await shell.click('apple.txt');
    await t.sendKeyEvent(_K.f2);
    await t.sendKeyEvent(_K.delete);
    await t.pumpAndSettle();
    expect(bin.held, isEmpty);
    expect(find.byType(LinuxBubble), findsOneWidget);
    await shell.press(_K.escape);

    // The menu says where it goes.
    await shell.click('apple.txt', buttons: kSecondaryButton);
    expect(find.text('Move to Trash'), findsOneWidget);
    await shell.press(_K.escape);

    // A search: only the result that is seen to be selected, and only once
    // however long the key is held.
    await search(t, shell, 'a');
    await below(t, shell);
    await shell.click('Beach/sand.txt');
    await t.sendKeyDownEvent(_K.delete);
    for (var i = 0; i < 4; i++) {
      await t.sendKeyRepeatEvent(_K.delete);
      await t.pump(const Duration(milliseconds: 50));
    }
    await t.sendKeyUpEvent(_K.delete);
    await t.pumpAndSettle();
    expect(bin.held, ['/d/|Beach/sand.txt']);

    // Past it there is always the question.
    await shell.press(_K.escape);
    await shell.press(_K.escape);
    await shell.click('dune.txt');
    await shell.press(_K.delete, shift: true);
    expect(find.textContaining('permanently'), findsWidgets);
    expect(client.writes, isEmpty);
    await shell.sayYes();
    expect(shell.deleted, ['deletefile dune.txt']);
    expect(bin.held, hasLength(1));
  }, variant: shellPlatform);

  testWidgets('view, layout and tab change in the middle of results', (
    t,
  ) async {
    final shell = await pumpLinux(t, client: _files());
    await shell.click('apple.txt');
    await search(t, shell, 'sand');
    await below(t, shell);
    expect(shell.state(0).search.selectedPath, 'Beach/sand.txt');
    await shell.press(_K.arrowDown);
    await shell.press(_K.digit2, ctrl: true);
    await shell.use(AppLayout.explorer);
    await shell.use(AppLayout.linux);
    await shell.options((o) => o.copyWith(foldersOpen: true));
    await shell.press(_K.digit1, ctrl: true);
    expect(shell.names, ['Beach/sand.txt']);
    expect(shell.state(0).search.selectedPath, 'Beach/sand.txt');
    await shell.press(_K.delete);
    await shell.sayYes();
    expect(shell.deleted, ['deletefile Beach/sand.txt']);
    await shell.press(_K.escape);
    expect(shell.selected, {'apple.txt'});
  }, variant: shellPlatform);
}

import 'package:airclone/src/state/clipboard_controller.dart';
import 'package:airclone/src/state/layout_options.dart';
import 'package:airclone/src/ui/column_header.dart' show SortKey;
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/layout_kit/drag.dart';
import 'package:airclone/src/ui/layout_kit/rename_field.dart';
import 'package:airclone/src/ui/mac/mac_file_area.dart';
import 'package:airclone/src/ui/mac/mac_list_header.dart';
import 'package:airclone/src/ui/mac/mac_list_row.dart';
import 'package:airclone/src/ui/mac/mac_style.dart';
import 'package:airclone/src/ui/native_drag.dart';
import 'package:airclone/src/ui/pane_drag.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/mac_files.dart';
import 'support/mac_rig.dart';
import 'support/shell_harness.dart';

Set<String> _picked(Shell shell) => shell.state(0).tree.selected;

MacListRow _row(WidgetTester t, String name) => t.widget<MacListRow>(
  find.byWidgetPredicate((w) => w is MacListRow && w.item.file.name == name),
);

void main() {
  testWidgets('folders fold out in place, by arrow and by key', (t) async {
    final shell = await pumpMac(t, client: FilesClient());
    expect(namesOf(t), [
      'Archive',
      'Photos',
      'alpha.pdf',
      'beta.txt',
      'Photo 2.txt',
      'Photo 10.txt',
      'unknown.bin',
    ]);
    await clickFile(t, 'Photos');
    await shell.press(LogicalKeyboardKey.arrowRight);
    expect(namesOf(t).sublist(1, 5), ['Photos', '2025', 'one.jpg', 'two.jpg']);
    // Each level is further in.
    final step =
        t.getTopLeft(rowText('one.jpg')).dx -
        t.getTopLeft(rowText('Photos')).dx;
    expect(step, MacSizes.listIndent);
    // Left from a file goes to its folder, and there folds that in.
    await clickFile(t, 'two.jpg');
    expect(_picked(shell), {'Photos/two.jpg'});
    await shell.press(LogicalKeyboardKey.arrowLeft);
    expect(_picked(shell), {'Photos'});
    await shell.press(LogicalKeyboardKey.arrowLeft);
    expect(namesOf(t), isNot(contains('one.jpg')));
    // The arrow folds and selects nothing.
    await shell.press(LogicalKeyboardKey.escape);
    final row = t.getRect(rowOf('Photos'));
    await t.tapAt(
      Offset(row.left + MacSizes.listInset + 8, row.center.dy),
      kind: PointerDeviceKind.mouse,
    );
    await t.pumpAndSettle();
    expect(namesOf(t), contains('one.jpg'));
    expect(_picked(shell), isEmpty);
  }, variant: shellPlatform);

  testWidgets('a click, Ctrl, Shift and the arrows select', (t) async {
    final shell = await pumpMac(t, client: FilesClient());
    await clickFile(t, 'alpha.pdf');
    await clickFile(t, 'Photo 2.txt', shift: true);
    expect(_picked(shell), {'alpha.pdf', 'beta.txt', 'Photo 2.txt'});
    await clickFile(t, 'beta.txt', ctrl: true);
    expect(_picked(shell), {'alpha.pdf', 'Photo 2.txt'});
    // The rows in between do not count when only one is clicked.
    await clickFile(t, 'Photo 10.txt');
    await shell.press(LogicalKeyboardKey.arrowDown);
    expect(_picked(shell), {'unknown.bin'});
    await shell.press(LogicalKeyboardKey.arrowUp, shift: true);
    expect(_picked(shell), {'unknown.bin', 'Photo 10.txt'});
    await shell.press(LogicalKeyboardKey.home);
    expect(_picked(shell), {'Archive'});
    // Typing finds a name.
    await t.sendKeyEvent(LogicalKeyboardKey.keyB, character: 'b');
    await t.pumpAndSettle();
    expect(_picked(shell), {'beta.txt'});
    await shell.press(LogicalKeyboardKey.escape);
    expect(_picked(shell), isEmpty);
  }, variant: shellPlatform);

  testWidgets('a box from the empty part of a row, over more than a screen', (
    t,
  ) async {
    final client = FilesClient()
      ..folders = {
        '': [
          for (var i = 0; i < 600; i++) file('f${'$i'.padLeft(3, '0')}.txt'),
        ],
      };
    final shell = await pumpMac(t, client: client);
    final area = t.getRect(find.byType(MacFileArea));
    final from = Offset(area.right - 30, t.getCenter(rowOf('f002.txt')).dy);
    final mouse = await t.startGesture(from, kind: PointerDeviceKind.mouse);
    await mouse.moveBy(const Offset(-40, 30));
    await t.pump();
    expect(find.byKey(const ValueKey('selection box')), findsOneWidget);
    // Held below the edge it goes on by itself.
    await mouse.moveTo(Offset(area.right - 80, area.bottom - 5));
    for (var i = 0; i < 700; i++) {
      await t.pump(const Duration(milliseconds: 30));
    }
    await mouse.up();
    await t.pumpAndSettle();
    final picked = _picked(shell);
    expect(picked.length, greaterThan(400));
    expect(picked, contains('f002.txt'));
    expect(picked, isNot(contains('f001.txt')));
    // Without a gap, although most of them were never drawn together.
    final last = picked.reduce((a, b) => a.compareTo(b) > 0 ? a : b);
    expect(picked.length, int.parse(last.substring(1, 4)) - 1);
  }, variant: shellPlatform);

  testWidgets('a right-click leaves the selection and draws a ring', (t) async {
    final shell = await pumpMac(t, client: FilesClient());
    await clickFile(t, 'alpha.pdf');
    await clickFile(t, 'beta.txt', right: true);
    expect(_picked(shell), {'alpha.pdf'});
    expect(_row(t, 'beta.txt').item.ringed, isTrue);
    expect(_row(t, 'alpha.pdf').item.ringed, isFalse);
    await t.tap(find.text('Copy "beta.txt"'), kind: PointerDeviceKind.mouse);
    await t.pumpAndSettle();
    final clip = shell.container.read(clipboardControllerProvider);
    expect([for (final f in clip.files) f.name], ['beta.txt']);
    expect(_row(t, 'beta.txt').item.ringed, isFalse);
    // On one of several that are selected it is for all of them.
    await clickFile(t, 'beta.txt', ctrl: true);
    await clickFile(t, 'beta.txt', right: true);
    expect(_row(t, 'beta.txt').item.ringed, isFalse);
    await t.tap(find.text('Copy 2 Items'), kind: PointerDeviceKind.mouse);
    await t.pumpAndSettle();
    expect(shell.container.read(clipboardControllerProvider).files.length, 2);
  }, variant: shellPlatform);

  testWidgets('Delete from the menu is for the ringed row alone', (t) async {
    final shell = await pumpMac(t, client: FilesClient());
    await shell.pane(0).expandNode('Photos');
    await t.pumpAndSettle();
    await clickFile(t, 'alpha.pdf');
    await clickFile(t, 'one.jpg', right: true);
    await t.tap(find.text('Delete\u2026'), kind: PointerDeviceKind.mouse);
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilledButton, 'Delete'));
    await t.pumpAndSettle();
    expect(shell.client.writes, ['operations/deletefile']);
    expect(
      shell.client.sent('operations/deletefile').single,
      containsPair('remote', 'Photos/one.jpg'),
    );
  }, variant: shellPlatform);

  testWidgets('with nothing selected Delete, Cut and Enter do nothing', (
    t,
  ) async {
    final shell = await pumpMac(t, client: FilesClient());
    await clickFile(t, 'beta.txt');
    await shell.press(LogicalKeyboardKey.escape);
    for (final key in [
      LogicalKeyboardKey.delete,
      LogicalKeyboardKey.enter,
      LogicalKeyboardKey.f2,
    ]) {
      await shell.press(key);
      expect(find.byType(KitRenameField), findsNothing);
      expect(find.byType(Dialog), findsNothing);
    }
    expect(shell.client.writes, isEmpty);
  }, variant: shellPlatform);

  testWidgets('Enter renames in place, in the folder the row is in', (t) async {
    final client = FilesClient();
    final shell = await pumpMac(t, client: client);
    await shell.pane(0).expandNode('Photos');
    await t.pumpAndSettle();
    await clickFile(t, 'one.jpg');
    await shell.press(LogicalKeyboardKey.enter);
    final box = t.widget<EditableText>(find.byType(EditableText).last);
    // Without its ending.
    expect(box.controller.selection.textInside('one.jpg'), 'one');
    // Keys for text stay in there.
    for (final key in [
      LogicalKeyboardKey.home,
      LogicalKeyboardKey.delete,
      LogicalKeyboardKey.space,
    ]) {
      await shell.press(key);
    }
    expect(client.writes, isEmpty);
    await t.enterText(find.byType(KitRenameField), 'first.jpg');
    await shell.press(LogicalKeyboardKey.enter);
    final sent = client.sent('operations/movefile').single;
    expect(
      (sent['srcRemote'], sent['dstRemote']),
      ('Photos/one.jpg', 'Photos/first.jpg'),
    );
    // The Enter that ended it starts no other, and the row is still selected.
    expect(find.byType(KitRenameField), findsNothing);
    expect(_picked(shell), {'Photos/first.jpg'});
  }, variant: shellPlatform);

  testWidgets('a name that is taken stays in the box, Esc drops it', (t) async {
    final client = FilesClient();
    final shell = await pumpMac(t, client: client);
    await clickFile(t, 'beta.txt');
    await shell.press(LogicalKeyboardKey.f2);
    await t.enterText(find.byType(KitRenameField), 'alpha.pdf');
    await shell.press(LogicalKeyboardKey.enter);
    expect(find.byType(KitRenameField), findsOneWidget);
    expect(find.textContaining('already exists here'), findsOneWidget);
    await shell.press(LogicalKeyboardKey.escape);
    expect(find.byType(KitRenameField), findsNothing);
    expect(client.writes, isEmpty);
    // Clicking elsewhere keeps a good one.
    await shell.press(LogicalKeyboardKey.f2);
    await t.enterText(find.byType(KitRenameField), 'gamma.txt');
    await clickFile(t, 'alpha.pdf');
    expect(client.sent('operations/movefile').single['dstRemote'], 'gamma.txt');
    expect(_picked(shell), {'alpha.pdf'});
  }, variant: shellPlatform);

  testWidgets('a rename that fails opens the box again with what was typed', (
    t,
  ) async {
    final client = FilesClient()..failRename = 'no space left';
    final shell = await pumpMac(t, client: client);
    await clickFile(t, 'beta.txt');
    await shell.press(LogicalKeyboardKey.enter);
    await t.enterText(find.byType(KitRenameField), 'gamma.txt');
    await shell.press(LogicalKeyboardKey.enter);
    expect(find.textContaining('no space left'), findsOneWidget);
    expect(
      t.widget<EditableText>(find.byType(EditableText).last).controller.text,
      'gamma.txt',
    );
  }, variant: shellPlatform);

  testWidgets('with endings off, a rename keeps the one it does not show', (
    t,
  ) async {
    final client = FilesClient();
    final shell = await pumpMac(t, client: client);
    shell.container
        .read(layoutOptionsProvider.notifier)
        .change((o) => o.copyWith(extensions: false));
    await t.pumpAndSettle();
    expect(find.text('beta.txt'), findsNothing);
    shell.pane(0).selectOnly('beta.txt');
    await t.pumpAndSettle();
    await shell.press(LogicalKeyboardKey.f2);
    expect(
      t.widget<EditableText>(find.byType(EditableText).last).controller.text,
      'beta',
    );
    await t.enterText(find.byType(KitRenameField), 'gamma');
    await shell.press(LogicalKeyboardKey.enter);
    expect(client.sent('operations/movefile').single['dstRemote'], 'gamma.txt');
  }, variant: shellPlatform);

  testWidgets('a slow second click on the name renames, a quick one opens', (
    t,
  ) async {
    final shell = await pumpMac(t, client: FilesClient());
    await clickFile(t, 'beta.txt');
    await t.pump(const Duration(seconds: 1));
    await clickFile(t, 'beta.txt');
    expect(find.byType(KitRenameField), findsNothing);
    await t.pump(const Duration(milliseconds: 600));
    await t.pumpAndSettle();
    expect(find.byType(KitRenameField), findsOneWidget);
    await shell.press(LogicalKeyboardKey.escape);
    await t.tap(find.text('Photos').last, kind: PointerDeviceKind.mouse);
    await t.pump(const Duration(milliseconds: 80));
    await t.tap(find.text('Photos').last, kind: PointerDeviceKind.mouse);
    await t.pumpAndSettle();
    expect(shell.state(0).path, 'Photos');
    // Going back selects nothing, and the keyboard is on the folder that was
    // left.
    await shell.pane(0).back();
    await t.pumpAndSettle();
    expect(_picked(shell), isEmpty);
    await shell.press(LogicalKeyboardKey.arrowDown);
    expect(_picked(shell), {'alpha.pdf'});
  }, variant: shellPlatform);

  testWidgets('the titles sort: newest and largest first, unknown last', (
    t,
  ) async {
    final shell = await pumpMac(t, client: FilesClient());
    List<String> files() => namesOf(t).skip(2).toList();
    Finder title(String text) => find.descendant(
      of: find.byType(MacListHeader),
      matching: find.text(text),
    );
    await t.tap(title('Size'));
    await t.pumpAndSettle();
    expect(files().first, 'Photo 2.txt');
    expect(files().last, 'unknown.bin');
    await t.tap(title('Size'));
    await t.pumpAndSettle();
    expect(files().first, 'Photo 10.txt');
    expect(files().last, 'unknown.bin');
    await t.tap(title('Date Modified'));
    await t.pumpAndSettle();
    expect(
      (shell.state(0).sortKey, shell.state(0).ascending),
      (SortKey.modified, false),
    );
    expect(files().first, 'alpha.pdf');
    expect(files().last, 'unknown.bin');
  }, variant: shellPlatform);

  testWidgets('columns: drag, double-click to fit, hide; rows follow', (
    t,
  ) async {
    await pumpMac(t, client: FilesClient());
    double width(MacListColumn c) => _row(t, 'beta.txt').columns[c]!;
    final header = t.getRect(find.byType(MacListHeader));
    final before = width(MacListColumn.modified);
    var edge = header.left + MacSizes.listInset;
    edge += width(MacListColumn.name) + before;
    await t.dragFrom(
      Offset(edge, header.center.dy),
      const Offset(-60, 0),
      kind: PointerDeviceKind.mouse,
    );
    await t.pumpAndSettle();
    expect(width(MacListColumn.modified), before - 60);
    final p = await SharedPreferences.getInstance();
    expect(p.getString('mac_list_columns_v1'), contains('modified'));

    // The name gave way, so its edge moved the other way.
    final nameEdge = Offset(
      header.left + MacSizes.listInset + width(MacListColumn.name),
      header.center.dy,
    );
    await t.tapAt(nameEdge, kind: PointerDeviceKind.mouse);
    await t.pump(const Duration(milliseconds: 60));
    await t.tapAt(nameEdge, kind: PointerDeviceKind.mouse);
    await t.pumpAndSettle();
    expect(width(MacListColumn.name), MacSizes.nameColumnLeast);

    await t.tapAt(
      header.topLeft + const Offset(300, 10),
      buttons: kSecondaryButton,
      kind: PointerDeviceKind.mouse,
    );
    await t.pumpAndSettle();
    // Never the name.
    expect(find.text('Name'), findsOneWidget);
    await t.tap(find.text('Kind').last);
    await t.pumpAndSettle();
    expect(_row(t, 'beta.txt').columns.keys, [
      MacListColumn.name,
      MacListColumn.modified,
      MacListColumn.size,
    ]);
  }, variant: shellPlatform);

  testWidgets('a drop goes into the folder the label names', (t) async {
    final client = FilesClient();
    final shell = await pumpMac(t, client: client);
    await shell.pane(0).expandNode('Photos');
    await t.pumpAndSettle();
    final data = PaneDragData(kBox, 'Inbox', [
      RcloneFile.fromJson(file('Inbox/new.txt')),
    ]);
    final monitor = t.state<KitDropMonitorState>(find.byType(KitDropMonitor));
    final region = t.widget<NativePaneDropRegion>(
      find.descendant(
        of: find.byType(MacFileArea),
        matching: find.byType(NativePaneDropRegion),
      ),
    );
    final origin = t.getTopLeft(find.byType(KitDropMonitor));
    // A new one every time, or the second is asked about.
    var n = 0;
    Future<Object?> drop(Offset global) async {
      client.calls.clear();
      final data = PaneDragData(kBox, 'Inbox', [
        RcloneFile.fromJson(file('Inbox/${++n}.txt')),
      ]);
      monitor.over(data, global - origin);
      await t.pump();
      region.onDrop!(data);
      monitor.over(data, const Offset(-1, -1));
      await t.pumpAndSettle();
      return client.sent('operations/copyfile').single['dstRemote'];
    }

    monitor.over(data, t.getCenter(rowOf('Archive')) - origin);
    await t.pump();
    expect(find.text('Copy to Archive'), findsOneWidget);
    expect(_row(t, 'Archive').item.dropTarget, isTrue);

    expect(await drop(t.getCenter(rowOf('Archive'))), 'Archive/$n.txt');
    // A row in a folded-out folder stands for that folder.
    expect(await drop(t.getCenter(rowOf('one.jpg'))), 'Photos/$n.txt');
    expect(await drop(t.getCenter(rowOf('2025'))), 'Photos/2025/$n.txt');
    // A file at the top, the titles, and the space below: the open folder.
    for (final at in [
      t.getCenter(rowOf('beta.txt')),
      t.getCenter(find.byType(MacListHeader)),
      t.getRect(find.byType(MacFileArea)).bottomCenter - const Offset(0, 9),
    ]) {
      expect(await drop(at), '$n.txt');
    }
    monitor.widget.onOver(null, null);
    await t.pumpAndSettle();
  }, variant: shellPlatform);

  testWidgets('files from another app go where the label says', (t) async {
    final client = FilesClient();
    final shell = await pumpMac(t, client: client);
    await shell.pane(0).expandNode('Photos');
    await t.pumpAndSettle();
    final monitor = t.state<KitDropMonitorState>(find.byType(KitDropMonitor));
    final origin = t.getTopLeft(find.byType(KitDropMonitor));
    final region = t.widget<NativePaneDropRegion>(
      find.descendant(
        of: find.byType(MacFileArea),
        matching: find.byType(NativePaneDropRegion),
      ),
    );
    monitor.over(null, t.getCenter(rowOf('2025')) - origin);
    await t.pump();
    expect(find.text('Copy to 2025'), findsOneWidget);
    client.calls.clear();
    region.onOsFiles!(['C:/nowhere/new.txt']);
    monitor.widget.onOver(null, null);
    await t.pumpAndSettle();
    expect(
      client.sent('operations/copyfile').single['dstRemote'],
      'Photos/2025/new.txt',
    );
  }, variant: shellPlatform);

  testWidgets('a drag held over a folder folds it out, and in when it leaves', (
    t,
  ) async {
    final shell = await pumpMac(t, client: FilesClient());
    final data = PaneDragData(kBox, '', [RcloneFile.fromJson(file('new.txt'))]);
    final monitor = t.state<KitDropMonitorState>(find.byType(KitDropMonitor));
    final origin = t.getTopLeft(find.byType(KitDropMonitor));
    final at = t.getCenter(rowOf('Photos')) - origin;
    monitor.over(data, at);
    await t.pump(const Duration(milliseconds: 500));
    monitor.over(data, at + const Offset(3, 0));
    expect(shell.state(0).tree.expanded, isEmpty);
    await t.pump(const Duration(milliseconds: 300));
    await t.pump();
    expect(shell.state(0).tree.expanded, {'Photos'});
    monitor.widget.onOver(null, null);
    await t.pump(const Duration(milliseconds: 400));
    expect(shell.state(0).tree.expanded, isEmpty);
    await t.pumpAndSettle();
  }, variant: shellPlatform);

  testWidgets('a drag carries what is selected in the folder it starts in', (
    t,
  ) async {
    final shell = await pumpMac(t, client: FilesClient());
    await shell.pane(0).expandNode('Photos');
    await t.pumpAndSettle();
    await clickFile(t, 'beta.txt');
    await clickFile(t, 'one.jpg', ctrl: true);
    await clickFile(t, 'two.jpg', ctrl: true);
    final mouse = await t.startGesture(
      t.getCenter(find.text('two.jpg')),
      kind: PointerDeviceKind.mouse,
    );
    final drag = t.widget<KitFilesDraggable>(find.byType(KitFilesDraggable));
    expect(drag.canStart(), isTrue);
    final data = drag.start()!;
    expect(data.parentPath, 'Photos');
    expect([for (final f in data.files) f.name], ['one.jpg', 'two.jpg']);
    await mouse.up();
    // The empty part of a row that is not selected is no handle.
    await clickFile(t, 'beta.txt');
    final row = t.getRect(rowOf('alpha.pdf'));
    final other = await t.startGesture(
      row.centerRight - const Offset(20, 0),
      kind: PointerDeviceKind.mouse,
    );
    expect(drag.canStart(), isFalse);
    await other.up();
    await t.pumpAndSettle();
  }, variant: shellPlatform);

  testWidgets('a new folder is made at once and named where it stands', (
    t,
  ) async {
    final client = FilesClient();
    client.folders!['']!.add(file('Untitled Folder', dir: true));
    final shell = await pumpMac(t, client: client);
    client.wait = const Duration(seconds: 2);
    await clickFile(t, 'beta.txt');
    AppCommands.newFolder.call(shell.scope());
    // What kind of remote it is, twice, the names, making it, a look whether it
    // is there, and the names again.
    await t.pump(const Duration(seconds: 13));
    await t.pumpAndSettle();
    // Never the one that was there under that name.
    expect(
      client.sent('operations/mkdir').single['remote'],
      'untitled folder 2',
    );
    expect(find.byType(KitRenameField), findsOneWidget);
    expect(_picked(shell), {'untitled folder 2'});
    client.wait = null;
    await t.enterText(find.byType(KitRenameField), 'Trips');
    await shell.press(LogicalKeyboardKey.enter);
    expect(client.folders!['']!.map((e) => e['Name']), contains('Trips'));
    expect(_picked(shell), {'Trips'});
    await t.pump(const Duration(seconds: 5));
  }, variant: shellPlatform);

  testWidgets('a new folder starts no rename once something else is picked', (
    t,
  ) async {
    final client = FilesClient();
    final shell = await pumpMac(t, client: client);
    client.wait = const Duration(seconds: 1);
    AppCommands.newFolder.call(shell.scope());
    await t.pump(const Duration(milliseconds: 100));
    await clickFile(t, 'beta.txt');
    await t.pump(const Duration(seconds: 5));
    await t.pumpAndSettle();
    expect(find.byType(KitRenameField), findsNothing);
    expect(_picked(shell), {'beta.txt'});
    client.wait = null;
    await t.pump(const Duration(seconds: 5));
  }, variant: shellPlatform);

  testWidgets('loading, empty and failed, in the pane and in a folder', (
    t,
  ) async {
    final client = FilesClient()..failList = {'': 'dial tcp: timeout'};
    final shell = await pumpMac(t, client: client);
    expect(find.text('Cannot show work'), findsOneWidget);
    client.failList = {'Photos': 'permission denied'};
    await t.tap(find.text('Try again'));
    await t.pumpAndSettle();
    expect(find.text('beta.txt'), findsOneWidget);
    await shell.pane(0).expandNode('Photos');
    await shell.pane(0).expandNode('Archive');
    await t.pumpAndSettle();
    expect(find.text('Empty folder'), findsOneWidget);
    expect(find.textContaining('Cannot show Photos'), findsOneWidget);
    client.failList = {};
    await t.tap(find.text('Try again'), kind: PointerDeviceKind.mouse);
    await t.pumpAndSettle();
    expect(find.text('one.jpg'), findsOneWidget);
    // A refresh that fails takes nothing away.
    await clickFile(t, 'one.jpg');
    client.failList = {'': 'dial tcp: timeout'};
    await shell.pane(0).refresh();
    await t.pumpAndSettle();
    expect(rowOf('one.jpg'), findsOneWidget);
    expect(_picked(shell), {'Photos/one.jpg'});
    // Above the files, and in the status bar.
    expect(find.textContaining('may be out of date'), findsNWidgets(2));
  }, variant: shellPlatform);

  testWidgets('a refresh keeps the place, the selection and what is folded', (
    t,
  ) async {
    final client = FilesClient()
      ..folders = {
        '': [for (var i = 100; i < 400; i++) file('f$i.txt')],
      };
    final shell = await pumpMac(t, client: client);
    shell.pane(0).selectOnly('f300.txt');
    await t.pumpAndSettle();
    final at = t.getTopLeft(rowOf('f300.txt'));
    client.folders!['']!.add(file('f999.txt'));
    await shell.pane(0).refresh();
    await t.pumpAndSettle();
    expect(t.getTopLeft(rowOf('f300.txt')), at);
    expect(_picked(shell), {'f300.txt'});
  }, variant: shellPlatform);

  testWidgets('10,000 files: only what is in view is built', (t) async {
    final client = FilesClient()
      ..folders = {
        '': [for (var i = 0; i < 10000; i++) file('f$i.txt')],
      };
    final shell = await pumpMac(t, client: client);
    await shell.press(LogicalKeyboardKey.home);
    await shell.press(LogicalKeyboardKey.end);
    expect(_picked(shell), {'f9999.txt'});
    expect(find.byType(MacListRow).evaluate().length, lessThan(80));
  }, variant: shellPlatform);

  testWidgets('a screen reader hears each row, and can open and fold it', (
    t,
  ) async {
    final handle = t.ensureSemantics();
    final shell = await pumpMac(t, client: FilesClient());
    final row = find.semantics.byLabel(RegExp('^Photos, Folder'));
    expect(row, findsOne);
    t.semantics.tap(row);
    await t.pumpAndSettle();
    expect(_picked(shell), {'Photos'});
    t.semantics.customAction(
      row,
      const CustomSemanticsAction(label: 'Fold out'),
    );
    await t.pumpAndSettle();
    expect(shell.state(0).tree.expanded, {'Photos'});
    handle.dispose();
  }, variant: shellPlatform);
}

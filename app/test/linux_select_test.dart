/// Selecting, opening, dragging and deleting in the files of Linux Style. Each
/// test of something that changes files looks at the path it hits.
library;

import 'dart:async';

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/arranged_layout.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/same_disk.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/ui/layout_kit/drag.dart';
import 'package:airclone/src/ui/layout_kit/menu_panel.dart';
import 'package:airclone/src/ui/linux/linux_drag.dart';
import 'package:airclone/src/ui/linux/linux_file_area.dart';
import 'package:airclone/src/ui/linux/linux_grid_tile.dart';
import 'package:airclone/src/ui/linux/linux_list_header.dart';
import 'package:airclone/src/ui/native_drag.dart';
import 'package:airclone/src/ui/pane_drag.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:airclone/src/ui/touch.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/linux_files_rig.dart';
import 'support/linux_rig.dart';
import 'support/shell_harness.dart';
import 'support/thumb_harness.dart' show FakeEngine;

typedef _K = LogicalKeyboardKey;

/// Takes bytes, as the engine of the Web UI does. The first waits for [first].
class _Uploads extends LinuxFilesClient implements ObjectUploader {
  final first = Completer<void>();
  final put = <String>[];

  @override
  Future<void> putObject(
    String fs,
    String remote,
    Stream<List<int>> bytes, {
    int? length,
  }) async {
    put.add('$fs$remote');
    if (put.length == 1) await first.future;
  }
}

void main() {
  Future<Shell> pump(WidgetTester t, {bool grid = true}) async {
    final shell = await pumpLinux(t, client: linuxFiles());
    if (grid) await shell.grid();
    return shell;
  }

  Offset empty(WidgetTester t) =>
      t.getBottomRight(find.byType(LinuxFileArea)) - const Offset(300, 80);

  group('the mouse', () {
    for (final grid in [true, false]) {
      final where = grid ? 'grid' : 'list';
      testWidgets('$where: click, Ctrl, Shift in reading order', (t) async {
        final shell = await pump(t, grid: grid);
        await shell.click('Beach');
        expect(shell.selected, {'Beach'});
        expect(shell.look('Beach').framed, isFalse);
        await shell.click('Trip', hold: _K.shiftLeft);
        expect(shell.selected, {'Beach', 'coast.jpg', 'dune.txt', 'Trip'});
        await shell.click('coast.jpg', hold: _K.controlLeft);
        expect(shell.selected, {'Beach', 'dune.txt', 'Trip'});
        // On a selected one, only the release lets go of the others.
        await shell.click('Trip');
        expect(shell.selected, {'Trip'});
        await shell.clickAt(empty(t));
        expect(shell.selected, isEmpty);
      }, variant: shellPlatform);
    }

    testWidgets('a right click keeps the selection it is on, and beside the '
        'items', (t) async {
      final shell = await pump(t);
      await shell.click('Beach');
      await shell.click('dune.txt', hold: _K.controlLeft);
      await shell.click('dune.txt', buttons: kSecondaryButton);
      expect(find.byType(KitMenuPanel), findsOneWidget);
      expect(shell.selected, {'Beach', 'dune.txt'});
      await shell.press(_K.escape);
      await shell.clickAt(empty(t), buttons: kSecondaryButton);
      expect(find.byType(KitMenuPanel), findsOneWidget);
      expect(find.text('Delete\u2026'), findsNothing);
      expect(shell.selected, {'Beach', 'dune.txt'});
      await shell.press(_K.escape);
      await shell.click('Trip', buttons: kSecondaryButton);
      expect(shell.selected, {'Trip'});
    }, variant: shellPlatform);

    testWidgets('a double click opens, a middle click opens a tab behind', (
      t,
    ) async {
      final shell = await pump(t);
      await shell.click('Trip', buttons: kMiddleMouseButton);
      final tabs = shell.container.read(windowTabsProvider);
      expect((tabs.tabs.length, tabs.current), (2, 0));
      expect(shell.state(0).path, '');
      await shell.click('Beach', times: 2);
      expect(shell.state(0).path, 'Beach');
    }, variant: shellPlatform);

    testWidgets('a box starts on empty space and takes what it touches', (
      t,
    ) async {
      final shell = await pump(t);
      final from = t.getBottomRight(shell.item('Beach')) + const Offset(8, 10);
      final drag = await t.startGesture(from, kind: PointerDeviceKind.mouse);
      await drag.moveTo(shell.at('Beach'));
      await t.pump();
      expect(find.byKey(const ValueKey('linux selection box')), findsOneWidget);
      expect(shell.selected, {'Beach'});
      await drag.moveTo(shell.at('apple.txt'));
      await t.pump();
      expect(shell.selected, {'apple.txt', 'Beach'});
      // Smaller again it lets go.
      await drag.moveTo(shell.at('Beach'));
      await t.pump();
      expect(shell.selected, {'Beach'});
      await drag.up();
      await t.pumpAndSettle();
      expect(shell.selected, {'Beach'});

      // Ctrl adds to what there is.
      await t.sendKeyDownEvent(_K.controlLeft);
      final more = await t.startGesture(
        t.getBottomRight(shell.item('dune.txt')) + const Offset(8, 10),
        kind: PointerDeviceKind.mouse,
      );
      await more.moveTo(shell.at('dune.txt'));
      await more.up();
      await t.sendKeyUpEvent(_K.controlLeft);
      await t.pumpAndSettle();
      expect(shell.selected, {'Beach', 'dune.txt'});
    }, variant: shellPlatform);

    testWidgets('a box holds while it scrolls over 500 rows', (t) async {
      final shell = await pumpLinux(t, client: linuxManyFiles(700));
      final area = t.getRect(find.byType(LinuxFileArea));
      final drag = await t.startGesture(
        Offset(area.left + 5, area.top + 60),
        kind: PointerDeviceKind.mouse,
      );
      await drag.moveTo(Offset(area.left + 300, area.bottom - 60));
      await t.pump();
      final before = shell.selected.length;
      await drag.moveTo(Offset(area.left + 300, area.bottom + 30));
      while (shell.selected.length < 500) {
        await t.pump(const Duration(seconds: 1));
      }
      expect(before, lessThan(20));
      expect(shell.selected, containsAll(['file 0.txt', 'file 400.txt']));
      await drag.up();
      await t.pumpAndSettle();
      expect(shell.selected.length, greaterThanOrEqualTo(500));
      await shell.press(_K.escape);
      expect(shell.selected.length, greaterThanOrEqualTo(500));
    }, variant: shellPlatform);
  });

  group('the keys', () {
    testWidgets('the first arrow takes the first item; Shift extends in '
        'reading order', (t) async {
      final shell = await pump(t);
      await shell.press(_K.arrowDown);
      expect(shell.selected, {'apple.txt'});
      expect(shell.look('apple.txt').framed, isTrue);
      await shell.press(_K.arrowRight);
      expect(shell.selected, {'Beach'});
      await shell.press(_K.arrowDown, shift: true);
      expect(shell.selected, {
        'Beach', 'coast.jpg', 'dune.txt', 'Trip', 'zebra.pdf', '.profile', //
      });
      await shell.press(_K.home);
      expect(shell.selected, {'apple.txt'});
      await shell.press(_K.end);
      expect(shell.selected, {'.profile'});
    }, variant: shellPlatform);

    testWidgets('Ctrl moves only the frame, Ctrl+Space picks, Esc keeps', (
      t,
    ) async {
      final shell = await pump(t);
      await shell.click('apple.txt');
      await shell.press(_K.arrowRight, ctrl: true);
      await shell.press(_K.arrowRight, ctrl: true);
      expect(shell.selected, {'apple.txt'});
      expect(shell.look('coast.jpg').framed, isTrue);
      expect(shell.look('apple.txt').framed, isFalse);
      await shell.press(_K.space, ctrl: true);
      expect(shell.selected, {'apple.txt', 'coast.jpg'});
      await shell.press(_K.escape);
      expect(shell.selected, {'apple.txt', 'coast.jpg'});
      await shell.press(_K.space, ctrl: true);
      expect(shell.selected, {'apple.txt'});
    }, variant: shellPlatform);

    testWidgets('from right to left, Left goes on and a click hits what is '
        'drawn there', (t) async {
      final client = linuxFiles();
      SharedPreferences.setMockInitialValues({});
      t.view.physicalSize = const Size(1000, 700);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(
        ProviderScope(
          overrides: [
            engineControllerProvider.overrideWith(() => FakeEngine(client)),
          ],
          child: MaterialApp(
            theme: AppTheme.build(Skin.gnome, Brightness.light),
            home: const Directionality(
              textDirection: TextDirection.rtl,
              child: Scaffold(body: LinuxFileArea(pane: 0)),
            ),
          ),
        ),
      );
      final c = ProviderScope.containerOf(
        t.element(find.byType(LinuxFileArea)),
      );
      c.read(arrangedLayoutProvider.notifier).state = AppLayout.linux;
      final pane = c.read(paneProvider(0).notifier);
      await pane.open(kDrive);
      pane.setViewMode(ViewMode.grid);
      await t.pumpAndSettle();
      Set<String> selected() => c.read(paneProvider(0)).selected;
      Finder tile(String name) => find.byWidgetPredicate(
        (w) => w is LinuxGridTile && w.row.path == name,
      );
      expect(
        t.getCenter(tile('apple.txt')).dx,
        greaterThan(t.getCenter(tile('Beach')).dx),
      );
      await t.tapAt(t.getCenter(tile('Beach')), kind: PointerDeviceKind.mouse);
      await t.pumpAndSettle();
      expect(selected(), {'Beach'});
      await t.sendKeyEvent(_K.arrowLeft);
      await t.pumpAndSettle();
      expect(selected(), {'coast.jpg'});
      await t.sendKeyEvent(_K.arrowRight);
      await t.pumpAndSettle();
      expect(selected(), {'Beach'});
      pane.setViewMode(ViewMode.list);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    }, variant: shellPlatform);

    testWidgets('the menu key: of the selection, or of the folder', (t) async {
      final shell = await pump(t);
      await shell.press(_K.contextMenu);
      expect(find.text('Delete\u2026'), findsNothing);
      expect(find.byType(KitMenuPanel), findsOneWidget);
      await shell.press(_K.escape);
      await shell.click('dune.txt');
      await shell.press(_K.f10, shift: true);
      expect(find.text('Delete\u2026'), findsOneWidget);
    }, variant: shellPlatform);
  });

  group('delete', () {
    testWidgets('with nothing selected does nothing', (t) async {
      final shell = await pump(t);
      await shell.press(_K.delete);
      expect(find.text('Cancel'), findsNothing);
      await shell.click('apple.txt');
      await shell.clickAt(empty(t));
      // The frame alone is no selection.
      await shell.press(_K.arrowRight, ctrl: true);
      await shell.press(_K.delete);
      expect(find.text('Cancel'), findsNothing);
      expect(shell.client.writes, isEmpty);
    }, variant: shellPlatform);

    testWidgets('takes what is grey, and then the next one is', (t) async {
      final shell = await pump(t);
      await shell.click('coast.jpg');
      await shell.click('dune.txt', hold: _K.shiftLeft);
      await shell.press(_K.delete);
      // Enter is the safe answer.
      await shell.press(_K.enter);
      expect(shell.deleted, isEmpty);
      expect(shell.selected, {'coast.jpg', 'dune.txt'});
      await shell.press(_K.delete);
      shell.client.folders![''] = [
        for (final f in shell.client.folders!['']!)
          if (!const {'coast.jpg', 'dune.txt'}.contains(f['Name'])) f,
      ];
      await shell.sayYes();
      expect(shell.deleted, ['deletefile coast.jpg', 'deletefile dune.txt']);
      expect(shell.selected, {'Trip'});
      expect(shell.look('Trip').framed, isTrue);
    }, variant: shellPlatform);

    testWidgets('after the last one, the one before', (t) async {
      final shell = await pump(t);
      await shell.click('.profile');
      await shell.press(_K.delete);
      shell.client.folders!['']!.removeWhere((f) => f['Name'] == '.profile');
      await shell.sayYes();
      expect(shell.deleted, ['deletefile .profile']);
      expect(shell.selected, {'zebra.pdf'});
    }, variant: shellPlatform);

    testWidgets('a refresh keeps the selection, and drops what is gone', (
      t,
    ) async {
      final shell = await pump(t);
      await shell.click('coast.jpg');
      await shell.click('dune.txt', hold: _K.controlLeft);
      shell.client.folders!['']!.removeWhere((f) => f['Name'] == 'dune.txt');
      await shell.pane(0).refresh();
      await t.pumpAndSettle();
      // Nothing takes the place of what somebody else deleted.
      expect(shell.selected, {'coast.jpg'});
    }, variant: shellPlatform);
  });

  group('dragging', () {
    final files = PaneDragData(kDrive, '', [
      RcloneFile.fromJson(linuxEntry('dune.txt')),
    ]);
    void over(WidgetTester t, PaneDragData? files, Offset at) {
      final watch = find.byType(KitDragWatch).last;
      t.widget<KitDragWatch>(watch).onOver(files, at - t.getTopLeft(watch), at);
    }

    void letGo(WidgetTester t, PaneDragData files) => t
        .widget<NativePaneDropRegion>(
          find
              .ancestor(
                of: find.byType(KitDragWatch).last,
                matching: find.byType(NativePaneDropRegion),
              )
              .first,
        )
        .onDrop!(files);
    String? label(WidgetTester t) {
      final found = find.byType(LinuxDropLabel);
      return found.evaluate().isEmpty
          ? null
          : t.widget<LinuxDropLabel>(found).target.label;
    }

    Future<Shell> moving(WidgetTester t, {bool grid = true}) async {
      final client = linuxFiles()..features = {'Move': true};
      final shell = await pumpLinux(t, client: client);
      if (grid) await shell.grid();
      return shell;
    }

    testWidgets('onto a folder: moves within a remote, and says so', (t) async {
      final shell = await moving(t);
      over(t, files, shell.at('Trip'));
      await t.pump();
      expect(label(t), 'Move to Trip');
      expect(shell.look('Trip').dropTarget, isTrue);
      letGo(t, files);
      await t.pumpAndSettle();
      final sent = shell.client.sent('operations/movefile').single;
      expect(
        (sent['srcRemote'], sent['dstRemote']),
        ('dune.txt', 'Trip/dune.txt'),
      );
      expect(label(t), isNull);
    }, variant: shellPlatform);

    testWidgets('Ctrl and Shift change the label at once', (t) async {
      final shell = await moving(t);
      over(t, files, shell.at('Trip'));
      await t.sendKeyDownEvent(_K.controlLeft);
      await t.pump();
      expect(label(t), 'Copy to Trip');
      letGo(t, files);
      await t.sendKeyUpEvent(_K.controlLeft);
      await t.pumpAndSettle();
      expect(shell.client.sent('operations/movefile'), isEmpty);
      expect(
        shell.client.sent('operations/copyfile').single['dstRemote'],
        'Trip/dune.txt',
      );
      final other = PaneDragData(kBox, 'x', files.files);
      over(t, other, empty(t));
      await t.pump();
      expect(label(t), 'Copy to work');
      await t.sendKeyDownEvent(_K.shiftLeft);
      await t.pump();
      expect(label(t), 'Move to work');
      await t.sendKeyUpEvent(_K.shiftLeft);
      await t.pump();
      expect(label(t), 'Copy to work');
    }, variant: shellPlatform);

    testWidgets('from another place on the same disk they move, once that is '
        'known, and into the folder that was named', (t) async {
      final known = Completer<void>();
      final shell = await pumpLinux(
        t,
        client: linuxFiles(),
        open: const Remote(
          name: 'Projects',
          type: 'local',
          fs: '/p/',
          isLocal: true,
        ),
        overrides: [
          askDiskProvider.overrideWithValue((paths, {required follow}) async {
            await known.future;
            return [for (final _ in paths) const OnDisk('one')];
          }),
        ],
      );
      await shell.grid();
      final home = PaneDragData(
        const Remote(name: 'Home', type: 'local', fs: '/h/', isLocal: true),
        '',
        files.files,
      );
      over(t, home, shell.at('Trip'));
      await t.pump();
      expect(label(t), 'Copy to Trip');
      // The pointer does not move meanwhile.
      known.complete();
      await t.pump();
      await t.pump();
      expect(label(t), 'Move to Trip');
      letGo(t, home);
      await t.pumpAndSettle();
      expect(shell.client.sent('operations/copyfile'), isEmpty);
      expect(
        shell.client.sent('operations/movefile').single['dstRemote'],
        'Trip/dune.txt',
      );
    }, variant: shellPlatform);

    testWidgets('nothing happens where they are already', (t) async {
      final shell = await moving(t);
      over(t, files, shell.at('coast.jpg'));
      await t.pump();
      expect(label(t), isNull);
      letGo(t, files);
      await t.pumpAndSettle();
      expect(shell.client.writes, isEmpty);
    }, variant: shellPlatform);

    testWidgets('a folder in a folder that is open in place takes them', (
      t,
    ) async {
      final shell = await moving(t, grid: false);
      await shell.options((o) => o.copyWith(foldersOpen: true));
      await shell.pane(0).expandNode('Beach');
      await t.pumpAndSettle();
      over(t, files, shell.at('Beach/Deep'));
      await t.pump();
      expect(label(t), 'Move to Deep');
      letGo(t, files);
      await t.pumpAndSettle();
      expect(
        shell.client.sent('operations/movefile').single['dstRemote'],
        'Beach/Deep/dune.txt',
      );
    }, variant: shellPlatform);

    testWidgets('held over a folder of a remote it opens after a second, and '
        'they go there', (t) async {
      final shell = await moving(t);
      over(t, files, shell.at('Beach'));
      await t.pump(const Duration(milliseconds: 900));
      expect(shell.state(0).path, '');
      await t.pump(const Duration(milliseconds: 200));
      await t.pumpAndSettle();
      expect(shell.state(0).path, 'Beach');
      // What came under the pointer was not aimed at, however long it stays.
      over(t, files, shell.at('Beach/Deep'));
      expect(label(t), 'Move to Beach');
      letGo(t, files);
      await t.pumpAndSettle();
      expect(
        shell.client.sent('operations/movefile').single['dstRemote'],
        'Beach/dune.txt',
      );
      expect(shell.state(0).path, 'Beach');
    }, variant: shellPlatform);

    testWidgets('let go of elsewhere, the folder is as it was', (t) async {
      final shell = await moving(t);
      over(t, files, shell.at('Beach'));
      await t.pump(const Duration(milliseconds: 1100));
      await t.pumpAndSettle();
      expect(shell.state(0).path, 'Beach');
      t.widget<KitDragWatch>(find.byType(KitDragWatch).last).onLeft();
      await t.pump();
      expect(shell.state(0).path, 'Beach');
      final mouse = TestPointer(9, PointerDeviceKind.mouse);
      await t.sendEventToBinding(mouse.hover(const Offset(20, 300)));
      await t.pumpAndSettle();
      expect(shell.state(0).path, '');
      expect(shell.client.writes, isEmpty);
    }, variant: shellPlatform);

    testWidgets('a plain pointer over a folder never opens or lists it', (
      t,
    ) async {
      final shell = await moving(t);
      final before = shell.client.sent('operations/list').length;
      final mouse = TestPointer(9, PointerDeviceKind.mouse);
      await t.sendEventToBinding(mouse.hover(shell.at('Beach')));
      await t.pump(const Duration(seconds: 5));
      expect(shell.state(0).path, '');
      expect(shell.client.sent('operations/list').length, before);
    }, variant: shellPlatform);
  });

  group('a drop beside the files', () {
    setUp(() => debugDragsInApp = true);
    tearDown(() => debugDragsInApp = null);

    List<String> moved(Shell shell) => [
      for (final p in shell.client.sent('operations/movefile'))
        '${p['srcRemote']} -> ${p['dstRemote']}',
    ];
    Offset start(WidgetTester t, Shell shell) =>
        t.getTopLeft(shell.item('dune.txt').first) + const Offset(60, 12);
    Future<TestGesture> lift(WidgetTester t, Offset from) async {
      final drag = await t.startGesture(from, kind: PointerDeviceKind.mouse);
      await drag.moveTo(from + const Offset(20, 0));
      await t.pump();
      return drag;
    }

    testWidgets('up over a folder, and let go on the column titles', (t) async {
      final client = LinuxFilesClient()
        ..features = {'Move': true}
        ..folders = {
          '': [
            for (var i = 10; i < 20; i++) linuxEntry('Old $i', dir: true),
            for (var i = 10; i < 60; i++) linuxEntry('z$i.txt'),
          ],
        };
      final shell = await pumpLinux(t, client: client);
      await t.sendEventToBinding(
        PointerScrollEvent(
          position: shell.at('z11.txt'),
          scrollDelta: const Offset(0, 160),
        ),
      );
      await t.pumpAndSettle();
      final titles = t.getRect(find.byType(LinuxListHeader));
      final file = shell.at('z11.txt');
      final drag = await t.startGesture(file, kind: PointerDeviceKind.mouse);
      // So fast that the last folder is not left before the titles are there.
      for (var y = file.dy; y > titles.center.dy; y -= 6) {
        await drag.moveTo(Offset(file.dx, y));
        await t.pump(const Duration(milliseconds: 4));
      }
      await t.pump();
      expect(find.byType(LinuxDropLabel), findsNothing);
      await drag.up();
      await t.pumpAndSettle();
      expect(moved(shell), isEmpty);
    }, variant: shellPlatform);

    for (final gallery in [false, true]) {
      final where = gallery ? 'an empty gallery' : 'the column titles';
      testWidgets(
        '$where: into the open folder, not where an earlier drag was',
        (t) async {
          final client = LinuxFilesClient()
            ..features = {'Move': true}
            ..folders = {
              ...linuxFiles().folders!,
              'Empty': const [],
              'Other': [linuxEntry('Other/q.txt')],
            };
          final shell = await pumpLinux(t, client: client, dual: true);
          await shell.pane(1).open(kDrive);
          await t.pumpAndSettle();
          // One passes over Trip on the right and ends where it began.
          var drag = await lift(t, start(t, shell));
          await drag.moveTo(
            t.getTopLeft(shell.item('Trip').last) + const Offset(60, 12),
          );
          await t.pump();
          expect(find.text('Move to Trip'), findsOneWidget);
          await drag.moveTo(start(t, shell));
          await t.pump();
          await drag.up();
          await t.pumpAndSettle();
          expect(moved(shell), isEmpty);

          if (gallery) shell.pane(1).setViewMode(ViewMode.media);
          final open = gallery ? 'Empty' : 'Other';
          await shell.pane(1).navigateTo(open);
          await t.pumpAndSettle();
          drag = await lift(t, start(t, shell));
          await drag.moveTo(
            t.getCenter(
              find.byType(gallery ? LinuxFileArea : LinuxListHeader).last,
            ),
          );
          await t.pump();
          expect(find.text('Move to $open'), findsOneWidget);
          await drag.up();
          await t.pumpAndSettle();
          expect(moved(shell), ['dune.txt -> $open/dune.txt']);
        },
        variant: shellPlatform,
      );
    }
  });

  testWidgets('of files from outside, each goes where they were let go', (
    t,
  ) async {
    final client = _Uploads()..folders = linuxFiles().folders;
    final shell = await pumpLinux(t, client: client);
    final watch = find.byType(KitDragWatch).last;
    void over(Offset at) {
      t.widget<KitDragWatch>(watch).onOver(null, at - t.getTopLeft(watch), at);
    }

    Future<void> Function(DroppedBytes) sink() => t
        .widget<NativePaneDropRegion>(
          find
              .ancestor(of: watch, matching: find.byType(NativePaneDropRegion))
              .first,
        )
        .onOsFileData!;
    DroppedBytes file(String name) =>
        DroppedBytes(name: name, bytes: const Stream.empty());

    over(shell.at('Trip'));
    await t.pump();
    expect(find.text('Copy to Trip'), findsOneWidget);
    // One after the other, by the callback of the moment they were let go.
    final trip = sink();
    t.widget<KitDragWatch>(watch).onLeft();
    unawaited(trip(file('one.bin')).then((_) => trip(file('two.bin'))));
    await t.pump();
    await t.pump();
    expect(client.put, ['work:Trip/one.bin']);
    // More are let go on another folder, which is left meanwhile.
    over(shell.at('Beach'));
    await t.pump();
    final beach = sink();
    t.widget<KitDragWatch>(watch).onLeft();
    await shell.pane(0).open(kBox);
    await t.pump(const Duration(seconds: 1));
    unawaited(beach(file('three.bin')));
    await t.pump();
    // The view goes away too.
    shell.pane(0).goHome();
    await t.pump(const Duration(seconds: 1));
    client.first.complete();
    await t.pumpAndSettle();
    expect(client.put, [
      'work:Trip/one.bin',
      'work:Beach/three.bin',
      'work:Trip/two.bin',
    ]);
  }, variant: shellPlatform);

  testWidgets('paste goes to the open folder, not to the open one in place, '
      'and says so', (t) async {
    final shell = await pump(t, grid: false);
    await shell.options((o) => o.copyWith(foldersOpen: true));
    await shell.pane(0).navigateTo('Beach');
    await shell.pane(0).expandNode('Beach/Deep');
    await t.pumpAndSettle();
    await shell.click('Beach/Deep/shell.txt');
    await shell.press(_K.keyC, ctrl: true);
    await shell.press(_K.keyV, ctrl: true);
    expect(
      shell.client.sent('operations/copyfile').single['dstRemote'],
      'Beach/shell.txt',
    );
    expect(find.text('Put into "Beach", the open folder.'), findsOneWidget);
    expect(shell.state(0).viewMode, ViewMode.tree);
  }, variant: shellPlatform);

  testWidgets('in a split, a key acts on the side that was clicked', (t) async {
    final shell = await pumpLinux(
      t,
      client: linuxFiles(),
      dual: true,
      size: const Size(1500, 800),
    );
    expect(find.byType(LinuxFileArea), findsNWidgets(2));
    final right = find.descendant(
      of: find.byType(LinuxFileArea).last,
      matching: find.text('dune.txt'),
    );
    await shell.clickAt(t.getCenter(right));
    expect(shell.state(1).selected, {'dune.txt'});
    expect(shell.state(0).selected, isEmpty);
    await shell.press(_K.delete);
    await shell.sayYes();
    final gone = shell.client.sent('operations/deletefile').single;
    expect((gone['fs'], gone['remote']), ('box:', 'dune.txt'));
  }, variant: shellPlatform);
}

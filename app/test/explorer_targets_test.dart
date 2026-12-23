/// Review: attempts to prove faults in Windows Style that lose files, or put
/// them where the screen did not say. A failing test is a proven fault; those
/// named "control" have to pass.
library;

import 'dart:async';

import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/clipboard_controller.dart';
import 'package:airclone/src/state/explorer_view.dart';
import 'package:airclone/src/state/pane_search.dart';
import 'package:airclone/src/state/window_tabs.dart';
import 'package:airclone/src/ui/explorer/explorer_file_area.dart';
import 'package:airclone/src/ui/explorer/explorer_file_area_details.dart';
import 'package:airclone/src/ui/explorer/explorer_file_area_drag.dart';
import 'package:airclone/src/ui/explorer/explorer_file_area_tile.dart';
import 'package:airclone/src/ui/explorer/explorer_nav_pane.dart';
import 'package:airclone/src/ui/explorer/explorer_nav_pane_row.dart';
import 'package:airclone/src/ui/explorer/explorer_tabs.dart';
import 'package:airclone/src/ui/layout_kit/drag.dart';
import 'package:airclone/src/ui/layout_kit/place_drop.dart';
import 'package:airclone/src/ui/native_drag.dart';
import 'package:airclone/src/ui/touch.dart';
import 'package:airclone_rc/airclone_rc.dart' show ObjectUploader;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/explorer_files.dart';
import 'support/mac_files.dart' show FilesClient, file;
import 'support/shell_harness.dart';

typedef _K = LogicalKeyboardKey;

/// Takes bytes, as the engine of the Web UI does.
class _Uploads extends FilesClient implements ObjectUploader {
  final put = <String>[];

  @override
  Future<void> putObject(
    String fs,
    String remote,
    Stream<List<int>> bytes, {
    int? length,
  }) async => put.add('$fs$remote');
}

DroppedBytes _bytes(String name) =>
    DroppedBytes(name: name, size: 0, bytes: const Stream.empty());

void main() {
  void check(String name, Future<void> Function(WidgetTester t) body) =>
      testWidgets(name, (t) async {
        await body(t);
        await t.pump(const Duration(seconds: 10));
        await t.pumpAndSettle();
      }, variant: shellPlatform);

  List<String> sent(Shell shell) => [
    for (final (m, p) in shell.client.calls)
      if (m == 'operations/movefile' || m == 'operations/copyfile')
        '${m.split('/').last} ${p['srcFs']}${p['srcRemote']} -> '
            '${p['dstFs']}${p['dstRemote']}',
  ];

  Finder inArea(Type what, [int pane = 0]) => find.descendant(
    of: find.byWidgetPredicate((w) => w is ExplorerFileArea && w.pane == pane),
    matching: find.byType(what),
  );

  group('1. let go on the column titles', () {
    setUp(() => debugDragsInApp = true);
    tearDown(() => debugDragsInApp = null);

    /// Drags beta.txt up, [step] px at a time, to the titles.
    Future<Shell> up(WidgetTester t, ExplorerView view, double step) async {
      final client = FilesClient()..features = {'Move': true};
      final shell = await pumpExplorerFiles(t, client: client);
      await shell.show(view);
      final titles = t.getRect(find.byType(ExplorerDetailsHeader));
      final from = shell.on('beta.txt');
      final drag = await t.startGesture(from, kind: PointerDeviceKind.mouse);
      var named = false;
      for (var y = from.dy; y > titles.center.dy; y -= step) {
        await drag.moveTo(Offset(from.dx, y));
        await t.pump(const Duration(milliseconds: 4));
        named |= find.byType(ExplorerDropLabel).evaluate().isNotEmpty;
      }
      expect(named, isTrue, reason: 'it did pass over a folder');
      await drag.moveTo(Offset(from.dx, titles.center.dy));
      await t.pump();
      expect(find.byType(ExplorerDropLabel), findsNothing);
      await drag.up();
      await t.pumpAndSettle();
      return shell;
    }

    for (final view in [ExplorerView.details, ExplorerView.tree]) {
      for (final step in [2.0, 6.0, 12.0]) {
        check('${view.name}, $step px at a time', (t) async {
          expect(sent(await up(t, view, step)), isEmpty);
        });
      }
    }

    check('details, scrolled down, 2 px at a time', (t) async {
      final client = FilesClient()..features = {'Move': true};
      client.folders![''] = [
        for (var i = 10; i < 20; i++) file('Old $i', dir: true),
        for (var i = 10; i < 60; i++) file('z$i.txt'),
      ];
      final shell = await pumpExplorerFiles(t, client: client);
      await shell.show(ExplorerView.details);
      await t.sendEventToBinding(
        PointerScrollEvent(
          position: shell.on('z11.txt'),
          scrollDelta: const Offset(0, 170),
        ),
      );
      await t.pumpAndSettle();
      final titles = t.getRect(find.byType(ExplorerDetailsHeader));
      final from = shell.on('z11.txt');
      final drag = await t.startGesture(from, kind: PointerDeviceKind.mouse);
      for (var y = from.dy; y > titles.center.dy; y -= 2) {
        await drag.moveTo(Offset(from.dx, y));
        await t.pump(const Duration(milliseconds: 1));
      }
      await t.pump();
      expect(find.byType(ExplorerDropLabel), findsNothing);
      await drag.up();
      await t.pumpAndSettle();
      expect(sent(shell), isEmpty);
    });

    check('control: let go on the folder, it goes there', (t) async {
      final client = FilesClient()..features = {'Move': true};
      final shell = await pumpExplorerFiles(t, client: client);
      await shell.show(ExplorerView.details);
      final from = shell.on('beta.txt');
      final drag = await t.startGesture(from, kind: PointerDeviceKind.mouse);
      await drag.moveTo(from - const Offset(0, 20));
      await t.pump();
      await drag.moveTo(shell.on('Archive'));
      await t.pump();
      expect(find.text('Move to Archive'), findsOneWidget);
      await drag.up();
      await t.pumpAndSettle();
      expect(sent(shell), ['movefile work:beta.txt -> work:Archive/beta.txt']);
    });
  });

  group('2. the target of an earlier drag', () {
    check('files from another app, with another remote open', (t) async {
      final client = _Uploads();
      final shell = await pumpExplorerFiles(t, client: client);
      await shell.show(ExplorerView.details);
      final monitor = inArea(KitDropMonitor);
      // Something is dragged over Photos and away again.
      t
          .state<KitDropMonitorState>(monitor)
          .over(null, shell.on('Photos') - t.getTopLeft(monitor));
      await t.pump();
      expect(find.text('Copy to Photos'), findsOneWidget);
      t.widget<KitDropMonitor>(monitor).onOver(null, null);
      await t.pumpAndSettle();
      expect(find.byType(ExplorerDropLabel), findsNothing);

      await shell.pane(0).open(kBox);
      await shell.pane(0).navigateTo('Archive');
      await t.pumpAndSettle();
      expect((shell.state(0).remote, shell.state(0).path), (kBox, 'Archive'));
      // All that takes a drop is watched.
      expect(
        find.descendant(
          of: inArea(NativePaneDropRegion),
          matching: find.byType(ExplorerDetailsHeader),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: inArea(KitDropMonitor),
          matching: find.byType(ExplorerDetailsHeader),
        ),
        findsOneWidget,
      );
      final drop = t
          .widget<NativePaneDropRegion>(inArea(NativePaneDropRegion).first)
          .onOsFileData!;
      final done = drop(_bytes('tax.pdf'));
      await t.pumpAndSettle();
      await done;
      expect(client.put.where((p) => p.startsWith('work:')), isEmpty);
    });

    check('from the other side, with another folder open', (t) async {
      debugDragsInApp = true;
      addTearDown(() => debugDragsInApp = null);
      final client = FilesClient()..features = {'Move': true};
      final shell = await pumpExplorerFiles(
        t,
        client: client,
        dual: true,
        size: const Size(1600, 800),
      );
      await shell.pane(1).open(kDrive);
      await t.pumpAndSettle();
      await shell.show(ExplorerView.details);
      await shell.show(ExplorerView.details, pane: 1);
      // Over Archive on the right, and back to where it began.
      final from = shell.on('beta.txt');
      var drag = await t.startGesture(from, kind: PointerDeviceKind.mouse);
      await drag.moveTo(from + const Offset(20, 0));
      await t.pump();
      await drag.moveTo(shell.on('Archive', pane: 1));
      await t.pump();
      expect(find.text('Move to Archive'), findsOneWidget);
      await drag.moveTo(from);
      await t.pump();
      await drag.up();
      await t.pumpAndSettle();
      expect(sent(shell), isEmpty);

      await shell.pane(1).navigateTo('Photos');
      await t.pumpAndSettle();
      drag = await t.startGesture(from, kind: PointerDeviceKind.mouse);
      await drag.moveTo(from + const Offset(20, 0));
      await t.pump();
      await drag.moveTo(t.getCenter(inArea(ExplorerDetailsHeader, 1)));
      await t.pump();
      // The titles are about the open folder, and say so.
      expect(
        find.descendant(
          of: find.byType(ExplorerDropLabel),
          matching: find.text('Move to Photos'),
        ),
        findsOneWidget,
      );
      await drag.up();
      await t.pumpAndSettle();
      expect(sent(shell), ['movefile work:beta.txt -> work:Photos/beta.txt']);
      debugDragsInApp = null;
    });
  });

  group('3. a file and a folder of one name in search results', () {
    Future<Shell> found(WidgetTester t) async {
      final client = FilesClient();
      client.folders = {
        '': [file('Sub', dir: true)],
        'Sub': [
          file('Sub/photos', dir: true),
          file('Sub/photos'),
          file('Sub/other.txt'),
        ],
        'Sub/photos': [file('Sub/photos/one.jpg')],
      };
      final shell = await pumpExplorerFiles(t, client: client);
      shell.pane(0).setSearchScope(SearchScope.subfolders);
      shell.pane(0).setFilter('photos');
      await t.pumpAndSettle();
      return shell;
    }

    Finder row({required bool dir}) => find.byWidgetPredicate(
      (w) =>
          w is ExplorerFileItem &&
          w.file.name == 'photos' &&
          w.file.isDir == dir,
    );

    check('a click on the file, then Delete', (t) async {
      final shell = await found(t);
      expect(row(dir: true), findsOneWidget);
      expect(row(dir: false), findsOneWidget);
      await t.tapAt(
        ExplorerFilesRig.onItem(t.getRect(row(dir: false))),
        kind: PointerDeviceKind.mouse,
      );
      await t.pumpAndSettle();
      final marked = [
        for (final d in [true, false])
          if (t.widget<ExplorerFileItem>(row(dir: d)).selected)
            d ? 'folder' : 'file',
      ];
      final meant = [for (final f in shell.scope.files) f.isDir];
      await shell.press(_K.delete);
      await t.tap(find.widgetWithText(FilledButton, 'Delete'));
      await t.pumpAndSettle();
      final asked = [
        for (final (m, p) in shell.client.calls)
          if (m == 'operations/deletefile' || m == 'operations/purge')
            '$m ${p['remote']}',
      ];
      expect(
        (marked.toString(), meant.toString(), asked.toString()),
        ('[file]', '[false]', '[operations/deletefile Sub/photos]'),
      );
    });
  });

  group('keys with the keyboard in the navigation pane', () {
    /// The row with the ring.
    String? ring(WidgetTester t) => [
      for (final e in find.byType(ExplorerNavPaneRow).evaluate())
        if (e.widget case ExplorerNavPaneRow(ring: true, :final item))
          item.label,
    ].firstOrNull;

    Future<void> toNav(WidgetTester t, Shell shell) async {
      bool there() =>
          FocusManager.instance.primaryFocus?.context
              ?.findAncestorWidgetOfExactType<ExplorerNavPane>() !=
          null;
      for (var i = 0; i < 8 && !there(); i++) {
        await shell.press(_K.f6);
      }
      expect(there(), isTrue);
    }

    for (final shift in [false, true]) {
      final what = shift ? '4. Shift+Delete' : '4. control: Delete';
      check('$what asks nothing', (t) async {
        final shell = await pumpExplorerFiles(t);
        await t.tapAt(shell.on('beta.txt'), kind: PointerDeviceKind.mouse);
        await t.pumpAndSettle();
        await toNav(t, shell);
        await shell.press(_K.arrowUp);
        expect(ring(t), isNotNull);
        expect(shell.picked(), {'beta.txt'});
        await shell.press(_K.delete, shift: shift);
        expect(find.byType(AlertDialog), findsNothing);
      });
    }

    for (final moved in [false, true]) {
      final what = moved
          ? '5. Ctrl+V goes where the ring is, or nowhere'
          : '5. control: Ctrl+V after a click goes into the open folder';
      check(what, (t) async {
        final shell = await pumpExplorerFiles(t);
        await shell.pane(0).navigateTo('Photos');
        await t.pumpAndSettle();
        await t.tapAt(shell.on('one.jpg'), kind: PointerDeviceKind.mouse);
        await t.pumpAndSettle();
        await shell.press(_K.keyX, ctrl: true);
        expect(shell.container.read(clipboardControllerProvider).isCut, isTrue);
        await t.tap(
          find.descendant(
            of: find.byType(ExplorerNavPane),
            matching: find.text('box'),
          ),
          kind: PointerDeviceKind.mouse,
        );
        await t.pumpAndSettle();
        await t.pump(const Duration(seconds: 1));
        expect((shell.state(0).remote, shell.state(0).path), (kBox, ''));
        if (moved) {
          await shell.press(_K.arrowDown);
          expect(ring(t), 'work');
        }
        await shell.press(_K.keyV, ctrl: true);
        final toBox = sent(shell).where((s) => s.contains('-> box:'));
        expect(toBox, moved ? isEmpty : hasLength(1));
      });
    }
  });

  group('6. several files dropped on a tab of the Web UI', () {
    Finder tab(int i) => find
        .descendant(
          of: find.byType(ExplorerTabStrip),
          matching: find.byWidgetPredicate((w) => w is KitPlaceDropArea),
        )
        .at(i);

    /// Drops 1.txt and 2.txt on the tab in front, which shows Photos, and does
    /// [between] while the first is on its way.
    Future<List<String>> drop(
      WidgetTester t,
      Future<void> Function(Shell shell, KitPlaceDropAreaState area) between,
    ) async {
      final client = _Uploads();
      final shell = await pumpExplorerFiles(t, client: client);
      await shell.pane(0).navigateTo('Photos');
      await t.pumpAndSettle();
      final at = tab(0);
      final area = t.state<KitPlaceDropAreaState>(at)
        ..over(null, t.getCenter(at));
      await t.pump();
      expect(find.text('Copy to Photos'), findsOneWidget);
      // Read once for the whole drop, as the region does.
      final sink = t
          .widget<NativePaneDropRegion>(
            find.descendant(
              of: at,
              matching: find.byType(NativePaneDropRegion),
            ),
          )
          .onOsFileData!;
      t
          .widget<KitDragWatch>(
            find.descendant(of: at, matching: find.byType(KitDragWatch)),
          )
          .onLeft();
      await t.pump();
      final first = sink(_bytes('1.txt'));
      await t.pumpAndSettle();
      await first;
      await between(shell, area);
      final second = sink(_bytes('2.txt'));
      await t.pumpAndSettle();
      await second;
      return client.put;
    }

    const both = ['work:Photos/1.txt', 'work:Photos/2.txt'];

    check('control: another folder is opened meanwhile', (t) async {
      final put = await drop(t, (shell, _) async {
        await shell.pane(0).navigateTo('Archive');
        await t.pumpAndSettle();
      });
      expect(put, both);
    });

    check('and something is dragged over the tab again', (t) async {
      final put = await drop(t, (shell, area) async {
        await shell.pane(0).navigateTo('Archive');
        await t.pumpAndSettle();
        area.over(null, t.getCenter(tab(0)));
        await t.pump();
      });
      expect(put, both);
    });

    check('or over it while another tab is in front', (t) async {
      final put = await drop(t, (shell, area) async {
        shell.container.read(windowTabsProvider.notifier).openNew(remote: kBox);
        await t.pumpAndSettle();
        area.over(null, Offset.zero);
        await t.pump();
        t
            .widget<KitDragWatch>(
              find.descendant(
                of: find.byWidget(area.widget),
                matching: find.byType(KitDragWatch),
              ),
            )
            .onLeft();
        await t.pump();
      });
      expect(put, both);
    });
  });
}

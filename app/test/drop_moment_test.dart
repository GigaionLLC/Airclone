/// A folder stands still under a drag, and files from another app go where this
/// drag was, not the one before.
library;

import 'package:airclone_rc/airclone_rc.dart' show RcloneFile;
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/explorer_view.dart';
import 'package:airclone/src/ui/explorer/explorer_file_area.dart';
import 'package:airclone/src/ui/explorer/explorer_file_area_drag.dart';
import 'package:airclone/src/ui/explorer/explorer_file_area_tree.dart';
import 'package:airclone/src/ui/explorer/explorer_tabs.dart';
import 'package:airclone/src/ui/layout_kit/drag.dart';
import 'package:airclone/src/ui/explorer/explorer_place_drop.dart';
import 'package:airclone/src/ui/mac/mac_file_area.dart';
import 'package:airclone/src/ui/mac/mac_columns.dart';
import 'package:airclone/src/ui/native_drag.dart';
import 'package:airclone/src/ui/pane_drag.dart';
import 'package:airclone/src/ui/touch.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:super_clipboard/super_clipboard.dart';
import 'package:super_drag_and_drop/super_drag_and_drop.dart';

import 'support/explorer_files.dart';
import 'support/mac_files.dart';
import 'support/mac_rig.dart';
import 'support/shell_harness.dart';

// ---- A drag from another app, as super_drag_and_drop tells of it ----

class _Reader implements DataReader {
  _Reader(this.uri);
  final Uri uri;

  @override
  bool canProvide(DataFormat format) => format == Formats.fileUri;

  @override
  ReadProgress? getValue<T extends Object>(
    ValueFormat<T> format,
    AsyncValueChanged<T?> onValue, {
    ValueChanged<Object>? onError,
  }) {
    onValue(uri as T);
    return null;
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
  @override
  String toString({DiagnosticLevel minLevel = DiagnosticLevel.info}) => 'r';
}

class _Item implements DropItem {
  _Item(this.dataReader);
  @override
  final DataReader dataReader;
  @override
  Object? get localData => null;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
  @override
  String toString({DiagnosticLevel minLevel = DiagnosticLevel.info}) => 'i';
}

class _Session implements DropSession {
  _Session(String path) : items = [_Item(_Reader(Uri.file(path)))];
  @override
  final List<DropItem> items;
  @override
  Set<DropOperation> get allowedOperations => {DropOperation.copy};
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
  @override
  String toString({DiagnosticLevel minLevel = DiagnosticLevel.info}) => 's';
}

/// One drag of a file from another app over what is in [scope]. It calls the
/// widgets in the order that `_DropSession` of the plugin does.
class _OsDrag {
  _OsDrag(this.t, this.scope);
  final WidgetTester t;
  final Finder scope;
  final session = _Session('C:/nowhere/tax.pdf');

  DropRegion get _region => t.widget<DropRegion>(
    find.descendant(of: scope, matching: find.byType(DropRegion)).first,
  );
  Finder get _watch =>
      find.descendant(of: scope, matching: find.byType(DropMonitor)).first;

  DropPosition _at(Offset global) =>
      DropPosition(local: global - t.getTopLeft(_watch), global: global);

  Future<void> over(Offset global) async {
    expect(
      await _region.onDropOver(
        DropOverEvent(session: session, position: _at(global)),
      ),
      DropOperation.copy,
    );
    _region.onDropEnter?.call(DropEvent(session: session));
    t.widget<DropMonitor>(_watch).onDropOver!(
      MonitorDropOverEvent(
        session: session,
        position: _at(global),
        isInside: true,
      ),
    );
  }

  Future<void> drop(Offset global) => _region.onPerformDrop(
    PerformDropEvent(
      session: session,
      position: _at(global),
      acceptedOperation: DropOperation.copy,
    ),
  );

  void end() {
    _region.onDropLeave?.call(DropEvent(session: session));
    t.widget<DropMonitor>(_watch).onDropLeave!(DropEvent(session: session));
    t.widget<DropMonitor>(_watch).onDropEnded!(DropEvent(session: session));
  }
}

FilesClient _long() {
  final client = FilesClient()..features = {'Move': true};
  client.folders![''] = [
    for (var i = 10; i < 70; i++) file('Old $i', dir: true),
    for (var i = 10; i < 70; i++) file('z$i.txt'),
  ];
  for (var i = 10; i < 70; i++) {
    client.folders!['Old $i'] = [];
  }
  return client;
}

void main() {
  void check(String name, Future<void> Function(WidgetTester t) body) =>
      testWidgets(name, (t) async {
        await body(t);
        await t.pump(const Duration(seconds: 10));
        await t.pumpAndSettle();
      }, variant: shellPlatform);

  List<String> copied(Shell shell) => [
    for (final p in shell.client.sent('operations/copyfile'))
      '${p['dstFs']}${p['dstRemote']}',
  ];

  group('a drag held still in the middle of the files', () {
    setUp(() => debugDragsInApp = true);
    tearDown(() => debugDragsInApp = null);

    for (final view in [ExplorerView.details, ExplorerView.tree]) {
      final name = view == ExplorerView.tree ? 'tree' : 'control: details';
      check('$name, does not scroll', (t) async {
        final shell = await pumpExplorerFiles(t, client: _long());
        await shell.show(view);
        final before = shell.on('Old 20');
        final area = t.getRect(find.byType(ExplorerFileArea));
        expect(before.dy, greaterThan(area.top + 100));
        expect(before.dy, lessThan(area.bottom - 100));
        final drag = await t.startGesture(
          shell.on('Old 12'),
          kind: PointerDeviceKind.mouse,
        );
        await drag.moveTo(shell.on('Old 14'));
        await t.pump();
        await drag.moveTo(before);
        await t.pump();
        expect(find.text('Move to Old 20'), findsOneWidget);
        // Held for a third of a second, and moved by one pixel.
        for (var i = 0; i < 10; i++) {
          await t.pump(const Duration(milliseconds: 33));
        }
        await drag.moveTo(before + const Offset(1, 0));
        await t.pump();
        final says = t
            .widget<ExplorerDropLabel>(find.byType(ExplorerDropLabel))
            .target
            .path;
        await drag.up();
        await t.pumpAndSettle();
        expect(says, 'Old 20');
      });
    }

    check('tree: the rows stay under a pointer that rests', (t) async {
      final shell = await pumpExplorerFiles(t, client: _long());
      await shell.show(ExplorerView.tree);
      final scroll = t
          .widget<ExplorerTreeView>(find.byType(ExplorerTreeView))
          .scroll;
      final monitor = find.byType(KitDropMonitor);
      t
          .state<KitDropMonitorState>(monitor)
          .over(null, shell.on('Old 20') - t.getTopLeft(monitor));
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      final to = scroll.offset;
      t.widget<KitDropMonitor>(monitor).onOver(null, null);
      await t.pumpAndSettle();
      expect(to, 0);
    });
  });

  group('Ctrl let go of together with the button', () {
    FilesClient moving() => FilesClient()..features = {'Move': true};
    for (final (name, pump, view) in [
      (
        'Windows Style',
        (WidgetTester t) => pumpExplorerFiles(t, client: moving()),
        find.byType(ExplorerFileArea),
      ),
      (
        'macOS Style',
        (WidgetTester t) => pumpMac(t, client: moving()),
        find.byType(MacFileArea),
      ),
      (
        'the columns of macOS Style',
        (WidgetTester t) async {
          final shell = await pumpMac(t, client: moving());
          shell.pane(0).setViewMode(ViewMode.columns);
          await t.pumpAndSettle();
          return shell;
        },
        find.byType(MacColumns),
      ),
    ]) {
      check('$name: still copies, for a moment', (t) async {
        for (final (wait, elsewhere, copies) in const [
          (0, false, true),
          (300, false, false),
          (0, true, false),
        ]) {
          final shell = await pump(t);
          final files = PaneDragData(kDrive, 'Photos', [
            RcloneFile.fromJson(file('Photos/one.jpg')),
          ]);
          final monitor = find.descendant(
            of: view,
            matching: find.byType(KitDropMonitor),
          );
          final at = t.getTopLeft(monitor);
          final state = t.state<KitDropMonitorState>(monitor);
          final empty = t.getBottomLeft(monitor) + const Offset(150, -40);
          final folder = t.getCenter(
            find.descendant(of: view, matching: find.text('Archive')).first,
          );
          await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
          state.over(files, (elsewhere ? empty : folder) - at);
          await t.pump();
          expect(find.textContaining('Copy to'), findsOneWidget);
          await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
          state.over(files, folder - at);
          await t.pump(Duration(milliseconds: wait));
          // The pointer leaves before a drop is told.
          t.widget<KitDropMonitor>(monitor).onOver(null, null);
          t
              .widget<NativePaneDropRegion>(
                find
                    .ancestor(
                      of: monitor,
                      matching: find.byType(NativePaneDropRegion),
                    )
                    .first,
              )
              .onDrop!(files);
          await t.pumpAndSettle();
          final reason = 'after $wait ms, elsewhere: $elsewhere';
          Iterable<Object?> to(String method) => [
            for (final p in shell.client.sent('operations/$method'))
              p['dstRemote'],
          ];
          expect(to(copies ? 'copyfile' : 'movefile'), [
            'Archive/one.jpg',
          ], reason: reason);
          expect(to(copies ? 'movefile' : 'copyfile'), isEmpty, reason: reason);
          await t.pumpWidget(const SizedBox());
        }
      });
    }
  });

  group('files from another app, after an earlier drag', () {
    for (final frame in [true, false]) {
      final name = frame ? 'control: with a frame' : 'no frame';
      check('$name before the drop, macOS Style', (t) async {
        final shell = await pumpMac(t, client: FilesClient());
        shell.pane(0).setViewMode(ViewMode.grid);
        await t.pumpAndSettle();
        final area = find.byType(MacFileArea);
        final first = _OsDrag(t, area);
        await first.over(t.getCenter(rowOf('Photos')));
        await t.pump();
        expect(find.text('Copy to Photos'), findsOneWidget);
        first.end();
        await t.pumpAndSettle();

        await shell.pane(0).open(kBox);
        await shell.pane(0).navigateTo('Archive');
        await t.pumpAndSettle();
        expect((shell.state(0).remote, shell.state(0).path), (kBox, 'Archive'));
        shell.client.calls.clear();
        final second = _OsDrag(t, area);
        final at = t.getCenter(area);
        await second.over(at);
        if (frame) await t.pump();
        await second.drop(at);
        second.end();
        await t.pumpAndSettle();
        expect(copied(shell), ['box:Archive/tax.pdf']);
      });

      check('$name before the drop, a tab of Windows Style', (t) async {
        final shell = await pumpExplorerFiles(t, client: FilesClient());
        await shell.pane(0).navigateTo('Photos');
        await t.pumpAndSettle();
        final tab = find
            .descendant(
              of: find.byType(ExplorerTabStrip),
              matching: find.byType(ExplorerPlaceDropArea),
            )
            .first;
        final first = _OsDrag(t, tab);
        await first.over(t.getCenter(tab));
        await t.pump();
        first.end();
        await t.pumpAndSettle();

        await shell.pane(0).open(kBox);
        await shell.pane(0).navigateTo('Archive');
        await t.pumpAndSettle();
        shell.client.calls.clear();
        final second = _OsDrag(t, tab);
        await second.over(t.getCenter(tab));
        if (frame) await t.pump();
        await second.drop(t.getCenter(tab));
        second.end();
        await t.pumpAndSettle();
        expect(copied(shell), ['box:Archive/tax.pdf']);
      });
    }
  });
}

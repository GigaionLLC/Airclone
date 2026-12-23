/// The column view on a remote that can be slow, fail and be asked what it was
/// asked.
library;

import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/ui/layout_kit/drag.dart';
import 'package:airclone/src/ui/mac/mac_column.dart';
import 'package:airclone/src/ui/mac/mac_column_strip.dart';
import 'package:airclone/src/ui/mac/mac_columns.dart';
import 'package:airclone/src/ui/native_drag.dart';
import 'package:airclone/src/ui/pane_drag.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'column_engine.dart';
import 'mac_rig.dart';
import 'shell_harness.dart';

/// Listings come from [engine], everything else is answered at once.
class ColumnClient extends ShellClient {
  final engine = ColumnEngine();

  /// Changes the remote as [method] would.
  void Function(String method)? onWrite;

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    if (method.startsWith('sync/') ||
        method != 'operations/list' && method.startsWith('operations/')) {
      onWrite?.call(method);
    }
    if (method != 'operations/list' && !method.startsWith('job/')) {
      return super.rpc(method, params);
    }
    if (method.startsWith('job/') && !engine.hasJob(params?['jobid'])) {
      return super.rpc(method, params);
    }
    calls.add((method, params ?? const {}));
    if (method == 'operations/list') {
      final folder = params!['remote'] as String;
      final inside = '${params['fs']}'.split(':').last;
      if (inside.isNotEmpty) {
        // Asks whether that folder is there.
        if (engine.folders.containsKey(inside)) return const {'list': []};
        throw RcloneException('operations/list', 'directory not found');
      }
      if (engine.takes(folder) == Duration.zero) {
        return engine.answerNow(folder);
      }
    }
    return engine.rpc(method, params);
  }
}

Duration _clock = Duration.zero;

extension ColumnRig on Shell {
  ColumnEngine get engine => (client as ColumnClient).engine;

  Finder column(String name, {int pane = 0}) => find.descendant(
    of: find.byWidgetPredicate((w) => w is MacColumns && w.pane == pane),
    matching: find.byWidgetPredicate((w) => w is MacColumn && w.name == name),
  );

  Finder row(String name, {String? of}) => find.descendant(
    of: of == null ? find.byType(MacColumns) : column(of),
    matching: find.byWidgetPredicate(
      (w) => w is MacColumnRow && w.file.name == name,
    ),
  );

  /// On the name of a row, with a mouse.
  Offset nameOf(String name, {String? of}) =>
      tester.getTopLeft(row(name, of: of)) + const Offset(50, 11);

  Future<void> click(
    String name, {
    String? of,
    int buttons = kPrimaryButton,
  }) async {
    await clickAt(nameOf(name, of: of), buttons: buttons);
  }

  Future<void> clickAt(Offset at, {int buttons = kPrimaryButton}) async {
    final mouse = await tester.createGesture(
      kind: PointerDeviceKind.mouse,
      buttons: buttons,
    );
    // Events of a test have no time of their own.
    await mouse.down(at, timeStamp: _clock += const Duration(seconds: 2));
    await mouse.up();
    await tester.pumpAndSettle();
    // The next one is no double click.
    await tester.pump(const Duration(seconds: 1));
  }

  /// Beside the rows of a column, near its foot.
  Offset emptyOf(String column) =>
      tester.getBottomLeft(this.column(column)) + const Offset(60, -20);

  ScrollPosition get strip => stripOf(0);

  ScrollPosition stripOf(int pane) => tester
      .widget<SingleChildScrollView>(
        find
            .descendant(
              of: find.descendant(
                of: find.byWidgetPredicate(
                  (w) => w is MacColumns && w.pane == pane,
                ),
                matching: find.byType(MacColumnStrip),
              ),
              matching: find.byType(SingleChildScrollView),
            )
            .first,
      )
      .controller!
      .position;

  List<String> get columns => state(0).columnPaths;
  Set<String> get picked => state(0).tree.selected;
}

/// Three levels with the same names, so that a wrong path would still exist.
const kSameNames = {
  '': ['Photos/', '2026/', 'a.txt'],
  'Photos': ['2025/', '2026/', 'a.txt'],
  'Photos/2025': ['a.txt'],
  'Photos/2026': ['2026/', 'a.txt', 'b.txt'],
  'Photos/2026/2026': ['a.txt'],
  '2026': ['a.txt'],
};

Future<Shell> pumpColumns(
  WidgetTester t, {
  Map<String, List<String>> folders = kSameNames,
  Size size = const Size(1280, 800),
  Brightness brightness = Brightness.light,
  double textScale = 0.5,
  bool dual = false,
  Map<String, Object> prefs = const {},
  List<Override> overrides = const [],
}) async {
  final client = ColumnClient();
  client.engine.folders.addAll({
    for (final MapEntry(:key, :value) in folders.entries) key: [...value],
  });
  final shell = await pumpMac(
    t,
    client: client,
    size: size,
    brightness: brightness,
    textScale: textScale,
    dual: dual,
    prefs: prefs,
    overrides: overrides,
  );
  shell.pane(0).setViewMode(ViewMode.columns);
  await t.pumpAndSettle();
  client.engine.reset();
  return shell;
}

extension ColumnDrops on Shell {
  KitDropMonitorState get dropArea => tester.state(
    find.descendant(
      of: find.byType(MacColumns),
      matching: find.byType(KitDropMonitor),
    ),
  );

  Offset inDropArea(Offset global) =>
      (dropArea.context.findRenderObject()! as RenderBox).globalToLocal(global);

  /// What dragging the selection would carry.
  PaneDragData get dragOfSelection {
    final rows = state(0).selectedTreeRows;
    return PaneDragData(state(0).remote!, rows.first.parentPath, [
      for (final r in rows) r.file,
    ]);
  }

  void dropNow(PaneDragData files) => tester
      .widget<NativePaneDropRegion>(
        find.descendant(
          of: find.byType(MacColumns),
          matching: find.byType(NativePaneDropRegion),
        ),
      )
      .onDrop!(files);
}

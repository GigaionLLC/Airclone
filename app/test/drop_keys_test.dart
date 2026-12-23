/// Keys changed right before files are let go of. The drag is told to the widgets
/// in the order of `_DropSession` of super_drag_and_drop: over (region, then
/// watch) for every movement and every key, then the drop with no leave before it,
/// then leave and end. A plain drop copies here: from one remote to another.
library;

import 'package:airclone_rc/airclone_rc.dart' show RcloneFile;
import 'package:airclone/src/ui/explorer/explorer_file_area.dart';
import 'package:airclone/src/ui/linux/linux_file_area.dart';
import 'package:airclone/src/ui/mac/mac_file_area.dart';
import 'package:airclone/src/ui/pane_drag.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:super_clipboard/super_clipboard.dart';
import 'package:super_drag_and_drop/super_drag_and_drop.dart';

import 'support/explorer_files.dart';
import 'support/linux_rig.dart' show pumpLinux;
import 'support/mac_files.dart';
import 'support/mac_rig.dart';
import 'support/shell_harness.dart';

class _Item implements DropItem {
  _Item(this.localData);
  @override
  final Object? localData;
  @override
  DataReader? get dataReader => null;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
  @override
  String toString({DiagnosticLevel minLevel = DiagnosticLevel.info}) => 'i';
}

class _Session implements DropSession {
  _Session(PaneDragData files) : items = [_Item(files.toJson())];
  @override
  final List<DropItem> items;
  @override
  Set<DropOperation> get allowedOperations => {DropOperation.copy};
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
  @override
  String toString({DiagnosticLevel minLevel = DiagnosticLevel.info}) => 's';
}

const ctrl = LogicalKeyboardKey.controlLeft;
const shift = LogicalKeyboardKey.shiftLeft;
const down = true;
const up = false;

typedef Step = (bool, LogicalKeyboardKey);

void main() {
  for (final (style, pump, area) in [
    (
      'Windows Style',
      (WidgetTester t) => pumpExplorerFiles(t, client: FilesClient()),
      find.byType(ExplorerFileArea),
    ),
    (
      'macOS Style',
      (WidgetTester t) => pumpMac(t, client: FilesClient()),
      find.byType(MacFileArea),
    ),
    (
      'Linux Style',
      (WidgetTester t) => pumpLinux(t, client: FilesClient()),
      find.byType(LinuxFileArea),
    ),
  ]) {
    /// [last] is the time between the last key and the button.
    void check(
      String name,
      List<Step> steps, {
      required List<String> labels,
      required String does,
      int last = 40,
    }) => testWidgets('$style: $name', (t) async {
      final shell = await pump(t);
      final session = _Session(
        PaneDragData(kBox, 'Photos', [
          RcloneFile.fromJson(file('Photos/one.jpg')),
        ]),
      );
      final region = find
          .descendant(of: area, matching: find.byType(DropRegion))
          .first;
      final watch = find
          .descendant(of: area, matching: find.byType(DropMonitor))
          .first;
      final at = t.getCenter(
        find.descendant(of: area, matching: find.text('Archive')).first,
      );
      DropPosition place(Finder of, Offset at) =>
          DropPosition(local: at - t.getTopLeft(of), global: at);
      final said = <String>[];
      Future<void> over(Offset at) async {
        await t
            .widget<DropRegion>(region)
            .onDropOver(
              DropOverEvent(session: session, position: place(region, at)),
            );
        t.widget<DropMonitor>(watch).onDropOver!(
          MonitorDropOverEvent(
            session: session,
            position: place(watch, at),
            isInside: true,
          ),
        );
        await t.pump();
        final label = t
            .widget<Text>(find.textContaining(RegExp('^(Copy|Move) to')).first)
            .data!;
        if (said.isEmpty || said.last != label) said.add(label);
      }

      await over(at);
      final held = <LogicalKeyboardKey>{};
      for (final (i, (press, key)) in steps.indexed) {
        if (press) {
          held.add(key);
          await t.sendKeyDownEvent(key);
        } else {
          held.remove(key);
          await t.sendKeyUpEvent(key);
        }
        // The system tells of a drag for the key, and as the hand trembles.
        await over(at);
        // A key that is pressed is held for a while, unless it is the last one.
        final wait = i == steps.length - 1
            ? last
            : steps[i + 1].$1 == up && press
            ? 600
            : 40;
        await t.pump(Duration(milliseconds: wait ~/ 2));
        await over(at + const Offset(1, 0));
        await t.pump(Duration(milliseconds: wait - wait ~/ 2));
      }
      expect(said, labels);
      final region0 = t.widget<DropRegion>(region);
      await region0.onPerformDrop(
        PerformDropEvent(
          session: session,
          position: place(region, at + const Offset(1, 0)),
          acceptedOperation: DropOperation.copy,
        ),
      );
      region0.onDropLeave?.call(DropEvent(session: session));
      final watch0 = t.widget<DropMonitor>(watch);
      watch0.onDropLeave!(DropEvent(session: session));
      watch0.onDropEnded!(DropEvent(session: session));
      await t.pumpAndSettle();
      for (final key in held) {
        await t.sendKeyUpEvent(key);
      }
      final ran = [
        for (final m in ['copyfile', 'movefile'])
          for (final p in shell.client.sent('operations/$m'))
            '$m ${p['srcFs']}${p['srcRemote']} > ${p['dstFs']}${p['dstRemote']}',
      ];
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 10));
      expect(ran, ['$does box:Photos/one.jpg > work:Archive/one.jpg']);
    }, variant: shellPlatform);

    const copy = 'Copy to Archive';
    const move = 'Move to Archive';

    check('no key copies', [], labels: [copy], does: 'copyfile');
    check(
      'Shift held moves',
      [(down, shift)],
      labels: [copy, move],
      does: 'movefile',
    );
    check(
      'Shift let go of with the button moves, as meant',
      [(down, shift), (up, shift)],
      labels: [copy, move, copy],
      does: 'movefile',
    );

    const swapped = [(down, shift), (up, shift), (down, ctrl)];
    check(
      'Shift swapped for Ctrl, 300 ms before the button, copies',
      swapped,
      labels: [copy, move, copy],
      does: 'copyfile',
      last: 300,
    );
    check(
      'Shift swapped for Ctrl, which is held at the drop, copies',
      swapped,
      labels: [copy, move, copy],
      does: 'copyfile',
    );

    check(
      'both keys, let go of Shift first, copies',
      [(down, ctrl), (down, shift), (up, shift), (up, ctrl)],
      labels: [copy],
      does: 'copyfile',
    );
    const both = [(down, ctrl), (down, shift), (up, ctrl), (up, shift)];
    check(
      'both keys, let go of Ctrl first, 300 ms before the button, copies',
      both,
      labels: [copy, move, copy],
      does: 'copyfile',
      last: 300,
    );
    check(
      'both keys, let go of Ctrl first, copies',
      both,
      labels: [copy, move, copy],
      does: 'copyfile',
    );
  }
}

/// A finger drag that ends within the frame in which its hold fired does not go
/// to the target of an earlier drag, which no label named this time.
library;

import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/ui/layout_kit/back.dart';
import 'package:airclone/src/ui/layout_kit/drag.dart';
import 'package:airclone/src/ui/layout_kit/menu_panel.dart';
import 'package:airclone/src/ui/mac/mac_column.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/mac_files.dart';
import 'support/mac_touch_rig.dart';
import 'support/shell_harness.dart';

const _hold = Duration(milliseconds: 550);

List<String> _sent(Shell shell) => [
  for (final (m, p) in shell.client.calls)
    if (p['srcRemote'] != null)
      '${m.split('/').last} ${p['srcFs']}${p['srcRemote']} > '
          '${p['dstFs']}${p['dstRemote']}',
];

Finder _column(String name) =>
    find.byWidgetPredicate((w) => w is MacColumnRow && w.file.name == name);

/// A whole drag, with its label.
Future<void> _dragTo(WidgetTester t, Finder what, Finder where) async {
  final finger = await t.startGesture(t.getCenter(what));
  await t.pump(_hold);
  await finger.moveTo(t.getCenter(where) + const Offset(9, 0));
  await t.pump();
  await finger.moveTo(t.getCenter(where));
  await t.pump();
  expect(find.text('Copy to Archive'), findsOneWidget);
  await finger.up();
  await t.pumpAndSettle();
}

/// A finger that drifts while it rests, passes the slop just after the hold
/// fired, and lifts. [frame]: a frame is drawn between the hold and that move.
Future<void> _flick(WidgetTester t, Finder what, {required bool frame}) async {
  // Near the left: in the list, the transfers of the first drag cover the rest.
  final row = t.getRect(what);
  final finger = await t.startGesture(row.centerLeft + const Offset(60, 0));
  await t.pump(const Duration(milliseconds: 100));
  await finger.moveBy(const Offset(0, 12));
  await t.pump(const Duration(milliseconds: 100));
  // The timer of the hold fires, and no frame is drawn.
  await t.binding.delayed(const Duration(milliseconds: 400));
  expect(find.byType(KitMenuPanel, skipOffstage: false), findsNothing);
  expect(KitFloats.instance.length, greaterThan(0), reason: 'the hold fired');
  if (frame) await t.pump();
  await finger.moveBy(const Offset(0, 9));
  expect(find.byType(KitDropLabel), findsNothing);
  await finger.up();
  await t.pumpAndSettle();
}

void main() {
  for (final view in [ViewMode.list, ViewMode.grid, ViewMode.columns]) {
    final columns = view == ViewMode.columns;
    Finder item(String name) => columns ? _column(name) : rowOf(name);

    for (final (name, earlier, frame) in [
      ('after an earlier drag', true, false),
      ('control: no earlier drag', false, false),
      ('control: the menu was drawn', true, true),
    ]) {
      testWidgets('${view.name}, $name: nothing goes without a label', (
        t,
      ) async {
        final shell = await pumpMacTouch(t, size: kTabletLow);
        shell.pane(0).setViewMode(view);
        await t.pumpAndSettle();
        if (earlier) {
          await _dragTo(t, item('beta.txt'), item('Archive'));
          expect(_sent(shell), [
            'copyfile work:beta.txt > work:Archive/beta.txt',
          ]);
        }
        await shell.pane(0).goTo(kDrive, 'Photos');
        await t.pumpAndSettle();
        shell.client.calls.clear();
        await _flick(t, item('one.jpg'), frame: frame);
        expect(_sent(shell), isEmpty);
      }, variant: shellPlatform);
    }
  }
}

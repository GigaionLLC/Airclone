/// Quick Look, when the user deletes one file and the one it shows was taken away
/// by somebody else since the last listing.
library;

import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/ui/mac/mac_quick_look.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/mac_look_client.dart';
import 'support/mac_rig.dart';
import 'support/shell_harness.dart';

final _panel = find.byType(MacQuickLookPanel);

String? _shown(WidgetTester t) {
  for (final n in ['a.txt', 'b.txt', 'c.txt', 'd.bin']) {
    final f = find.descendant(
      of: _panel,
      matching: find.byWidgetPredicate(
        (w) => w is Text && w.semanticsLabel == n,
      ),
    );
    if (f.evaluate().isNotEmpty) return n;
  }
  return null;
}

Set<String> _selected(Shell shell) => shell.state(0).viewMode.byPath
    ? shell.state(0).tree.selected
    : shell.state(0).selected;

List<Object?> _deleted(Shell shell) => [
  for (final (m, p) in shell.client.calls)
    if (m == 'operations/deletefile' || m == 'operations/purge') p['remote'],
];

/// Where [name] is in the files, beside the panel.
Offset _spot(WidgetTester t, String name) {
  final panel = t.any(_panel) ? t.getRect(_panel) : Rect.zero;
  for (final e
      in find
          .byWidgetPredicate((w) => w is Text && w.semanticsLabel == name)
          .evaluate()) {
    final box = e.renderObject! as RenderBox;
    final rect = box.localToGlobal(Offset.zero) & box.size;
    for (final p in [rect.center, rect.centerLeft + const Offset(3, 0)]) {
      if (!panel.contains(p)) return p;
    }
  }
  fail('$name is not to be seen');
}

Future<void> _agree(WidgetTester t) async {
  await t.tap(find.widgetWithText(FilledButton, 'Delete'));
  await t.pumpAndSettle();
}

/// a.txt is selected with a click and shown with Space; then d.bin is deleted with
/// its menu. [lost]: somebody else took a.txt away meanwhile.
Future<Shell> _deleteOther(
  WidgetTester t,
  ViewMode view, {
  required bool lost,
}) async {
  final client = LookClient();
  final shell = await pumpMac(t, client: client);
  shell.pane(0).setViewMode(view);
  await t.pumpAndSettle();
  await t.tapAt(_spot(t, 'a.txt'), kind: PointerDeviceKind.mouse);
  await t.pumpAndSettle();
  await t.pump(const Duration(seconds: 1));
  expect(_selected(shell), {'a.txt'});
  await shell.press(LogicalKeyboardKey.space);
  expect(_shown(t), 'a.txt');
  // Out of the way of the other files, by its bar.
  await t.dragFrom(
    t.getRect(_panel).topCenter + const Offset(0, 12),
    const Offset(300, 300),
    kind: PointerDeviceKind.mouse,
  );
  await t.pumpAndSettle();
  expect(_shown(t), 'a.txt');

  if (lost) client.folders!['']!.removeWhere((f) => f['Name'] == 'a.txt');

  await t.tapAt(
    _spot(t, 'd.bin'),
    buttons: kSecondaryButton,
    kind: PointerDeviceKind.mouse,
  );
  await t.pumpAndSettle();
  expect(_selected(shell), {'a.txt'}, reason: 'a right click selects nothing');
  await t.tap(find.text('Delete\u2026').last);
  await t.pumpAndSettle();
  expect(
    find.descendant(
      of: find.byType(AlertDialog),
      matching: find.textContaining('d.bin'),
    ),
    findsWidgets,
  );
  await _agree(t);
  expect(_deleted(shell), ['d.bin']);
  return shell;
}

void main() {
  for (final view in [ViewMode.list, ViewMode.grid, ViewMode.columns]) {
    testWidgets('${view.name}: the shown one is there still, and stays '
        'selected and shown', (t) async {
      final shell = await _deleteOther(t, view, lost: false);
      expect(_selected(shell), {'a.txt'});
      expect(_shown(t), 'a.txt');
    }, variant: shellPlatform);

    testWidgets('${view.name}: lost by itself, nothing deleted: nothing '
        'is selected', (t) async {
      final client = LookClient();
      final shell = await pumpMac(t, client: client);
      shell.pane(0).setViewMode(view);
      await t.pumpAndSettle();
      await t.tapAt(_spot(t, 'a.txt'), kind: PointerDeviceKind.mouse);
      await t.pumpAndSettle();
      await t.pump(const Duration(seconds: 1));
      await shell.press(LogicalKeyboardKey.space);
      expect(_shown(t), 'a.txt');
      client.folders!['']!.removeWhere((f) => f['Name'] == 'a.txt');
      await shell.pane(0).refresh();
      await t.pumpAndSettle();
      expect(_selected(shell), isEmpty);
      expect(_shown(t), isNull);
    }, variant: shellPlatform);

    testWidgets('${view.name}: the user deleted d.bin, a.txt was lost by '
        'itself: b.txt was never picked', (t) async {
      final shell = await _deleteOther(t, view, lost: true);
      final selected = {..._selected(shell)};
      final shown = _shown(t);
      await shell.press(LogicalKeyboardKey.delete);
      final asked = find
          .widgetWithText(FilledButton, 'Delete')
          .evaluate()
          .isNotEmpty;
      if (asked) await _agree(t);
      expect(
        (selected: '$selected', shown: shown, deleted: '${_deleted(shell)}'),
        (selected: '{}', shown: null, deleted: '[d.bin]'),
      );
    }, variant: shellPlatform);
  }
}

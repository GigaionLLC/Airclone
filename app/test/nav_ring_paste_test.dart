/// Windows Style: Ctrl+V in the navigation pane goes to the row with the ring, as
/// Enter does, also when the ring was only just arrived at.
library;

import 'package:airclone/src/ui/explorer/explorer_nav_pane.dart';
import 'package:airclone/src/ui/explorer/explorer_nav_pane_row.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/explorer_files.dart';
import 'support/mac_files.dart' show FilesClient;
import 'support/shell_harness.dart';

void main() {
  group('nav pane ring', () {
    String? ring(WidgetTester t) => [
      for (final e in find.byType(ExplorerNavPaneRow).evaluate())
        if (e.widget case ExplorerNavPaneRow(ring: true, :final item))
          item.label,
    ].firstOrNull;
    bool inNav() =>
        FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<ExplorerNavPane>() !=
        null;
    List<String> sent(Shell shell) => [
      for (final (m, p) in shell.client.calls)
        if (m == 'operations/movefile' || m == 'operations/copyfile')
          '${p['dstFs']}${p['dstRemote']}',
    ];

    void check(
      String name,
      LogicalKeyboardKey take,
      Future<void> Function(WidgetTester t, Shell shell) body,
    ) => testWidgets(name, (t) async {
      final shell = await pumpExplorerFiles(t, client: FilesClient());
      await shell.pane(0).navigateTo('Photos');
      await t.pumpAndSettle();
      await t.tapAt(shell.on('one.jpg'), kind: PointerDeviceKind.mouse);
      await t.pumpAndSettle();
      await shell.press(take, ctrl: true);
      await shell.pane(0).navigateTo('Archive');
      await t.pumpAndSettle();
      for (var i = 0; i < 8 && !inNav(); i++) {
        await shell.press(LogicalKeyboardKey.f6);
      }
      expect(inNav(), isTrue);
      expect(ring(t), 'work', reason: 'the ring is drawn on arrival');
      expect(shell.state(0).path, 'Archive');
      try {
        await body(t, shell);
      } finally {
        await t.pump(const Duration(seconds: 10));
        await t.pumpAndSettle();
      }
    }, variant: shellPlatform);

    for (final (what, take) in [
      ('copied', LogicalKeyboardKey.keyC),
      ('cut', LogicalKeyboardKey.keyX),
    ]) {
      check('$what: ring moved off work and back', take, (t, s) async {
        await s.press(LogicalKeyboardKey.arrowDown);
        expect(ring(t), isNot('work'));
        await s.press(LogicalKeyboardKey.arrowUp);
        expect(ring(t), 'work');
        await s.press(LogicalKeyboardKey.keyV, ctrl: true);
        expect(sent(s), ['work:one.jpg']);
      });
      check('$what: ring on work on arrival', take, (t, s) async {
        await s.press(LogicalKeyboardKey.keyV, ctrl: true);
        expect(sent(s), ['work:one.jpg']);
      });
    }
    check(
      'Enter on arrival is about the row with the ring',
      LogicalKeyboardKey.keyC,
      (t, s) async {
        await s.press(LogicalKeyboardKey.enter);
        expect((s.state(0).remote, s.state(0).path), (kDrive, ''));
      },
    );
  });
}

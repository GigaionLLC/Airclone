/// The Windows Style layout must never delete, move, rename or fill anything the
/// user did not see and choose: keys faster than the screen, a folder that
/// changes under the pointer, two tabs with files of the same name.
library;

import 'package:airclone/src/ui/explorer/explorer_tabs.dart';
import 'package:airclone/src/ui/layout_kit/rename_field.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/explorer_files.dart';
import 'support/mac_files.dart' show FilesClient, file;
import 'support/shell_harness.dart';

const _delete = LogicalKeyboardKey.delete;
const _f2 = LogicalKeyboardKey.f2;
const _escape = LogicalKeyboardKey.escape;

/// What the screen says would be deleted.
Finder get _question => find.widgetWithText(FilledButton, 'Delete');
final _box = find.byType(KitRenameField);

void main() {
  void check(String name, Future<void> Function(WidgetTester t) body) =>
      testWidgets(name, body, variant: shellPlatform);

  group('a name typed in one tab', () {
    for (final view in kFlatViews) {
      check('${view.name}: a click on another tab does not take it along', (
        t,
      ) async {
        final shell = await pumpExplorerTabs(t, view);
        shell.pane(0).selectOnly('beta.txt');
        await t.pumpAndSettle();
        await shell.press(_f2);
        await t.enterText(
          find.descendant(of: _box, matching: find.byType(EditableText)),
          'mine.txt',
        );
        await t.tap(
          find.descendant(
            of: find.byType(ExplorerTabStrip),
            matching: find.text('box'),
          ),
          kind: PointerDeviceKind.mouse,
        );
        await t.pumpAndSettle();
        expect(shell.state(0).remote, kBox);
        expect(_box, findsNothing);
        expect(shell.renamed, ['work:beta.txt > work:mine.txt']);
      });
    }
  });

  group('keys before the name box is there', () {
    for (final view in kFlatViews) {
      check('${view.name}: F2, then Delete at once, is about the name', (
        t,
      ) async {
        final shell = await pumpExplorerFiles(t);
        await shell.show(view);
        await t.tapAt(shell.on('beta.txt'), kind: PointerDeviceKind.mouse);
        await t.pumpAndSettle();
        await t.sendKeyEvent(_f2);
        await t.sendKeyEvent(_delete);
        await t.pumpAndSettle();
        expect(_question, findsNothing);
        expect(_box, findsOneWidget);
        expect(shell.picked(), {'beta.txt'});
        await shell.press(_escape);
        expect(_box, findsNothing);
        // The keys are back with the files.
        await shell.press(_delete);
        expect(_question, findsOneWidget);
        expect(shell.gone, isEmpty);
      });

      check('${view.name}: letters at once do not jump to another file', (
        t,
      ) async {
        final shell = await pumpExplorerFiles(t);
        await shell.show(view);
        await t.tapAt(shell.on('beta.txt'), kind: PointerDeviceKind.mouse);
        await t.pumpAndSettle();
        await t.sendKeyEvent(_f2);
        await t.sendKeyEvent(LogicalKeyboardKey.keyU, character: 'u');
        await t.pumpAndSettle();
        expect(shell.picked(), {'beta.txt'});
        expect(_box, findsOneWidget);
      });
    }
  });

  group('a click before the change is drawn', () {
    for (final view in kFlatViews) {
      check('${view.name}: takes the file that was there', (t) async {
        final client = FilesClient();
        client.folders![''] = [
          for (final n in 'bcde'.split('')) file('$n.bin'),
        ];
        final shell = await pumpExplorerFiles(t, client: client);
        await shell.show(view);
        final at = shell.on('c.bin');
        client.folders!['']!.add(file('a.bin'));
        await shell.pane(0).refresh();
        await t.tapAt(at, kind: PointerDeviceKind.mouse);
        await t.pumpAndSettle();
        expect(shell.picked(), {'c.bin'});
      });

      check('${view.name}: takes nothing in a folder nobody saw yet', (
        t,
      ) async {
        final shell = await pumpExplorerFiles(t);
        await shell.show(view);
        final at = shell.on('Photos');
        await shell.pane(0).navigateTo('Photos');
        await t.tapAt(at, kind: PointerDeviceKind.mouse);
        await t.pumpAndSettle();
        expect(shell.picked(), isEmpty);
      });
    }
  });
}

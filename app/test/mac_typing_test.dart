/// While something is typed in the macOS Style layout, its keys are for the text
/// and never for the files that are selected.
library;

import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/ui/mac/mac_path_bar.dart';
import 'package:airclone/src/ui/mac/mac_search_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/mac_rig.dart';
import 'support/shell_harness.dart';

void main() {
  Future<void> try_(
    WidgetTester t,
    Shell shell,
    Finder field, {
    required String text,
  }) async {
    final node = t.widget<EditableText>(field).focusNode;
    expect(node.hasFocus, isTrue);
    for (final empty in [true, false]) {
      for (final (key, ctrl, shift) in [
        (LogicalKeyboardKey.delete, false, false),
        (LogicalKeyboardKey.delete, true, false),
        (LogicalKeyboardKey.delete, false, true),
        (LogicalKeyboardKey.backspace, false, false),
        (LogicalKeyboardKey.keyZ, true, false),
        (LogicalKeyboardKey.keyX, true, false),
        (LogicalKeyboardKey.keyV, true, false),
        (LogicalKeyboardKey.keyA, true, false),
        (LogicalKeyboardKey.keyD, true, false),
        (LogicalKeyboardKey.home, false, false),
        (LogicalKeyboardKey.end, false, false),
        (LogicalKeyboardKey.space, false, false),
        (LogicalKeyboardKey.f2, false, false),
        (LogicalKeyboardKey.arrowUp, true, false),
        (LogicalKeyboardKey.arrowDown, true, false),
        (LogicalKeyboardKey.arrowLeft, false, false),
      ]) {
        await t.enterText(field, empty ? '' : text);
        await t.pumpAndSettle();
        await shell.press(key, ctrl: ctrl, shift: shift);
        final what = '${key.debugName} ctrl $ctrl shift $shift empty $empty';
        expect(find.byType(Dialog), findsNothing, reason: what);
        expect(find.byType(AlertDialog), findsNothing, reason: what);
        expect(node.hasFocus, isTrue, reason: what);
        expect(shell.state(0).path, 'Photos', reason: what);
        expect(shell.state(0).selectionCount, 1, reason: what);
      }
    }
    expect(shell.client.writes, isEmpty);
  }

  testWidgets('in the search', (t) async {
    final shell = await pumpMac(t);
    await shell.pane(0).goTo(kDrive, 'Photos');
    shell.pane(0).selectTreeOnly('Photos/one.txt');
    await t.pumpAndSettle();
    await shell.press(LogicalKeyboardKey.keyF, ctrl: true);
    final field = find.descendant(
      of: find.byType(MacSearchField),
      matching: find.byType(EditableText),
    );
    await try_(t, shell, field, text: 'one');
    // Enter only goes to the files: it opens and renames nothing.
    await t.enterText(field, 'one');
    await shell.press(LogicalKeyboardKey.enter);
    expect(find.byType(Dialog), findsNothing);
    expect(shell.state(0).path, 'Photos');
    expect(shell.container.read(paneFilterFocusProvider(0)).hasFocus, isFalse);
  }, variant: shellPlatform);

  testWidgets('in the path', (t) async {
    final shell = await pumpMac(t);
    await shell.pane(0).goTo(kDrive, 'Photos');
    shell.pane(0).selectTreeOnly('Photos/one.txt');
    await t.pumpAndSettle();
    await shell.press(LogicalKeyboardKey.keyL, ctrl: true);
    final field = find.descendant(
      of: find.byType(MacPathBar),
      matching: find.byType(EditableText),
    );
    await try_(t, shell, field, text: 'work:Photos');
    await shell.press(LogicalKeyboardKey.escape);
    expect(field, findsNothing);
    expect(shell.client.writes, isEmpty);
  }, variant: shellPlatform);
}

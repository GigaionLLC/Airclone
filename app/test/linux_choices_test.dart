/// The small windows of the Linux Style layout for columns, captions and a
/// pattern.
library;

import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/linux_options.dart';
import 'package:airclone/src/ui/linux/linux_captions_dialog.dart';
import 'package:airclone/src/ui/linux/linux_columns_dialog.dart';
import 'package:airclone/src/ui/linux/linux_dialog.dart';
import 'package:airclone/src/ui/linux/linux_pattern_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/linux_look_client.dart';
import 'support/linux_rig.dart';
import 'support/shell_harness.dart';

Finder _switch(String label) => find.widgetWithText(LinuxSwitchRow, label);

void main() {
  testWidgets('columns: a change shows at once and is kept', (t) async {
    final shell = await pumpLinux(t);
    LinuxOptions options() => shell.container.read(linuxOptionsProvider);
    showLinuxColumns(shell.scope());
    await t.pumpAndSettle();
    expect(t.widget<LinuxSwitchRow>(_switch('Size')).on, isTrue);
    expect(t.widget<LinuxSwitchRow>(_switch('Type')).on, isFalse);
    await t.tap(_switch('Type'));
    await t.pumpAndSettle();
    expect(options().columns, LinuxColumn.values.toSet());
    expect(t.widget<LinuxSwitchRow>(_switch('Type')).on, isTrue);
    // By keys too: past the button that closes it.
    await shell.press(LogicalKeyboardKey.tab);
    await shell.press(LogicalKeyboardKey.tab);
    await shell.press(LogicalKeyboardKey.space);
    expect(options().columns, {LinuxColumn.type, LinuxColumn.modified});
    await shell.press(LogicalKeyboardKey.escape);
    expect(find.byType(LinuxChoices), findsNothing);
    expect(options().columns, {LinuxColumn.type, LinuxColumn.modified});
  }, variant: shellPlatform);

  testWidgets('captions stand in one order, however they were chosen', (
    t,
  ) async {
    final shell = await pumpLinux(t);
    LinuxOptions options() => shell.container.read(linuxOptionsProvider);
    showLinuxCaptions(shell.scope());
    await t.pumpAndSettle();
    for (final label in ['Modified', 'Size']) {
      await t.tap(_switch(label));
      await t.pumpAndSettle();
    }
    expect(options().captions, [LinuxCaption.size, LinuxCaption.modified]);
    await t.tap(find.byTooltip('Close'));
    await t.pumpAndSettle();
    expect(find.byType(LinuxChoices), findsNothing);
  }, variant: shellPlatform);

  testWidgets('a pattern says how many match, and selects those', (t) async {
    final shell = await pumpLinux(t, client: LookClient());
    shell.pane(0).selectOnly('Photos');
    showLinuxPattern(shell.scope());
    await t.pumpAndSettle();
    Future<void> type(String text) async {
      await t.enterText(find.byType(TextField).last, text);
      await t.pumpAndSettle();
    }

    expect(find.textContaining('Examples'), findsOneWidget);
    await type('*.TXT');
    expect(find.text('3 of 5 here match'), findsOneWidget);
    // Nothing is selected before it is asked for.
    expect(shell.state(0).selected, {'Photos'});
    await type('*.zip');
    expect(find.text('Nothing here matches'), findsOneWidget);
    // Enter then leaves the window and the selection as they are.
    await t.testTextInput.receiveAction(TextInputAction.done);
    await t.pumpAndSettle();
    expect(find.text('Nothing here matches'), findsOneWidget);
    expect(shell.state(0).selected, {'Photos'});
    await type('?.txt');
    await t.tap(find.text('Select'));
    await t.pumpAndSettle();
    expect(shell.state(0).selected, {'a.txt', 'b.txt', 'c.txt'});
    expect(find.textContaining('here match'), findsNothing);
  }, variant: shellPlatform);

  testWidgets('with folders open in place it takes the right twin', (t) async {
    final shell = await pumpLinux(
      t,
      client: LookClient(),
      prefs: {'linux_options_v1': '{"foldersOpen":true}'},
    );
    shell.pane(0).setViewMode(ViewMode.list);
    await t.pumpAndSettle();
    expect(shell.state(0).viewMode, ViewMode.tree);
    int select(String pattern) =>
        linuxSelectMatching(shell.pane(0), shell.state(0), pattern);
    // What is in a folder that is closed is not on the screen.
    expect(select('t*.txt'), 0);
    await shell.pane(0).toggleExpand('Photos');
    await t.pumpAndSettle();
    expect(select('t*.txt'), 1);
    expect(shell.state(0).tree.selected, {'Photos/two.txt'});
    expect(select('a.*'), 2);
    expect(shell.state(0).tree.selected, {'a.txt', 'Photos/a.txt'});
  }, variant: shellPlatform);

  test('patterns', () {
    for (final (name, pattern, wanted) in [
      ('sea.jpg', '*', true),
      ('sea.jpg', 'SEA.*', true),
      ('sea.jpg', '*a*g', true),
      ('sea.jpg', 's?a.jpg', true),
      ('sea.jpg', 'sea', false),
      ('sea.jpg', 'sea.jpg?', false),
      ('a+b (1).txt', 'a+b (?).txt', true),
      ('\u6d77.jpg', '?.jpg', true),
      ('\u{1F30A}.jpg', '?.jpg', true),
      ('a\nb', 'a*b', true),
    ]) {
      expect(linuxMatches(name, pattern), wanted, reason: '$name $pattern');
    }
    // Many stars take no longer than few.
    final time = Stopwatch()..start();
    expect(linuxMatches('a' * 250, '${'*a' * 40}b'), isFalse);
    expect(time.elapsedMilliseconds, lessThan(500));
  });
}

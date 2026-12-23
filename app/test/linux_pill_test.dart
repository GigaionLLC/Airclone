/// The line that says what is selected.
library;

import 'package:airclone/src/ui/linux/linux_file_area.dart';
import 'package:airclone/src/ui/linux/linux_pill.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/linux_files_rig.dart';
import 'support/linux_rig.dart';
import 'support/shell_harness.dart';

typedef _K = LogicalKeyboardKey;

void main() {
  testWidgets('one, several, folders apart, and "at least"', (t) async {
    final shell = await pumpLinux(t, client: linuxFiles());
    expect(shell.pill, isNull);
    await shell.click('coast.jpg');
    expect(shell.pill, '"coast.jpg" selected (2.0 KB)');
    await shell.click('apple.txt', hold: _K.controlLeft);
    expect(shell.pill, '2 items selected (4.9 KB)');
    await shell.click('zebra.pdf', hold: _K.controlLeft);
    expect(shell.pill, '3 items selected (at least 4.9 KB)');
    await shell.click('Beach', hold: _K.controlLeft);
    expect(
      shell.pill,
      '1 folder selected, 3 other items selected (at least 4.9 KB)',
    );
  }, variant: shellPlatform);

  testWidgets('it goes out of the way of the pointer, and of the last file', (
    t,
  ) async {
    final shell = await pumpLinux(t, client: linuxManyFiles(60));
    await shell.press(_K.end);
    final area = t.getRect(find.byType(LinuxFileArea));
    final pill = t.getRect(find.byType(LinuxPill));
    expect((area.right - pill.right, area.bottom - pill.bottom), (4, 4));
    expect(
      t.getRect(shell.item('file 59.txt')).bottom,
      lessThanOrEqualTo(pill.top),
    );
    final mouse = TestPointer(5, PointerDeviceKind.mouse);
    await t.sendEventToBinding(mouse.hover(pill.center));
    await t.pumpAndSettle();
    expect(t.getRect(find.byType(LinuxPill)).left - area.left, 4);
    await t.sendEventToBinding(mouse.hover(area.center));
    await t.pumpAndSettle();
    expect(t.getRect(find.byType(LinuxPill)), pill);
  }, variant: shellPlatform);

  testWidgets('a screen reader hears it once the keys rest', (t) async {
    final semantics = t.ensureSemantics();
    final shell = await pumpLinux(t, client: linuxFiles());
    final said = find.bySemanticsLabel('"Beach" selected');
    await shell.press(_K.arrowDown);
    await shell.press(_K.arrowDown);
    expect(said, findsNothing);
    await t.pump(LinuxPill.pause);
    await t.pump();
    expect(said, findsOneWidget);
    semantics.dispose();
  }, variant: shellPlatform);
}

/// What went wrong when Linux Style was used as a real app: each test is one
/// thing somebody ran into.
library;

import 'package:airclone/src/ui/layout_kit/drag.dart';
import 'package:airclone/src/ui/linux/linux_drag.dart';
import 'package:airclone/src/ui/linux/linux_sidebar_drop.dart';
import 'package:airclone/src/ui/native_drag.dart';
import 'package:airclone/src/ui/pane_drag.dart';
import 'package:airclone_rc/airclone_rc.dart' show RcloneFile;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/linux_files_rig.dart';
import 'support/linux_rig.dart';
import 'support/shell_harness.dart';

typedef _K = LogicalKeyboardKey;

/// `Beach` and `Beach/Deep` are open in place.
Future<Shell> _opened(WidgetTester t, {ShellClient? client}) async {
  final shell = await pumpLinux(t, client: client ?? linuxFiles());
  await shell.options((o) => o.copyWith(foldersOpen: true));
  await shell.pane(0).expandNode('Beach');
  await shell.pane(0).expandNode('Beach/Deep');
  await t.pumpAndSettle();
  return shell;
}

/// Presses [path] and starts to drag it, as the system would ask for it.
Future<PaneDragData?> _drag(WidgetTester t, Shell shell, String path) async {
  final mouse = await t.startGesture(
    shell.at(path),
    kind: PointerDeviceKind.mouse,
  );
  final area = t.widget<KitFilesDraggable>(find.byType(KitFilesDraggable));
  expect(area.canStart(), isTrue);
  final files = area.start();
  await mouse.cancel();
  await t.pumpAndSettle();
  return files;
}

void main() {
  testWidgets('a drag takes what is selected in all folders, and all of it '
      'arrives', (t) async {
    final shell = await _opened(
      t,
      client: linuxFiles()..features = {'Move': true},
    );
    await shell.click('dune.txt');
    await shell.click('Beach/sand.txt', hold: _K.controlLeft);
    // It goes along with its folder.
    await shell.click('Beach/Deep/shell.txt', hold: _K.controlLeft);
    await shell.click('Beach/Deep', hold: _K.controlLeft);
    final files = (await _drag(t, shell, 'dune.txt'))!;
    expect(
      [
        for (final g in files.folders)
          for (final f in g.files) joinPath(g.parentPath, f.name),
      ],
      ['dune.txt', 'Beach/Deep', 'Beach/sand.txt'],
    );
    // One that is not selected goes alone.
    expect((await _drag(t, shell, 'coast.jpg'))!.count, 1);

    final watch = find.byType(KitDragWatch).last;
    final at = shell.at('Trip');
    t.widget<KitDragWatch>(watch).onOver(files, at - t.getTopLeft(watch), at);
    await t.pump();
    t
        .widget<NativePaneDropRegion>(
          find
              .ancestor(of: watch, matching: find.byType(NativePaneDropRegion))
              .first,
        )
        .onDrop!(files);
    await t.pumpAndSettle();
    expect(
      [
        for (final p in shell.client.sent('operations/movefile'))
          (p['srcRemote'], p['dstRemote']),
      ],
      unorderedEquals([
        ('dune.txt', 'Trip/dune.txt'),
        ('Beach/sand.txt', 'Trip/sand.txt'),
        ('Beach/Deep', 'Trip/Deep'),
      ]),
    );
  }, variant: shellPlatform);

  testWidgets('the picture under the pointer counts all that is dragged', (
    t,
  ) async {
    final shell = await _opened(t);
    await shell.click('dune.txt');
    await shell.click('Beach/sand.txt', hold: _K.controlLeft);
    final files = (await _drag(t, shell, 'dune.txt'))!;
    await t.pumpWidget(
      MaterialApp(home: Center(child: LinuxDragPicture(files))),
    );
    expect(find.text('2'), findsOneWidget);
  }, variant: shellPlatform);

  test('folders of several folders all become bookmarks', () {
    final files = PaneDragData(
      kDrive,
      'a',
      [entry('a/one', dir: true), entry('a/file.txt')],
      more: [
        (parentPath: 'b', files: [entry('b/two', dir: true)]),
      ],
    );
    expect([for (final p in linuxPinsOf(files)) p.path], ['a/one', 'b/two']);
  });

  testWidgets('what was cut is pale in every folder', (t) async {
    final shell = await _opened(t);
    await shell.click('dune.txt');
    await shell.click('Beach/sand.txt', hold: _K.controlLeft);
    await shell.press(_K.keyX, ctrl: true);
    expect(shell.look('dune.txt').pale, isTrue);
    expect(shell.look('Beach/sand.txt').pale, isTrue);
    expect(shell.look('Beach/apple.txt').pale, isFalse);
  }, variant: shellPlatform);
}

RcloneFile entry(String path, {bool dir = false}) =>
    RcloneFile.fromJson(linuxEntry(path, dir: dir));

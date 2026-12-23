/// What went wrong when Linux Style was used as a real app: each test is one
/// thing somebody ran into.
library;

import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/folder_outcome.dart';
import 'package:airclone/src/state/transfers_list.dart';
import 'package:airclone/src/ui/layout_kit/drag.dart';
import 'package:airclone/src/ui/layout_kit/drag_keys_held.dart';
import 'package:airclone/src/ui/linux/linux_drag.dart';
import 'package:airclone/src/ui/linux/linux_file_area.dart';
import 'package:airclone/src/ui/linux/linux_jobs_bubble.dart';
import 'package:airclone/src/ui/linux/linux_message.dart';
import 'package:airclone/src/ui/linux/linux_places_page.dart';
import 'package:airclone/src/ui/linux/linux_preview.dart';
import 'package:airclone/src/ui/linux/linux_sidebar.dart';
import 'package:airclone/src/ui/linux/linux_sidebar_drop.dart';
import 'package:airclone/src/ui/linux/linux_sidebar_row.dart';
import 'package:airclone/src/ui/linux/linux_spec.dart';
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
  testWidgets('a folder that was open in place still shows its files after a '
      'refresh somewhere else', (t) async {
    final shell = await _opened(t);
    await shell.pane(0).navigateTo('Trip');
    await shell.pane(0).refresh();
    await t.pumpAndSettle();
    await shell.pane(0).back();
    await t.pumpAndSettle();
    expect(
      shell.names,
      containsAll(['Beach/sand.txt', 'Beach/Deep/shell.txt']),
    );
  }, variant: shellPlatform);

  testWidgets('where nothing is open in place, nobody has to say where things '
      'went', (t) async {
    final shell = await _opened(t);
    await shell.click('dune.txt');
    await shell.press(_K.keyC, ctrl: true);
    await shell.pane(0).navigateTo('Trip');
    await t.pumpAndSettle();
    await shell.press(_K.keyV, ctrl: true);
    expect(shell.client.sent('operations/copyfile'), hasLength(1));
    expect(find.byType(SnackBar), findsNothing);
  }, variant: shellPlatform);

  testWidgets(
    'after a delete the next one is selected, also when the folder was '
    'listed again before the delete was done',
    (t) async {
      final shell = await pumpLinux(t, client: linuxFiles());
      await shell.click('coast.jpg');
      void gone(String name) =>
          shell.client.folders!['']!.removeWhere((f) => f['Name'] == name);
      final outcome = shell.container.read(folderOutcomeProvider.notifier);
      gone('coast.jpg');
      await shell.pane(0).refresh();
      await t.pumpAndSettle();
      expect(shell.selected, isEmpty);
      outcome.state = FolderOutcome.deleted(kDrive.fs, '');
      await t.pumpAndSettle();
      expect(shell.selected, {'dune.txt'});
      // What went by itself before is not what this delete is about.
      gone('dune.txt');
      await shell.pane(0).refresh();
      await t.pumpAndSettle();
      await shell.click('apple.txt');
      await shell.clickAt(
        t.getBottomRight(find.byType(LinuxFileArea)) - const Offset(300, 80),
      );
      outcome.state = FolderOutcome.deleted(kDrive.fs, '');
      await t.pumpAndSettle();
      expect(shell.selected, isEmpty);
    },
    variant: shellPlatform,
  );

  testWidgets('after a delete the next one is selected with folders open in '
      'place too', (t) async {
    final shell = await _opened(t);
    void gone(String folder, String name) =>
        shell.client.folders![folder]!.removeWhere((f) => f['Name'] == name);
    await shell.click('dune.txt');
    await _delete(shell, () => gone('', 'dune.txt'));
    expect(shell.selected, {'Trip'});
    await shell.click('Beach/apple.txt');
    await _delete(shell, () => gone('Beach', 'apple.txt'));
    expect(shell.selected, {'Beach/Deep'});
    // Of two folders, which are listed again one after the other.
    await shell.click('coast.jpg');
    await shell.click('Beach/Deep/shell.txt', hold: _K.controlLeft);
    await _delete(shell, () {
      gone('', 'coast.jpg');
      gone('Beach/Deep', 'shell.txt');
    });
    expect(shell.selected, {'Beach/sand.txt'});
    expect(shell.deleted, [
      'deletefile Beach/Deep/shell.txt',
      'deletefile Beach/apple.txt',
      'deletefile coast.jpg',
      'deletefile dune.txt',
    ]);
  }, variant: shellPlatform);

  testWidgets('what is deleted in a folder open in place is gone in the tab '
      'that shows this folder', (t) async {
    final shell = await _opened(t);
    shell.pane(0).newTab();
    await shell.pane(0).open(kDrive);
    await shell.pane(0).navigateTo('Beach');
    await t.pumpAndSettle();
    expect(shell.names, contains('Beach/sand.txt'));
    shell.pane(0).switchTab(0);
    await t.pumpAndSettle();
    await shell.click('Beach/sand.txt');
    await _delete(
      shell,
      () => shell.client.folders!['Beach']!.removeWhere(
        (f) => f['Name'] == 'sand.txt',
      ),
    );
    shell.pane(0).switchTab(1);
    await t.pumpAndSettle();
    expect(shell.names, isNot(contains('Beach/sand.txt')));
  }, variant: shellPlatform);

  testWidgets('a place that is opened under the pointer stays readable', (
    t,
  ) async {
    await pumpLinux(t, client: linuxFiles(), open: null);
    final row = find
        .ancestor(
          of: find.descendant(
            of: find.byType(LinuxSidebar),
            matching: find.text(kDrive.name),
          ),
          matching: find.byType(LinuxSidebarRow),
        )
        .first;
    final box = t.getRect(row);
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(box.center);
    await t.pumpAndSettle();
    await mouse.down(box.center);
    await mouse.up();
    await t.pumpAndSettle();
    expect(t.widget<LinuxSidebarRow>(row).open, isTrue);
    final color = await t.runAsync(() async {
      final image = await captureImage(t.element(find.byType(MaterialApp)));
      final bytes = (await image.toByteData())!;
      final x = box.right.toInt() - 30, y = box.center.dy.toInt();
      final at = (y * image.width + x) * 4;
      image.dispose();
      return bytes.getUint8(at);
    });
    expect(color, greaterThan(0xC0));
    await mouse.removePointer();
  }, variant: shellPlatform);

  testWidgets('a message covers neither the side bar nor the edges of a small '
      'window', (t) async {
    addTearDown(t.view.reset);
    t.view.devicePixelRatio = 1;
    await t.pumpWidget(
      MaterialApp(
        theme: linuxSpec.theme!(ThemeData(), DeviceForm.desktop),
        home: const Scaffold(),
      ),
    );
    for (final width in [1280.0, 360.0]) {
      t.view.physicalSize = Size(width, 600);
      await t.pump();
      showLinuxMessage(
        t.element(find.byType(Scaffold)),
        'It is already in this folder.',
      );
      await t.pumpAndSettle();
      final bar = t.getRect(
        find
            .descendant(
              of: find.byType(SnackBar),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(bar.left, greaterThan(width == 1280 ? 264 : 0));
      expect(bar.right, lessThan(width));
    }
  });

  testWidgets('the preview goes along with a new name, and not to another file '
      'that came in as this one went', (t) async {
    for (final (size, stays) in [(7, true), (8, false)]) {
      final shell = await pumpLinux(t, client: linuxFiles());
      final files = shell.client.folders!['']!;
      files.firstWhere((f) => f['Name'] == 'dune.txt')['Size'] = 7;
      await shell.pane(0).refresh();
      await t.pumpAndSettle();
      await shell.click('dune.txt');
      await shell.press(_K.space);
      expect(find.byType(LinuxPreview), findsOneWidget);
      files
        ..removeWhere((f) => f['Name'] == 'dune.txt')
        ..add({...linuxEntry('hill.txt'), 'Size': size});
      await shell.pane(0).refresh();
      await t.pumpAndSettle();
      expect(find.byType(LinuxPreview), stays ? findsOneWidget : findsNothing);
      expect(shell.selected, stays ? {'hill.txt'} : isEmpty);
      await t.pumpWidget(const SizedBox());
    }
  }, variant: shellPlatform);

  testWidgets('Escape in the files closes the transfers that opened by '
      'themselves, after a search', (t) async {
    final shell = await pumpLinux(t, client: linuxFiles());
    await shell.click('dune.txt');
    shell.container.read(transfersListProvider.notifier).state =
        TransfersShown.byItself;
    shell.pane(0).setFilter('dune');
    await t.pumpAndSettle();
    expect(find.byType(LinuxJobsBubble), findsOneWidget);
    await shell.press(_K.escape);
    expect(shell.state(0).filter, isEmpty);
    expect(find.byType(LinuxJobsBubble), findsOneWidget);
    await shell.press(_K.escape);
    expect(find.byType(LinuxJobsBubble), findsNothing);
    expect(shell.selected, {'dune.txt'});
  }, variant: shellPlatform);

  testWidgets('Ctrl that is let go of with the button still copies', (t) async {
    for (final late in [false, true]) {
      final shell = await _opened(
        t,
        client: linuxFiles()..features = {'Move': true},
      );
      final files = (await _drag(t, shell, 'dune.txt'))!;
      final watch = find.byType(KitDragWatch).last;
      final at = shell.at('Trip');
      await t.sendKeyDownEvent(_K.controlLeft);
      t.widget<KitDragWatch>(watch).onOver(files, at - t.getTopLeft(watch), at);
      await t.pump();
      expect(find.text('Copy to Trip'), findsOneWidget);
      // The system tells of the button after the key.
      await t.sendKeyUpEvent(_K.controlLeft);
      if (late) {
        await t.runAsync(() => Future<void>.delayed(dragKeyLinger * 1.5));
        await t.pump(dragKeyLinger * 1.5);
        expect(find.text('Move to Trip'), findsOneWidget);
      }
      t
          .widget<NativePaneDropRegion>(find.byType(NativePaneDropRegion).last)
          .onDrop!(files);
      await t.pumpAndSettle();
      expect(shell.client.sent('operations/movefile'), hasLength(late ? 1 : 0));
      expect(shell.client.sent('operations/copyfile'), hasLength(late ? 0 : 1));
      await t.pumpWidget(const SizedBox());
    }
  }, variant: shellPlatform);

  testWidgets(
    'the second click on a card is not about the file that came under '
    'it',
    (t) async {
      final shell = await pumpLinux(t, client: linuxManyFiles(40), open: null);
      final card = find.descendant(
        of: find.byType(LinuxPlacesPage),
        matching: find.text(kDrive.name),
      );
      final at = t.getCenter(card) + const Offset(0, 14);
      await t.tapAt(at, kind: PointerDeviceKind.mouse);
      await t.pump();
      await t.pump();
      await t.pump();
      expect(shell.state(0).remote, kDrive);
      expect(shell.names, isNotEmpty);
      await t.tapAt(at, kind: PointerDeviceKind.mouse);
      await t.pumpAndSettle();
      expect(shell.selected, isEmpty);
      final one = shell.names[3];
      await shell.click(one);
      expect(shell.selected, {one});
    },
    variant: shellPlatform,
  );
}

/// Deletes what is selected with the keyboard, for good.
Future<void> _delete(Shell shell, void Function() gone) async {
  await shell.press(_K.delete);
  gone();
  await shell.sayYes();
}

RcloneFile entry(String path, {bool dir = false}) =>
    RcloneFile.fromJson(linuxEntry(path, dir: dir));

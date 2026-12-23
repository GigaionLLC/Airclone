/// Pictures of the files in Linux Style, in `build/explorer_shots/`, to look at
/// beside the measured ones.
library;

import 'package:airclone/src/ui/linux/linux_file_area.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/linux_files_rig.dart';
import 'support/linux_rig.dart';
import 'support/shell_harness.dart';

typedef _K = LogicalKeyboardKey;

ShellClient _sample() {
  String ago(int days) =>
      DateTime.now().toUtc().subtract(Duration(days: days)).toIso8601String();
  return LinuxFilesClient()
    ..folders = {
      'Projects': [
        for (final (name, dir, size, days) in [
          ('Archive', true, -1, 0),
          (
            'A very long file name that has to be shortened or wrapped somewhere '
                'in the middle of it, as it is too long.txt',
            false,
            1,
            3,
          ),
          ('Backup.zip', false, 204, 0),
          ('Budget', true, -1, 0),
          ('Empty folder', true, -1, 14),
          ('Film.mp4', false, 24000000, 28),
          ('Letter.odt', false, 18400, 35),
          ('Notes.txt', false, 480, 0),
          ('Photo 1.jpg', false, 29100, 0),
          ('Photo 2.jpg', false, 27200, 1),
          ('Photo 3.jpg', false, 26400, 2),
          ('Plan.md', false, 7, 1),
          ('Report.pdf', false, 48100, 400),
          ('script.sh', false, 90, 0),
          ('Slides.pptx', false, 90000, 5),
          ('Song.mp3', false, 4000000, 6),
          ('Table.xlsx', false, 8000, 9),
          ('Website', true, -1, 0),
          ('.hidden', false, 3, 0),
        ])
          linuxEntry(
            'Projects/$name',
            dir: dir,
            size: size,
            modified: ago(days),
          ),
      ],
      'Projects/Budget': [
        linuxEntry('Projects/Budget/2025.csv', size: 1600),
        linuxEntry('Projects/Budget/2026.csv', size: 800),
      ],
      'Projects/Empty folder': [],
    };
}

void main() {
  for (final b in Brightness.values) {
    testWidgets('pictures, ${b.name}', (t) async {
      await loadLinuxFonts();
      final shell = await pumpLinux(
        t,
        client: _sample(),
        brightness: b,
        textScale: 1,
      );
      String at(String name) => 'Projects/$name';
      Future<void> shot(String name) => linuxShot(t, '${b.name}_$name');
      await shell.pane(0).navigateTo('Projects');
      await t.pumpAndSettle();
      await shell.press(_K.home);
      await shot('list');
      await shell.press(_K.f2);
      await shot('list_rename');
      await shell.press(_K.escape);
      await shell.options((o) => o.copyWith(foldersOpen: true));
      await shell.pane(0).expandNode(at('Budget'));
      await shell.pane(0).expandNode(at('Empty folder'));
      await t.pumpAndSettle();
      await shell.click(at('Budget'));
      await shot('tree');
      await shell.options((o) => o.copyWith(foldersOpen: false));

      await shell.grid();
      shell.pane(0).clearSelection();
      await t.pumpAndSettle();
      await shot('grid');
      await shell.click(
        shell.names.firstWhere((n) => n.contains('A very long')),
      );
      await shell.press(_K.arrowRight, ctrl: true);
      await shot('grid_selected');
      await shell.click(at('Photo 2.jpg'));
      await shell.press(_K.f2);
      await t.enterText(find.byType(TextField).last, 'Notes.txt');
      await t.pumpAndSettle();
      await shot('grid_rename');
      await shell.press(_K.escape);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await t.pumpAndSettle();
      await shot('grid_not_in_front');
      // Only the strips turn pale.
      expect(shell.look(at('Photo 2.jpg')).selected, isTrue);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      final box = await t.startGesture(
        t.getBottomRight(find.byType(LinuxFileArea)) - const Offset(300, 60),
        kind: PointerDeviceKind.mouse,
      );
      await box.moveBy(const Offset(-300, -250));
      await t.pumpAndSettle();
      await shot('grid_box');
      await box.up();
      await t.pumpAndSettle();
      await shell.press(_K.minus, ctrl: true);
      await shell.press(_K.minus, ctrl: true);
      await shot('grid_small');
      await shell.press(_K.digit0, ctrl: true);
      await shell.resize(const Size(1000, 700));
      await shot('grid_1000');
      await shell.press(_K.digit1, ctrl: true);
      await shell.resize(const Size(700, 700));
      await shot('list_700');
      await shell.resize(const Size(1280, 800));
      await shell.type(_K.keyP, 'p');
      await shell.type(_K.keyH, 'h');
      await shot('search');
      await shell.type(_K.keyQ, 'q');
      await t.enterText(find.byType(TextField).first, 'nothing like it');
      await t.pumpAndSettle();
      await shot('no_results');
      await shell.press(_K.escape);
      await shell.pane(0).navigateTo('Projects/Empty folder');
      await t.pumpAndSettle();
      await shot('empty');
      expect(t.takeException(), isNull);
    }, variant: shellPlatform);
  }
}

/// The files of the Linux Style layout, for the tests of its views.
library;

import 'package:airclone/src/state/linux_options.dart';
import 'package:airclone/src/ui/linux/linux_grid_tile.dart';
import 'package:airclone/src/ui/linux/linux_list_row.dart';
import 'package:airclone/src/ui/linux/linux_pill.dart';
import 'package:airclone_rc/airclone_rc.dart' show ObjectRef;
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'linux_rig.dart';
import 'shell_harness.dart';

Map<String, dynamic> linuxEntry(
  String path, {
  bool dir = false,
  int size = 1000,
  String? modified = '2026-03-04T05:06:00Z',
}) => {
  'Name': path.split('/').last,
  'Path': path,
  'IsDir': dir,
  'Size': dir ? -1 : size,
  'ModTime': ?modified,
};

/// Names a place for the bytes of a file, where nothing answers.
class LinuxFilesClient extends ShellClient {
  @override
  ObjectRef objectRef(String fs, String remote) =>
      ObjectRef('http://127.0.0.1:1/x', const {});
}

/// Folders between files, hidden ones, and the same name in two folders.
ShellClient linuxFiles() => LinuxFilesClient()
  ..folders = {
    '': [
      linuxEntry('apple.txt', size: 3000),
      linuxEntry('Beach', dir: true),
      linuxEntry('coast.jpg', size: 2000),
      linuxEntry('dune.txt'),
      linuxEntry('Trip', dir: true),
      linuxEntry('zebra.pdf', size: -1),
      linuxEntry('.profile'),
    ],
    'Beach': [
      linuxEntry('Beach/apple.txt'),
      linuxEntry('Beach/Deep', dir: true),
      linuxEntry('Beach/sand.txt'),
    ],
    'Beach/Deep': [linuxEntry('Beach/Deep/shell.txt')],
    'Trip': [],
  };

/// A folder `Projects` with one of each kind of file, as in the measured pictures.
ShellClient linuxSample() {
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

/// [n] files `file 0.txt`, `file 1.txt`...
ShellClient linuxManyFiles(int n) => LinuxFilesClient()
  ..folders = {
    '': [for (var i = 0; i < n; i++) linuxEntry('file $i.txt')],
  };

extension LinuxFilesRig on Shell {
  /// The item with the path [path], in either view.
  Finder item(String path) => find.byWidgetPredicate(
    (w) =>
        w is LinuxGridTile && w.row.path == path ||
        w is LinuxListRow && w.row.path == path,
  );

  LinuxItemLook look(String path) => switch (tester.widget(item(path))) {
    final LinuxGridTile w => w.look,
    final LinuxListRow w => w.look,
    _ => throw StateError(path),
  };

  /// The names on screen, in reading order.
  List<String> get names => [
    for (final e
        in find
            .byWidgetPredicate((w) => w is LinuxGridTile || w is LinuxListRow)
            .evaluate())
      switch (e.widget) {
        final LinuxGridTile w => w.row.path,
        final LinuxListRow w => w.row.path,
        _ => '',
      },
  ];

  Offset at(String path) =>
      tester.getTopLeft(item(path)) + const Offset(60, 12);

  Future<void> click(
    String path, {
    int buttons = kPrimaryButton,
    LogicalKeyboardKey? hold,
    int times = 1,
  }) => clickAt(at(path), buttons: buttons, hold: hold, times: times);

  Future<void> clickAt(
    Offset at, {
    int buttons = kPrimaryButton,
    LogicalKeyboardKey? hold,
    int times = 1,
  }) async {
    if (hold != null) await tester.sendKeyDownEvent(hold);
    for (var i = 0; i < times; i++) {
      await tester.tapAt(at, buttons: buttons, kind: PointerDeviceKind.mouse);
      await tester.pump(const Duration(milliseconds: 60));
    }
    if (hold != null) await tester.sendKeyUpEvent(hold);
    await tester.pumpAndSettle();
  }

  Set<String> get selected =>
      state(0).viewMode.byPath ? state(0).tree.selected : state(0).selected;

  Future<void> grid() async {
    await press(LogicalKeyboardKey.digit2, ctrl: true);
  }

  Future<void> options(LinuxOptions Function(LinuxOptions o) how) async {
    container.read(linuxOptionsProvider.notifier).change(how);
    await tester.pumpAndSettle();
  }

  Future<void> type(LogicalKeyboardKey key, String letter) async {
    await tester.sendKeyDownEvent(key, character: letter);
    await tester.sendKeyUpEvent(key);
    await tester.pumpAndSettle();
  }

  String? get pill {
    final text = find.descendant(
      of: find.byType(LinuxPill),
      matching: find.byType(Text),
    );
    return text.evaluate().isEmpty ? null : tester.widget<Text>(text).data;
  }

  /// Everything that would have deleted, as `method path`.
  List<String> get deleted => [
    for (final (m, p) in client.calls)
      if (const {
        'operations/deletefile',
        'operations/purge',
        'operations/delete',
      }.contains(m))
        '${m.split('/').last} ${p['remote']}',
  ]..sort();

  Future<void> sayYes() async {
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete').last);
    await tester.pumpAndSettle();
  }
}

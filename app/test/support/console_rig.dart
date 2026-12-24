/// The whole app with an engine whose console works, for the console below the
/// files. No command is ever run: what would be is recorded.
library;

import 'dart:async';

import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/state/remotes_provider.dart';
import 'package:airclone/src/ui/console_pane.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'shell_harness.dart';

const kPhotos = Remote(
  name: 'photos-cloud',
  type: 'drive',
  fs: 'photos-cloud:',
);

Map<String, dynamic> _entry(String path, {bool dir = false, int size = 0}) => {
  'Name': path.split('/').last,
  'Path': path,
  'IsDir': dir,
  'Size': dir ? -1 : size,
  'ModTime': '2026-08-14T10:20:00Z',
};

final photoFolders = {
  '': [_entry('Trips', dir: true), _entry('Family', dir: true)],
  'Family': [_entry('Family/garden.jpg', size: 2100000)],
  'Trips': [_entry('Trips/2025', dir: true), _entry('Trips/2026', dir: true)],
  'Trips/2025': [_entry('Trips/2025/snow.jpg', size: 2900000)],
  'Trips/2026': [
    _entry('Trips/2026/Coast', dir: true),
    _entry('Trips/2026/Mountains', dir: true),
    _entry('Trips/2026/harbor.jpg', size: 2470000),
    _entry('Trips/2026/lake.jpg', size: 3210000),
    _entry('Trips/2026/old town.jpg', size: 2840000),
    _entry('Trips/2026/plan.txt', size: 1840),
  ],
  'Trips/2026/Coast': [_entry('Trips/2026/Coast/dune.jpg', size: 1990000)],
  'Trips/2026/Mountains': <Map<String, dynamic>>[],
};

/// Counts as the engine that is a program of its own, which runs every command.
class ConsoleClient extends ShellClient implements HttpRcloneClient {
  ConsoleClient() {
    folders = photoFolders;
  }

  /// Each command with its arguments, without the config that is added.
  final commands = <List<String>>[];

  /// What the next command prints.
  List<String> prints = const ['one line'];

  /// Set to keep a command running.
  bool stays = false;
  int stopped = 0;

  @override
  Future<String?> engineConfigPath() async => null;

  @override
  Future<Stream<String>> commandStream(
    String command,
    List<String> args,
  ) async {
    commands.add([command, ...args]);
    if (!stays) return Stream.fromIterable(prints);
    final c = StreamController<String>(onCancel: () => stopped++);
    prints.forEach(c.add);
    return c.stream;
  }
}

/// Without the poll of the real one, which would never let a test settle.
class _Jobs extends JobsController {
  @override
  List<Job> build() => const [];
}

/// [pumpShell] in [look] (a layout's name), at `photos-cloud:Trips/2026`.
Future<Shell> pumpConsole(
  WidgetTester t,
  String look, {
  ShellClient? client,
  Size size = const Size(1280, 800),
  bool dual = false,
  double textScale = 0.5,
  Brightness brightness = Brightness.light,
  TextDirection direction = TextDirection.ltr,
  String path = 'Trips/2026',
  Map<String, Object> prefs = const {},
  List<Override> overrides = const [],
}) async {
  final shell = await pumpShell(
    t,
    client: client ?? ConsoleClient(),
    size: size,
    dual: dual,
    textScale: textScale,
    brightness: brightness,
    direction: direction,
    open: kPhotos,
    prefs: {
      'show_experimental_layouts': true,
      'mac_enter_hint_seen': true,
      'layout_desktop': look,
      ...prefs,
    },
    overrides: [
      jobsControllerProvider.overrideWith(_Jobs.new),
      remotesProvider.overrideWith((_) => const [kBox, kPhotos, kDrive]),
      ...overrides,
    ],
  );
  await shell.pane(0).navigateTo(path);
  await t.pumpAndSettle();
  return shell;
}

/// By its name and not by a widget of one look: what a pointer or a screen
/// reader finds.
Finder get consoleButton => find.byWidgetPredicate(
  (w) =>
      w is Tooltip &&
      RegExp(
        r'^Console( \(.*\))?(\n.*)?$',
      ).hasMatch(w.message ?? w.richMessage?.toPlainText() ?? ''),
  description: 'the Console button',
);

/// The input of the console in pane [pane], or of the only one.
Finder consoleInput([int? pane]) => find.descendant(
  of: find.byWidgetPredicate(
    (w) => w is ConsolePane && (pane == null || w.pane == pane),
  ),
  matching: find.byType(TextField),
);

extension ConsoleRig on Shell {
  Future<void> keys(
    LogicalKeyboardKey key, {
    bool ctrl = false,
    bool shift = false,
  }) async {
    if (ctrl) await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(key);
    if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    if (ctrl) await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pumpAndSettle();
  }

  bool typing([int? pane]) =>
      tester.widget<TextField>(consoleInput(pane)).focusNode!.hasFocus;

  /// Types [line] and presses Enter.
  Future<void> enter(String line, {int? pane}) async {
    await tester.enterText(consoleInput(pane), line);
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    // A command that stays has a turning circle, which never settles.
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }
}

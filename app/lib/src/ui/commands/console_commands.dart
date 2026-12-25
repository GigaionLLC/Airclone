import 'package:airclone_rc/airclone_rc.dart'
    show HttpRcloneClient, RcloneClient;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../../state/console/console_controller.dart';
import '../../state/engine_controller.dart';
import 'command.dart';

/// The id of a console that is to take the keyboard, once: set when it is opened
/// below the files. One that only comes back with its tab leaves it to them.
final consoleFocusProvider = StateProvider<String?>((_) => null);

/// Whether the engine in use runs only a part of the commands, as the one built
/// into the app for iPhone, iPad and the Mac App Store does. False while there
/// is no engine yet.
bool consoleIsPartial(RcloneClient? client) =>
    client != null && client is! HttpRcloneClient;

/// Opens the console below the files of the pane, or puts it away. What runs in
/// it goes on, and it says so: nothing else on the screen would.
void toggleConsole(CommandScope s) {
  final BrowserState before = s.ref.read(paneProvider(s.pane));
  if (before.activeIsConsole) return;
  s.controller.toggleConsole();
  final id = s.ref.read(paneProvider(s.pane)).consolePanel;
  if (id != null) {
    s.ref.read(activePaneProvider.notifier).state = s.pane;
    s.ref.read(consoleFocusProvider.notifier).state = id;
    return;
  }
  if (!consoleRuns(s)) return;
  ScaffoldMessenger.maybeOf(s.context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      const SnackBar(
        content: Text('A command is still running in the console.'),
      ),
    );
}

/// Whether the console below the files is at work, in sight or not.
bool consoleRuns(CommandScope s) {
  final id = s.ref.read(paneProvider(s.pane)).anyConsolePanel;
  return id != null && s.ref.read(consoleControllerProvider(id)).running;
}

/// What the tooltip of the button says besides its name.
String? consoleDetail(CommandScope s) => consoleRuns(s)
    ? 'A command is running'
    : consoleIsPartial(s.ref.read(engineControllerProvider).client)
    ? 'This version of Airclone runs only a part of the commands'
    : null;

/// Rebuilds what shows [consoleDetail].
void watchConsoles(WidgetRef ref) {
  for (final pane in const [0, 1]) {
    final id = ref.watch(paneProvider(pane).select((s) => s.anyConsolePanel));
    if (id == null) continue;
    ref.watch(consoleControllerProvider(id).select((c) => c.running));
  }
  ref.watch(engineControllerProvider.select((e) => consoleIsPartial(e.client)));
}

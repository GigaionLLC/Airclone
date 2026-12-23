/// The whole app in the macOS Style layout, for the tests of its parts.
library;

import 'dart:io';

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/commands/entry_target.dart';
import 'package:airclone/src/ui/home_screen.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'explorer_shot.dart';
import 'shell_harness.dart';

/// [pumpShell], arranged as macOS Style. [client] answers from memory: another
/// tree with `ShellClient()..folders = {...}`, or a slow or failing one of your
/// own. At a [textScale] of 0.5 texts are about as wide as real ones.
Future<Shell> pumpMac(
  WidgetTester t, {
  Size size = const Size(1280, 800),
  Brightness brightness = Brightness.light,
  Remote? open = kDrive,
  double textScale = 0.5,
  bool dual = false,
  ShellClient? client,
  Map<String, Object> prefs = const {},
  List<Override> overrides = const [],
}) async {
  final shell = await pumpShell(
    t,
    skin: Skin.macos,
    size: size,
    brightness: brightness,
    open: open,
    textScale: textScale,
    dual: dual,
    client: client,
    prefs: {
      'show_experimental_layouts': true,
      // It would stand above the files in every test.
      'mac_enter_hint_seen': true,
      ...prefs,
    },
    overrides: overrides,
  );
  await shell.use(AppLayout.mac);
  return shell;
}

extension MacRig on Shell {
  Future<void> use(AppLayout layout) async {
    await container
        .read(savedLayoutsProvider.notifier)
        .set(DeviceForm.desktop, layout);
    await tester.pumpAndSettle();
  }

  /// What a command would act on now.
  CommandScope scope({
    int? pane,
    EntryLoc? clicked,
    CommandPlace? place,
    int? clickedTab,
    bool background = false,
  }) {
    final home = tester.element(find.byType(HomeScreen));
    return CommandScope(
      home,
      home as WidgetRef,
      pane: pane,
      clicked: clicked,
      place: place,
      clickedTab: clickedTab,
      background: background,
    );
  }

  Future<void> press(
    LogicalKeyboardKey key, {
    bool ctrl = false,
    bool shift = false,
    bool alt = false,
  }) async {
    final held = [
      if (ctrl) LogicalKeyboardKey.controlLeft,
      if (shift) LogicalKeyboardKey.shiftLeft,
      if (alt) LogicalKeyboardKey.altLeft,
    ];
    for (final k in held) {
      await tester.sendKeyDownEvent(k);
    }
    await tester.sendKeyEvent(key);
    for (final k in held.reversed) {
      await tester.sendKeyUpEvent(k);
    }
    await tester.pumpAndSettle();
  }
}

/// A picture of the window in `build/explorer_shots/mac_[name].png`, to look at.
/// Pump at a `textScale` of 1 for it, after [loadMacFonts].
Future<void> macShot(WidgetTester t, String name) =>
    explorerShot(t, 'mac_$name', whole: true);

/// Real letters, on a Windows machine. Before the first pump.
Future<void> loadMacFonts() async {
  await loadExplorerFonts();
  final text = File(r'C:\Windows\Fonts\segoeui.ttf');
  if (!text.existsSync()) return;
  final bytes = ByteData.sublistView(text.readAsBytesSync());
  await (FontLoader('SF Pro Text')..addFont(Future.value(bytes))).load();
}

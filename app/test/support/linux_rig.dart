/// The whole app in the Linux Style layout, for the tests of its parts.
library;

import 'dart:io';

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/disk_identity.dart';
import 'package:airclone/src/ui/commands/app_commands.dart';
import 'package:airclone/src/ui/commands/entry_target.dart';
import 'package:airclone/src/ui/home_screen.dart';
import 'package:airclone/src/ui/linux/linux_style.dart';
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'explorer_shot.dart';
import 'shell_harness.dart';

/// [pumpShell], arranged as Linux Style. [client] answers from memory: another
/// tree with `ShellClient()..folders = {...}`, or a slow or failing one of your
/// own. At a [textScale] of 0.5 texts are about as wide as real ones.
Future<Shell> pumpLinux(
  WidgetTester t, {
  Size size = const Size(1280, 800),
  DeviceForm device = DeviceForm.desktop,
  Brightness brightness = Brightness.light,
  Remote? open = kDrive,
  double textScale = 0.5,
  TextDirection direction = TextDirection.ltr,
  bool dual = false,
  ShellClient? client,
  Map<String, Object> prefs = const {},
  List<Override> overrides = const [],
}) async {
  // It starts as Airclone, which is not made for the smallest of them.
  final small = size.width < 683;
  final shell = await pumpShell(
    t,
    skin: Skin.gnome,
    size: small ? const Size(800, 800) : size,
    brightness: brightness,
    open: open,
    textScale: textScale,
    direction: direction,
    dual: dual,
    client: client,
    prefs: {'show_experimental_layouts': true, ...prefs},
    overrides: [
      if (device != DeviceForm.desktop)
        deviceFormProvider.overrideWith(() => _Device(device)),
      // The real disk does not answer while the clock of a test stands still.
      linkCheckProvider.overrideWithValue((_) async => false),
      ...overrides,
    ],
  );
  await shell.use(AppLayout.linux);
  if (small) await shell.resize(size);
  return shell;
}

class _Device extends DeviceFormController {
  _Device(this.form);
  final DeviceForm form;
  @override
  DeviceForm build() => form;
}

extension LinuxRig on Shell {
  Future<void> use(AppLayout layout) async {
    await container
        .read(savedLayoutsProvider.notifier)
        .set(container.read(deviceFormProvider), layout);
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

/// A picture of the window in `build/explorer_shots/linux_[name].png`, to look
/// at. Pump at a `textScale` of 1 for it, after [loadLinuxFonts].
Future<void> linuxShot(WidgetTester t, String name) =>
    explorerShot(t, 'linux_$name', whole: true);

/// Real letters, on a Windows machine. Before the first pump.
Future<void> loadLinuxFonts() async {
  await loadExplorerFonts();
  for (final family in {'Adwaita Sans', ...LinuxStyle.fonts}) {
    final loader = FontLoader(family);
    var any = false;
    for (final file in const ['segoeui.ttf', 'segoeuib.ttf']) {
      final f = File('C:\\Windows\\Fonts\\$file');
      if (!f.existsSync()) continue;
      any = true;
      final bytes = ByteData.sublistView(f.readAsBytesSync());
      loader.addFont(Future.value(bytes));
    }
    if (any) await loader.load();
  }
}

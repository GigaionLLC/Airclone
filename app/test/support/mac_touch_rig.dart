/// The macOS Style layout on phones and tablets, for the tests of its forms.
library;

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/bookmarks_controller.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/ui/mac/mac_touch_select.dart';
import 'package:airclone/src/ui/pane_drag.dart' show joinPath;
import 'package:airclone/src/ui/theme/tokens.dart';
import 'package:airclone/src/ui/touch.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'package:shared_preferences/shared_preferences.dart';

import 'mac_files.dart';
import 'shell_harness.dart';

const kPhone = Size(360, 800);
const kPhoneLow = Size(800, 360);
const kPhoneTall = Size(412, 915);
const kTablet = Size(768, 1024);
const kTabletLow = Size(1024, 768);

/// A phone, a tablet or a television in a test, which runs on a desktop.
class FakeDevice extends DeviceFormController {
  FakeDevice(this.form);
  final DeviceForm form;

  @override
  DeviceForm build() => form;

  void turnInto(DeviceForm to) => state = to;
}

/// The whole app in the macOS Style layout on [form]. Without one it is a phone
/// or a tablet, by [size].
Future<Shell> pumpMacTouch(
  WidgetTester t, {
  Size size = kPhone,
  DeviceForm? form,
  Brightness brightness = Brightness.light,
  Remote? open = kDrive,
  double textScale = 0.5,
  bool dual = false,
  TextDirection direction = TextDirection.ltr,
  ShellClient? client,
  Map<String, Object> prefs = const {},
  List<Override> overrides = const [],
}) async {
  form ??= size.shortestSide < kTabletShortestSide
      ? DeviceForm.phone
      : DeviceForm.tablet;
  // As on a real one: the app drags files by itself.
  debugDragsInApp = form != DeviceForm.desktop && form != DeviceForm.web;
  addTearDown(() => debugDragsInApp = null);
  final all = <String, Object>{
    'show_experimental_layouts': true,
    'mac_enter_hint_seen': true,
    for (final f in DeviceForm.values) 'layout_${f.name}': 'mac',
    ...prefs,
  };
  // Read before the first frame, as the app does.
  SharedPreferences.setMockInitialValues(all);
  final loaded = await loadLayoutPreferences();
  return pumpShell(
    t,
    skin: Skin.macos,
    size: size,
    brightness: brightness,
    open: open,
    textScale: textScale,
    dual: dual,
    direction: direction,
    client: client ?? FilesClient(),
    prefs: all,
    overrides: [
      layoutPreferencesProvider.overrideWithValue(loaded),
      deviceFormProvider.overrideWith(() => FakeDevice(form!)),
      ...overrides,
    ],
  );
}

extension MacTouchRig on Shell {
  bool get picks => macPicks(
    state(container.read(activePaneProvider)),
    container.read(macSelectingProvider(0)),
  );

  /// A finger that goes down on the item called [name], and stays there.
  Future<TestGesture> fingerOn(String name) =>
      tester.startGesture(tester.getCenter(rowOf(name)));

  Future<void> tapFile(String name) async {
    await (await fingerOn(name)).up();
    await tester.pumpAndSettle();
  }

  Future<void> hold(String name) async {
    final finger = await fingerOn(name);
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    await finger.up();
    await tester.pumpAndSettle();
  }

  /// What was asked to go, with its remote.
  List<String> get gone => [
    for (final (m, p) in client.calls)
      if (m == 'operations/deletefile' || m == 'operations/purge')
        '${p['fs']}${p['remote']}',
  ];
}

extension MacSelectRig on Shell {
  /// The paths that are selected.
  Set<String> get pickedPaths {
    final s = state(0);
    if (s.search.inSubfolders) return {?s.search.selectedPath};
    return s.viewMode.byPath
        ? s.tree.selected
        : {for (final n in s.selected) joinPath(s.path, n)};
  }

  Future<void> tapSelect() async {
    container.read(macSelectingProvider(0).notifier).start();
    await tester.pumpAndSettle();
  }

  void stopSelect() => container.read(macSelectingProvider(0).notifier).end();

  void pinFolder() => container
      .read(bookmarksProvider.notifier)
      .add(
        const Bookmark(
          name: 'box',
          type: 'dropbox',
          fs: 'box:',
          path: 'Pinned',
        ),
      );
}

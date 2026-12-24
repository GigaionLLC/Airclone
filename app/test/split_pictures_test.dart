/// Split in each look: one side and two, light and dark, in every size of
/// window. Nothing may be cut off.
///
/// With `--dart-define=SPLIT_SHOTS=<folder>` it leaves a picture of each in that
/// folder, which has to be outside of the repository.
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/linux_rig.dart' show loadLinuxFonts;
import 'support/mac_rig.dart' show loadMacFonts;
import 'support/shell_harness.dart';
import 'support/split_rig.dart';
import 'support/tv_remote.dart';

const _folder = String.fromEnvironment('SPLIT_SHOTS');
const _wanted = _folder != '';

const _looks = {
  'airclone': 'airclone-style',
  'explorer': 'windows-style',
  'mac': 'macos-style',
  'linux': 'linux-style',
};

const _windows = [
  ('wide', DeviceForm.desktop, Size(1280, 800)),
  ('medium', DeviceForm.desktop, Size(800, 600)),
  ('narrow', DeviceForm.desktop, Size(420, 760)),
  ('phone', DeviceForm.phone, Size(360, 800)),
  ('phone-on-side', DeviceForm.phone, Size(800, 360)),
  ('tablet', DeviceForm.tablet, Size(768, 1024)),
  ('tablet-on-side', DeviceForm.tablet, Size(1024, 768)),
];

Future<void> _fonts() async {
  await loadLinuxFonts();
  await loadMacFonts();
  final mono = File(r'C:\Windows\Fonts\consola.ttf');
  if (!mono.existsSync()) return;
  final bytes = ByteData.sublistView(mono.readAsBytesSync());
  await (FontLoader('monospace')..addFont(Future.value(bytes))).load();
}

Future<void> _shot(WidgetTester t, String name) async {
  expect(t.takeException(), isNull, reason: name);
  if (!_wanted) return;
  final view = t.binding.renderViews.first;
  await t.runAsync(() async {
    final image = await (view.debugLayer! as OffsetLayer).toImage(
      Offset.zero & view.size,
    );
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    File('$_folder/$name.png')
      ..createSync(recursive: true)
      ..writeAsBytesSync(png!.buffer.asUint8List());
  });
}

void main() {
  if (_wanted) setUpAll(_fonts);
  // Text as wide as real text is, see [pumpShell].
  const text = _wanted ? 1.0 : 0.5;

  for (final MapEntry(key: look, value: name) in _looks.entries) {
    for (final (window, device, size) in _windows) {
      for (final b in Brightness.values) {
        // One size is enough to see the colors.
        if (b == Brightness.dark && window != 'wide' && window != 'phone') {
          continue;
        }
        testWidgets('$name, $window, ${b.name}', (t) async {
          debugDisableShadows = !_wanted;
          try {
            final shell = await pumpSplit(
              t,
              look,
              device: device,
              size: size,
              brightness: b,
              textScale: text,
            );
            final id = '$name-$window-${b.name}';
            await _shot(t, '$id-1-one');
            expect(splitButton, findsWidgets);
            await t.tap(splitButton.hitTestable().first);
            await t.pumpAndSettle();
            await _shot(t, '$id-2-new-side');
            await shell.pane(1).open(kDrive);
            await shell.pane(1).navigateTo('Trips');
            await t.pumpAndSettle();
            await _shot(t, '$id-3-two');
          } finally {
            debugDisableShadows = true;
          }
        }, variant: shellPlatform);
      }
    }
  }
  for (final MapEntry(key: look, value: name) in _looks.entries) {
    for (final b in Brightness.values) {
      testWidgets('$name, tv, ${b.name}', (t) async {
        debugDisableShadows = !_wanted;
        try {
          final r = await TvRemote.start(
            t,
            layout: AppLayout.values.byName(look),
            brightness: b,
          );
          final id = '$name-tv-${b.name}';
          final work = r.container.read(paneProvider(0).notifier);
          await work.goTo(kDrive, '');
          await r.settle();
          await _shot(t, '$id-1-one');
          await _pressSplit(r);
          await _shot(t, '$id-2-new-side');
          final other = r.container.read(paneProvider(1).notifier);
          await other.goTo(kDrive, 'Films');
          await r.settle();
          await _shot(t, '$id-3-two');
          await endTv(t);
        } finally {
          debugDisableShadows = true;
        }
      }, variant: tvPlatform);
    }
  }
}

/// With the arrows and OK where the ring can go, else as a finger would.
Future<void> _pressSplit(TvRemote r) async {
  if (splitButton.evaluate().isNotEmpty) {
    await r.t.tap(splitButton.first);
    return r.settle();
  }
  await r.goTo('Split');
  await r.ok();
}

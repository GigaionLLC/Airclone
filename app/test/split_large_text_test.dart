/// Two sides with text one and a half times and twice as large, with the height
/// it really has. The letters of the tests are as wide as they are high, so
/// this needs real ones, which are there on Windows.
///
/// With `--dart-define=SPLIT_SHOTS=<folder>` it leaves pictures there.
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:airclone/src/state/device_form.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/linux_rig.dart' show loadLinuxFonts;
import 'support/mac_rig.dart' show loadMacFonts;
import 'support/shell_harness.dart';
import 'support/split_rig.dart';

const _folder = String.fromEnvironment('SPLIT_SHOTS');
final _letters = File(r'C:\Windows\Fonts\segoeui.ttf').existsSync();

Future<void> _shot(WidgetTester t, String name) async {
  expect(t.takeException(), isNull, reason: name);
  if (_folder == '') return;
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
  setUpAll(() async {
    await loadLinuxFonts();
    await loadMacFonts();
  });

  for (final look in const ['airclone', 'explorer', 'mac', 'linux']) {
    for (final scale in const [1.5, 2.0]) {
      for (final (device, size) in const [
        (DeviceForm.phone, Size(360, 800)),
        (DeviceForm.tablet, Size(768, 1024)),
        (DeviceForm.desktop, Size(1280, 800)),
        (DeviceForm.desktop, Size(800, 600)),
      ]) {
        final percent = (scale * 100).round();
        final name =
            'text-$percent-$look-${size.width.round()}x${size.height.round()}';
        testWidgets(name, skip: !_letters, (t) async {
          final shell = await pumpSplit(
            t,
            look,
            device: device,
            size: size,
            textScale: scale,
          );
          await _shot(t, '$name-1-one');
          await t.tap(splitButton.hitTestable().first);
          await t.pumpAndSettle();
          await _shot(t, '$name-2-new-side');
          await shell.pane(1).open(kDrive);
          await shell.pane(1).navigateTo('Trips');
          await t.pumpAndSettle();
          await _shot(t, '$name-3-two');
        }, variant: shellPlatform);
      }
    }
  }
}

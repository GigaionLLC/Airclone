/// Pictures of "Choose how Airclone looks", to look at while working on it.
/// Written to `build/look_shots/` only when asked for:
/// `flutter test --dart-define=LOOK_SHOTS=true test/look_intro_shots_test.dart`
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:airclone/src/state/android_native.dart';
import 'package:airclone/src/state/app_layout.dart';
import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/look_intro.dart';
import 'package:airclone/src/ui/look_intro.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/explorer_shot.dart';
import 'support/shell_harness.dart';

const _wanted = bool.fromEnvironment('LOOK_SHOTS');

class _Form extends DeviceFormController {
  _Form(this.form);
  final DeviceForm form;
  @override
  DeviceForm build() => form;
}

/// What is known about Explorer on this device.
enum _Explorer { confirmed, experimental, hidden }

void main() {
  tearDown(() => androidIsTelevision = false);

  for (final (name, form, size, scale) in const [
    ('desktop', DeviceForm.desktop, Size(1280, 800), 1.0),
    ('small', DeviceForm.desktop, Size(420, 400), 1.0),
    ('phone', DeviceForm.phone, Size(360, 800), 1.0),
    ('tablet', DeviceForm.tablet, Size(1024, 768), 1.0),
    ('tv', DeviceForm.tv, Size(960, 540), 1.0),
    ('phone_200', DeviceForm.phone, Size(360, 800), 2.0),
    ('desktop_200', DeviceForm.desktop, Size(1280, 800), 2.0),
  ]) {
    for (final isNew in const [true, false]) {
      for (final dark in const [false, true]) {
        for (final explorer in _Explorer.values) {
          final file =
              '${name}_${explorer.name}_${isNew ? 'new' : 'existing'}_'
              '${dark ? 'dark' : 'light'}';
          testWidgets(
            file,
            (t) async {
              await loadExplorerFonts();
              debugDisableShadows = false;
              t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
                const MethodChannel('airclone/window'),
                (_) async => null,
              );
              androidIsTelevision = form == DeviceForm.tv;
              t.platformDispatcher.platformBrightnessTestValue = dark
                  ? Brightness.dark
                  : Brightness.light;
              addTearDown(
                t.platformDispatcher.clearPlatformBrightnessTestValue,
              );
              await pumpApp(
                t,
                size: size,
                textScale: scale,
                prefs: {
                  if (explorer != _Explorer.hidden)
                    'show_experimental_layouts': true,
                },
                overrides: [
                  lookStartProvider.overrideWithValue(
                    LookStart(isNew: isNew, seen: 0),
                  ),
                  lookSystemProvider.overrideWithValue(
                    form == DeviceForm.desktop
                        ? LookSystem.windows
                        : LookSystem.android,
                  ),
                  deviceFormProvider.overrideWith(() => _Form(form)),
                  lookStatusProvider.overrideWithValue(
                    (layout, _) =>
                        layout == AppLayout.airclone ||
                            explorer == _Explorer.confirmed
                        ? LayoutStatus.confirmed
                        : explorer == _Explorer.experimental
                        ? LayoutStatus.experimental
                        : LayoutStatus.unsupported,
                  ),
                ],
              );
              await t.pumpAndSettle();
              expect(find.byType(LookIntroPage), findsOneWidget);
              // Shells squeezed to these sizes are not what this is about.
              t.takeException();
              await t.runAsync(() async {
                final view = t.binding.renderViews.first;
                final layer = view.debugLayer! as OffsetLayer;
                final image = await layer.toImage(Offset.zero & size);
                final png = await image.toByteData(
                  format: ui.ImageByteFormat.png,
                );
                image.dispose();
                File('build/look_shots/$file.png')
                  ..createSync(recursive: true)
                  ..writeAsBytesSync(png!.buffer.asUint8List());
              });
              debugDisableShadows = true;
            },
            variant: shellPlatform,
            skip: !_wanted,
          );
        }
      }
    }
  }
}

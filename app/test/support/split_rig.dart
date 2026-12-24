/// The whole app in any layout and on any device, for the Split button.
library;

import 'package:airclone/src/state/device_form.dart';
import 'package:airclone/src/state/shell_layout.dart';
import 'package:airclone/src/ui/commands/split_commands.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'console_rig.dart';
import 'shell_harness.dart';

class FixedDevice extends DeviceFormController {
  FixedDevice(this._form);
  final DeviceForm _form;
  @override
  DeviceForm build() => _form;
}

/// [pumpConsole] on a [device], in a [look] by the name of its layout.
Future<Shell> pumpSplit(
  WidgetTester t,
  String look, {
  DeviceForm device = DeviceForm.desktop,
  Size size = const Size(1280, 800),
  double textScale = 0.5,
  Brightness brightness = Brightness.light,
  TextDirection direction = TextDirection.ltr,
  String path = 'Trips/2026',
  Map<String, Object> prefs = const {},
  List<Override> overrides = const [],
}) => pumpConsole(
  t,
  look,
  size: size,
  textScale: textScale,
  brightness: brightness,
  direction: direction,
  path: path,
  prefs: {'layout_${device.name}': look, ...prefs},
  overrides: [
    deviceFormProvider.overrideWith(() => FixedDevice(device)),
    // In a low window the list of transfers leaves nothing for the files.
    if (size.height < 480) jobsDockExpandedProvider.overrideWith((_) => false),
    ...overrides,
  ],
);

/// By what it says and not by a widget of one look. Where there is none with
/// that name in sight, nothing is found.
Finder get splitButton => find.byWidgetPredicate(
  (w) =>
      w is Tooltip &&
      RegExp(
        r'^(Split|Close the split)(: show two folders at once)?( \(.*\))?(\n.*)?$',
      ).hasMatch(w.message ?? ''),
  description: 'the Split button',
);

Finder closeSide(int pane) => find.byKey(ValueKey('close side $pane'));
final chooseForSide = find.textContaining(kChooseForSide);

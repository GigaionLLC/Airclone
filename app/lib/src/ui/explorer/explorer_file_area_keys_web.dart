import 'package:flutter/services.dart';

({bool ctrl, bool shift}) dragModifiers() => (
  ctrl: HardwareKeyboard.instance.isControlPressed,
  shift: HardwareKeyboard.instance.isShiftPressed,
);

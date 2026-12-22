import 'dart:ffi';
import 'dart:io';

import 'package:flutter/services.dart';

import 'drag_keys_held.dart';

typedef _KeyStateC = Int16 Function(Int32 key);
typedef _KeyState = int Function(int key);

final _KeyState? _windowsKeyState = () {
  if (!Platform.isWindows || Platform.environment.containsKey('FLUTTER_TEST')) {
    return null;
  }
  try {
    return DynamicLibrary.open(
      'user32.dll',
    ).lookupFunction<_KeyStateC, _KeyState>('GetAsyncKeyState');
  } catch (_) {
    return null;
  }
}();

/// Windows runs a drag in a loop of its own that keeps the key messages, so
/// there Flutter only knows what was down when the drag began.
({bool ctrl, bool shift}) dragModifiers() {
  final state = _windowsKeyState;
  if (state == null) return heldForDrag(HardwareKeyboard.instance);
  const vkShift = 0x10;
  const vkControl = 0x11;
  return (ctrl: state(vkControl) < 0, shift: state(vkShift) < 0);
}

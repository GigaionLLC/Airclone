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

/// What GTK knows of the keys, or null where there is none. Dart runs on the
/// thread of GTK, which it has to be asked on.
final int Function()? _gtkKeyState = () {
  if (!Platform.isLinux || Platform.environment.containsKey('FLUTTER_TEST')) {
    return null;
  }
  try {
    final gdk = DynamicLibrary.open('libgdk-3.so.0');
    final display = gdk
        .lookupFunction<Pointer<Void> Function(), Pointer<Void> Function()>(
          'gdk_display_get_default',
        )();
    if (display == nullptr) return null;
    final keymap = gdk
        .lookupFunction<
          Pointer<Void> Function(Pointer<Void>),
          Pointer<Void> Function(Pointer<Void>)
        >('gdk_keymap_get_for_display')(display);
    final state = gdk
        .lookupFunction<
          Uint32 Function(Pointer<Void>),
          int Function(Pointer<Void>)
        >('gdk_keymap_get_modifier_state');
    return () => state(keymap);
  } catch (_) {
    return null;
  }
}();

/// Windows runs a drag in a loop of its own that keeps the key messages, and GTK
/// keeps them for itself, so there Flutter only knows what was down when the drag
/// began.
({bool ctrl, bool shift}) dragModifiers() {
  if (_gtkKeyState?.call() case final held?) {
    return (ctrl: held & 4 != 0, shift: held & 1 != 0);
  }
  final state = _windowsKeyState;
  if (state == null) return heldForDrag(HardwareKeyboard.instance);
  const vkShift = 0x10;
  const vkControl = 0x11;
  return (ctrl: state(vkControl) < 0, shift: state(vkShift) < 0);
}

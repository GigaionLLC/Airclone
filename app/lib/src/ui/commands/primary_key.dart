/// The main modifier of the keyboard, and a key written with it.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../state/host_platform.dart';

/// Whether the keyboard has Command where others have Ctrl: macOS, iOS and a
/// browser on either.
bool get isAppleKeys => switch (defaultTargetPlatform) {
  TargetPlatform.macOS || TargetPlatform.iOS => true,
  _ => false,
};

/// Whether the main modifier is held: Command on [isAppleKeys], otherwise Ctrl.
bool primaryPressed() => isAppleKeys
    ? HardwareKeyboard.instance.isMetaPressed
    : HardwareKeyboard.instance.isControlPressed;

/// [primaryPressed], or Ctrl itself: for a layout that keeps Ctrl working beside
/// Command.
bool primaryOrCtrlPressed() =>
    primaryPressed() || HardwareKeyboard.instance.isControlPressed;

/// What the main modifier is called.
String get primaryName => isAppleKeys ? 'Cmd' : 'Ctrl';

/// Which keyboards a [CommandKey] is for.
enum KeyboardKind { any, apple, other }

/// A key that runs a command. [primary] is Command or Ctrl, see [isAppleKeys];
/// [control] is the Ctrl key itself on every system.
@immutable
class CommandKey {
  const CommandKey(
    this.trigger, {
    this.primary = false,
    this.control = false,
    this.alt = false,
    this.shift = false,
    this.on = KeyboardKind.any,
  });

  final LogicalKeyboardKey trigger;
  final bool primary;
  final bool control;
  final bool alt;
  final bool shift;
  final KeyboardKind on;

  /// Whether this keyboard has it.
  bool get isHere => switch (on) {
    KeyboardKind.any => true,
    KeyboardKind.apple => isAppleKeys,
    KeyboardKind.other => !isAppleKeys,
  };

  bool get isArrow => {
    LogicalKeyboardKey.arrowUp,
    LogicalKeyboardKey.arrowDown,
    LogicalKeyboardKey.arrowLeft,
    LogicalKeyboardKey.arrowRight,
  }.contains(trigger);

  /// No modifier at all.
  bool get isBare => !primary && !control && !alt && !shift;

  /// Whether this is a browser that takes it before the page can.
  bool get isBrowsers => HostPlatform.isWeb && browsersKeep;

  /// Whether browsers take it before the page can.
  bool get browsersKeep =>
      !alt &&
      (primary &&
              (_browserKeys.contains(trigger) ||
                  !shift && _isDigit ||
                  // "Save as", or a picture of the page.
                  shift && trigger == LogicalKeyboardKey.keyS) ||
          control && trigger == LogicalKeyboardKey.tab);

  bool get _isDigit => _digits.containsValue(trigger);

  /// Whether [event] is this key, with [held] the keys that are down. With
  /// [ctrlToo], Ctrl also counts as the main modifier on an Apple keyboard.
  bool accepts(KeyEvent event, HardwareKeyboard held, {bool ctrlToo = false}) {
    if (!isHere) return false;
    // With Shift, some systems name a digit or the dot by the sign above it.
    if (event.logicalKey != trigger &&
        !(shift &&
            (_digits[event.physicalKey] == trigger ||
                event.physicalKey == PhysicalKeyboardKey.period &&
                    trigger == LogicalKeyboardKey.period))) {
      return false;
    }
    if (held.isShiftPressed != shift || held.isAltPressed != alt) return false;
    final ctrl = held.isControlPressed;
    final meta = held.isMetaPressed;
    if (!isAppleKeys || !primary) return !meta && ctrl == (primary || control);
    if (control) return meta && ctrl;
    return ctrlToo ? meta != ctrl : meta && !ctrl;
  }

  /// In words, such as `Ctrl+Shift+N` or `Cmd+Shift+N`. No signs: the font of
  /// the web page has none.
  String get words => [
    if (control) 'Ctrl',
    if (primary) primaryName,
    if (alt) isAppleKeys ? 'Option' : 'Alt',
    if (shift) 'Shift',
    _names[trigger] ?? trigger.keyLabel,
  ].join('+');

  @override
  String toString() => 'CommandKey($words)';
}

final _digits = {
  PhysicalKeyboardKey.digit1: LogicalKeyboardKey.digit1,
  PhysicalKeyboardKey.digit2: LogicalKeyboardKey.digit2,
  PhysicalKeyboardKey.digit3: LogicalKeyboardKey.digit3,
  PhysicalKeyboardKey.digit4: LogicalKeyboardKey.digit4,
  PhysicalKeyboardKey.digit5: LogicalKeyboardKey.digit5,
  PhysicalKeyboardKey.digit6: LogicalKeyboardKey.digit6,
  PhysicalKeyboardKey.digit7: LogicalKeyboardKey.digit7,
  PhysicalKeyboardKey.digit8: LogicalKeyboardKey.digit8,
  PhysicalKeyboardKey.digit9: LogicalKeyboardKey.digit9,
};

final _browserKeys = {
  LogicalKeyboardKey.keyT,
  LogicalKeyboardKey.keyW,
  LogicalKeyboardKey.keyN,
};

final _names = {
  LogicalKeyboardKey.delete: 'Del',
  LogicalKeyboardKey.arrowLeft: 'Left',
  LogicalKeyboardKey.arrowRight: 'Right',
  LogicalKeyboardKey.arrowUp: 'Up',
  LogicalKeyboardKey.arrowDown: 'Down',
  LogicalKeyboardKey.space: 'Space',
};

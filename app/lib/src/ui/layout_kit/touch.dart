/// Telling fingers and pens from a mouse.
library;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// Whether what points is put on the screen itself: a finger, or a pen, with
/// which one scrolls and holds things just the same.
bool touchesScreen(PointerDeviceKind kind) => touchDevices.contains(kind);

/// The devices of [touchesScreen], for a gesture that is theirs only. Aids
/// that press for someone, such as a voice, count as unknown.
const touchDevices = {
  PointerDeviceKind.touch,
  PointerDeviceKind.stylus,
  PointerDeviceKind.invertedStylus,
  PointerDeviceKind.unknown,
};

/// How far a finger moves before it scrolls. Devices have their own idea.
double fingerSlop(BuildContext context) =>
    MediaQuery.maybeGestureSettingsOf(context)?.touchSlop ?? kTouchSlop;

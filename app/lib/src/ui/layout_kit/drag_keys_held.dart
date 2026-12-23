import 'package:flutter/services.dart';

import '../commands/primary_key.dart';

/// The keys that decide what a drop does, as Flutter knows them: `ctrl` copies
/// and `shift` moves. On an Apple keyboard Option copies and Command moves, and
/// the other two still work.
({bool ctrl, bool shift}) heldForDrag(HardwareKeyboard keys) => (
  ctrl: keys.isControlPressed || isAppleKeys && keys.isAltPressed,
  shift: keys.isShiftPressed || isAppleKeys && keys.isMetaPressed,
);

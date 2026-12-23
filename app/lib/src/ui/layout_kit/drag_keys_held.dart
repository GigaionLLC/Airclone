import 'package:flutter/services.dart';

import '../commands/primary_key.dart';

/// The keys that decide what a drop does, as Flutter knows them: `ctrl` copies
/// and `shift` moves. On an Apple keyboard Option copies and Command moves, and
/// the other two still work.
({bool ctrl, bool shift}) heldForDrag(HardwareKeyboard keys) => (
  ctrl: keys.isControlPressed || isAppleKeys && keys.isAltPressed,
  shift: keys.isShiftPressed || isAppleKeys && keys.isMetaPressed,
);

/// For how long a key still counts after it was let go of. A hand leaves the key
/// and the button at the same moment, and the drop is told last: without this it
/// moves what the label said it would copy.
const dragKeyLinger = Duration(milliseconds: 200);

final _clock = Stopwatch()..start();
({bool ctrl, bool shift}) _before = (ctrl: false, shift: false);
Duration? _ctrlGone, _shiftGone;

/// [now] with the keys that were down when this was last asked and have gone
/// since, for [dragKeyLinger].
({bool ctrl, bool shift}) lingering(({bool ctrl, bool shift}) now) {
  final at = _clock.elapsed;
  if (_before.ctrl && !now.ctrl) _ctrlGone = at;
  if (_before.shift && !now.shift) _shiftGone = at;
  _before = now;
  bool still(Duration? gone) => gone != null && at - gone < dragKeyLinger;
  // One key that is pressed after the other is what is meant now.
  if (now.ctrl || now.shift) return now;
  return (ctrl: still(_ctrlGone), shift: still(_shiftGone));
}

/// Whether the keys that copy (Ctrl) and move (Shift) are down, for use while
/// files are being dragged. `drag_keys_held.dart` has those of a Mac.
library;

import 'drag_keys_held.dart';
import 'drag_keys_io.dart'
    if (dart.library.js_interop) 'drag_keys_web.dart'
    as system;

/// A key still counts for [dragKeyLinger] after it was let go of.
({bool ctrl, bool shift}) dragModifiers() => lingering(system.dragModifiers());

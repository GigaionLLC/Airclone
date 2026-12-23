/// Whether the keys that copy (Ctrl) and move (Shift) are down, for use while
/// files are being dragged. `drag_keys_held.dart` has those of a Mac.
library;

export 'drag_keys_io.dart' if (dart.library.js_interop) 'drag_keys_web.dart';

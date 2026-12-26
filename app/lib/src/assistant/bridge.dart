/// The connection to programs outside. In a browser there is none, and the
/// package for it does not compile there.
library;

export 'bridge_io.dart' if (dart.library.js_interop) 'bridge_web.dart';

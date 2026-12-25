/// Platform seam for starting a terminal: Windows needs `dart:ffi` for it, which
/// does not compile for the web. See `state/open_terminal.dart`.
library;

export 'terminal_system_io.dart'
    if (dart.library.js_interop) 'terminal_system_web.dart';

/// Opens a folder in Windows Explorer with one file in it selected.
///
/// The real thing calls the shell of Windows, which a browser build cannot even
/// compile; see `native_probes.dart`.
library;

export 'show_in_explorer_io.dart'
    if (dart.library.js_interop) 'show_in_explorer_web.dart';

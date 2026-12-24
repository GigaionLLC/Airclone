/// What Windows Explorer lists on its left side: Quick access, and the folders
/// that programs such as OneDrive or Proton Drive keep on this computer.
///
/// The real thing calls the shell of Windows, which a browser build cannot even
/// compile; see `native_probes.dart`.
library;

export 'explorer_places_io.dart'
    if (dart.library.js_interop) 'explorer_places_web.dart';

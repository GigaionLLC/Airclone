/// Gives the person using the Web UI a file, as a download of their browser.
library;

export 'browser_download_io.dart'
    if (dart.library.js_interop) 'browser_download_web.dart';

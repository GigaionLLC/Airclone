/// Platform seam for the bin of the system. `dart:ffi` does not compile for the
/// web, where the files are on the computer that runs Airclone: the browser asks
/// that one. See `state/recycle_bin.dart`.
library;

export 'recycle_bin_io.dart'
    if (dart.library.js_interop) 'recycle_bin_web.dart';

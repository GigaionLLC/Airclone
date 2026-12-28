/// The gzip of a config QR. A computer and a phone compress with `dart:io`; a
/// browser has no zlib there, which throws, so it takes the pure Dart one.
library;

export 'qr_gzip_io.dart' if (dart.library.js_interop) 'qr_gzip_web.dart';

/// The browser's gzip. Nothing here may come from `dart:io`.
library;

import 'package:archive/archive.dart' show GZipEncoderWeb;

/// The shorter of two tries. With its usual 32 KB window the pure Dart encoder
/// takes far-off chance matches and packs a config of long tokens 8 % worse than
/// zlib, enough to push it over what the QR codes hold. A 1 KB window does not,
/// but misses repeats that lie further apart.
List<int> gzipBytes(List<int> data) {
  const encoder = GZipEncoderWeb();
  final wide = encoder.encodeBytes(data);
  final narrow = encoder.encodeBytes(data, windowBits: 10);
  return narrow.length < wide.length ? narrow : wide;
}

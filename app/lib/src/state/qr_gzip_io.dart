import 'dart:io' show gzip;

List<int> gzipBytes(List<int> data) => gzip.encode(data);

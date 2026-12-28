import 'dart:typed_data';

/// Outside a browser a file is saved with a save dialog, not downloaded.
Future<void> browserDownload(Uint8List bytes, String name, String mime) =>
    throw UnsupportedError('Only the Web UI downloads.');

/// Airclone picks no pictures. flutter_zxing, the QR scanner, imports
/// image_picker for a gallery button that Airclone does not show, and the
/// published package puts photo library code into the iPhone app. These are the
/// names flutter_zxing uses, and nothing else.
library;

import 'package:cross_file/cross_file.dart';

export 'package:cross_file/cross_file.dart' show XFile;

/// Where a picture would come from.
enum ImageSource { gallery }

/// Picks nothing.
class ImagePicker {
  /// Always fails with an [UnsupportedError].
  Future<XFile?> pickImage({required ImageSource source}) async =>
      throw UnsupportedError('Airclone does not pick pictures.');
}

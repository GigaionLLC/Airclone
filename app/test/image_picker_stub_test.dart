import 'package:flutter_test/flutter_test.dart';
// flutter_zxing's dependency, not the app's: this is about what it gets.
// ignore: depend_on_referenced_packages
import 'package:image_picker/image_picker.dart';

/// packages/image_picker stands in for the published package: the QR scanner's
/// package imports it, Airclone picks no pictures.
void main() {
  test('picking a picture fails: there is nothing behind it', () {
    expect(
      ImagePicker().pickImage(source: ImageSource.gallery),
      throwsUnsupportedError,
    );
  });
}

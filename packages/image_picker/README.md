# image_picker, empty

Airclone's own stand-in for [image_picker](https://pub.dev/packages/image_picker)
**1.2.4**, under Airclone's license. It holds no code of that package.

**Why it is here.** The QR scanner (`flutter_zxing`) imports `image_picker` for
a gallery button. Airclone shows no such button. The published package brings
platform code with it: on an iPhone it names the photo library, and Apple's
policy then asks for `NSPhotoLibraryUsageDescription` although nothing reads a
photo; on Android it asks Google Play services for a photo picker module.

**What it has.** Only what `flutter_zxing` 4.2.0 uses: `ImagePicker.pickImage`,
`ImageSource.gallery` and `XFile` (the one the camera plugin uses, from
`cross_file`). Picking fails with an `UnsupportedError`. It has no platform part,
so no `image_picker_*` package is resolved.

The app's `pubspec.yaml` puts it in the place of the published one with
`dependency_overrides`. `app/test/image_picker_stub_test.dart` holds what it
does, and `app/test/no_microphone_test.dart` fails when photo library code comes
back.

**Updating.** When `flutter_zxing` is upgraded, look at what it then imports
from `image_picker`. A name missing here stops the build; add it, failing the
same way. All three stand-in packages:
`wiki/core/10-external-integrations.md` §5.2.

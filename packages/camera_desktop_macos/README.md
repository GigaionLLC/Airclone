# camera_desktop, macOS only

A copy of [camera_desktop](https://pub.dev/packages/camera_desktop) **2.5.0** by
Hugo Cornellier, under its MIT license (`LICENSE`).

**Why it is here.** The QR scanner (`flutter_zxing`) reaches a camera through
Flutter's `camera` plugin, which has no macOS part. `camera_desktop` adds it,
but it also adds native plugins to Linux and Windows, which need GStreamer on
Linux to build and run. Airclone scans on no Linux or Windows computer, so only
the macOS part is taken.

**What was copied.** `lib/`, `macos/` and `LICENSE` of the archive
`camera_desktop-2.5.0.tar.gz`, SHA-256
`31b4b4c327c03fe7ee89a101ff43be17aaad5d6c2611c3e683a38597c1fbe0b4`.

**What was changed** (2026-12-28; the rest is as published):

- `pubspec.yaml` names `macos` as the only platform.
- The second way to the frames, a method-channel copy of every frame queued on
  the main thread without a limit, is removed (`CameraSession.swift`,
  `camera_desktop_plugin.dart`). Frames go through the shared buffer only, which
  holds one. Where its functions cannot be found, the camera is not opened.
- Sound, photos and video recording are removed: `PhotoHandler.swift` and
  `RecordHandler.swift` are gone, with their calls on both sides, and only video
  devices are listed (`AVCaptureDevice+Extension.swift`). Nothing here asks for
  the microphone.

`app/test/camera_desktop_test.dart` holds the refusal to open.

**Updating.** Download the new archive from pub.dev, check its SHA-256 against
the one pub.dev publishes, replace `lib/` and `macos/`, make the changes above
again, and change the version and checksum. Stay on a version that `flutter_zxing` supports. All
three stand-in packages: `wiki/core/10-external-integrations.md` §5.2.

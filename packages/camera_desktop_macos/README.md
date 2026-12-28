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
`31b4b4c327c03fe7ee89a101ff43be17aaad5d6c2611c3e683a38597c1fbe0b4`, unchanged.
`pubspec.yaml` names `macos` as the only platform.

**Updating.** Download the new archive from pub.dev, check its SHA-256 against
the one pub.dev publishes, replace `lib/` and `macos/`, and change the version
and checksum above. Stay on a version that `flutter_zxing` supports.

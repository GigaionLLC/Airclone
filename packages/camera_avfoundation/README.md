# camera_avfoundation, without the microphone

A copy of [camera_avfoundation](https://pub.dev/packages/camera_avfoundation)
**0.11.1** by the Flutter authors, under its BSD-3-Clause license (`LICENSE`).
It is the iPhone and iPad half of Flutter's `camera` plugin, which the QR
scanner (`flutter_zxing`) uses. The app's `pubspec.yaml` puts it in the place of
the published one with `dependency_overrides`.

**Why it is here.** The published plugin contains the code that asks for the
microphone and records sound. Airclone never records sound and has no
`NSMicrophoneUsageDescription`, and Apple can refuse an app whose program names
a protected resource without one, whether it is called or not.

**What was copied.** `lib/`, `darwin/camera_avfoundation/`,
`darwin/camera_avfoundation.podspec`, `pubspec.yaml`, `LICENSE` and `AUTHORS` of
the archive `camera_avfoundation-0.11.1.tar.gz`, SHA-256
`971f7b4938ae761797dd667c078af92f1b6a1bb7760774c0cbcf9c9d4a14bdf1` (the one
`pubspec.lock` had).

**What was changed** (2026-12-28; the rest is as published):

- `pubspec.yaml`: `publish_to: none`; the development dependencies and topics
  are gone.
- `CameraPlugin.swift`: a camera asked for with `enableAudio: true` is refused
  with the error `AudioNotSupported`. No audio device is opened.
  `prepareForVideoRecording` does nothing and succeeds: all it did was set up
  the sound.
- `CameraPermissionManager.swift`: the camera permission only.
- `DefaultCamera.swift`: no second capture session, no audio input or output, no
  change of the app's audio session, no sound track in a recording.
- `Camera.swift`, `CameraConfiguration.swift`, `MediaSettingsAVWrapper.swift`:
  what only served the above.

Photos, the image stream and video recording (without sound) are unchanged.

`app/test/no_microphone_test.dart` fails when microphone code comes back.

**Updating.** Download the new archive from pub.dev, check its SHA-256 against
the one pub.dev publishes, replace `lib/` and `darwin/`, make the changes above
again, and change the version and checksum. The override hides a newer version,
so look when `camera` is upgraded. All three stand-in packages:
`wiki/core/10-external-integrations.md` §5.2.

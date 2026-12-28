import 'dart:async';

import 'package:airclone/src/ui/scan_from_desktop_sheet.dart';
import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show DeviceOrientation;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// What the scan screen asks of the camera: nothing until "Scan the QR", a
/// message when the user refuses or there is no camera, and the camera closed
/// again on leaving.
class _FakeCamera extends CameraPlatform {
  _FakeCamera({this.refuse = false, this.none = false});

  final bool refuse;
  final bool none;
  final List<String> calls = [];
  bool? audio;
  final _frames = StreamController<CameraImageData>.broadcast();

  @override
  Future<List<CameraDescription>> availableCameras() async {
    calls.add('list');
    return [
      if (!none)
        const CameraDescription(
          name: '0',
          lensDirection: CameraLensDirection.back,
          sensorOrientation: 90,
        ),
    ];
  }

  @override
  Future<int> createCameraWithSettings(
    CameraDescription cameraDescription,
    MediaSettings mediaSettings,
  ) async {
    calls.add('create');
    audio = mediaSettings.enableAudio;
    // What the Android and iOS plugins throw when the user says no.
    if (refuse) throw CameraException('CameraAccessDenied', 'refused');
    return 1;
  }

  @override
  Future<void> initializeCamera(
    int cameraId, {
    ImageFormatGroup imageFormatGroup = ImageFormatGroup.unknown,
  }) async {}

  @override
  Stream<CameraInitializedEvent> onCameraInitialized(int cameraId) =>
      Stream.value(
        const CameraInitializedEvent(
          1,
          1280,
          720,
          ExposureMode.auto,
          false,
          FocusMode.auto,
          false,
        ),
      );

  @override
  Stream<CameraErrorEvent> onCameraError(int cameraId) =>
      const Stream<CameraErrorEvent>.empty();

  @override
  Stream<DeviceOrientationChangedEvent> onDeviceOrientationChanged() =>
      const Stream<DeviceOrientationChangedEvent>.empty();

  @override
  bool supportsImageStreaming() => true;

  @override
  Stream<CameraImageData> onStreamedFrameAvailable(
    int cameraId, {
    CameraImageStreamOptions? options,
  }) => _frames.stream;

  @override
  Future<double> getMinZoomLevel(int cameraId) async => 1;

  @override
  Future<double> getMaxZoomLevel(int cameraId) async => 1;

  @override
  Widget buildPreview(int cameraId) => const SizedBox.expand();

  @override
  Future<void> dispose(int cameraId) async => calls.add('dispose');
}

void main() {
  Future<void> open(WidgetTester t, _FakeCamera camera) async {
    CameraPlatform.instance = camera;
    t.view.physicalSize = const Size(800, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showScanFromDesktopSheet(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    expect(camera.calls, isEmpty, reason: 'the code screen uses no camera');
  }

  Future<void> scan(WidgetTester t) async {
    await t.ensureVisible(find.text('Scan the QR'));
    await t.tap(find.text('Scan the QR'));
    // The camera opens over several turns of the event loop.
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('leaving the screen closes the camera; no sound is asked for', (
    t,
  ) async {
    final camera = _FakeCamera();
    await open(t, camera);
    await scan(t);
    expect(camera.calls, contains('create'));
    expect(camera.calls, isNot(contains('dispose')));
    expect(camera.audio, isFalse);

    await t.tap(find.byIcon(Icons.close));
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(camera.calls, contains('dispose'));
  });

  testWidgets('a refused permission is said, not thrown', (t) async {
    final camera = _FakeCamera(refuse: true);
    await open(t, camera);
    await scan(t);
    expect(find.text('Camera access is off'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('a device without a camera is told so', (t) async {
    final camera = _FakeCamera(none: true);
    await open(t, camera);
    await scan(t);
    expect(find.text("Couldn't start the camera"), findsOneWidget);
    expect(camera.calls, isNot(contains('create')));
  });
}

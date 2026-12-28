import 'package:camera_desktop/camera_desktop.dart';
import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// The Mac's camera (packages/camera_desktop_macos) has one way to the frames,
/// a shared buffer that holds one. Without it no camera is opened: the scan
/// screen then says the camera could not start.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('plugins.flutter.io/camera_desktop');
  const camera = CameraDescription(
    name: 'FaceTime HD Camera (0)',
    lensDirection: CameraLensDirection.front,
    sensorOrientation: 0,
  );
  const settings = MediaSettings(enableAudio: true);

  Future<List<MethodCall>> calls(
    Future<void> Function(CameraDesktopPlugin) body, {
    required bool frames,
  }) async {
    final seen = <MethodCall>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      seen.add(call);
      return {'cameraId': 1, 'textureId': 2};
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await body(CameraDesktopPlugin()..imageStreamAvailable = () => frames);
    return seen;
  }

  test('no way to the frames: no camera is opened', () async {
    final seen = await calls(frames: false, (plugin) async {
      await expectLater(
        plugin.createCameraWithSettings(camera, settings),
        throwsA(isA<CameraException>()),
      );
    });
    expect(seen, isEmpty);
  });

  test('opening asks for no sound', () async {
    final seen = await calls(frames: true, (plugin) async {
      expect(await plugin.createCameraWithSettings(camera, settings), 1);
    });
    expect(seen.single.method, 'create');
    expect((seen.single.arguments as Map).keys, isNot(contains('enableAudio')));
  });
}

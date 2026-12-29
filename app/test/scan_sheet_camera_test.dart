import 'dart:async';

import 'package:airclone/src/state/config_io.dart'
    show Argon2Params, ConfigModel, ImportDecision;
import 'package:airclone/src/state/config_transfer_controller.dart';
import 'package:airclone/src/state/offline_qr.dart';
import 'package:airclone/src/ui/scan_from_desktop_sheet.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_zxing/core.dart' show warmUpBarcodeEngine;
import 'package:qr/qr.dart';

/// What the scan screen asks of the camera and does with what it sees: nothing
/// until "Scan the QR"; a message when the user refuses or there is no camera;
/// a code goes through the real decoder to the import preview or its error; the
/// camera is closed after a code, on leaving and in the background.
///
/// The camera is a fake; the frames it sends are pictures of real codes.
class _FakeCamera extends CameraPlatform {
  _FakeCamera({this.refuse = false, this.none = false});

  final bool refuse;
  final bool none;
  final List<String> calls = [];
  bool? audio;
  final _frames = StreamController<CameraImageData>.broadcast();
  // Open for good, as a plugin's is: the controller waits for its first event.
  final _errors = StreamController<CameraErrorEvent>.broadcast();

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
  Stream<CameraErrorEvent> onCameraError(int cameraId) => _errors.stream;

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

  void show(CameraImageData frame) => _frames.add(frame);

  int count(String call) => calls.where((c) => c == call).length;

  bool get open => count('create') > count('dispose');
}

/// One camera frame with [text] as a QR in the middle: the brightness plane of
/// a 1280x720 picture.
CameraImageData _picture(String text) {
  const width = 1280;
  const height = 720;
  final code = QrImage(
    QrCode.fromData(data: text, errorCorrectLevel: QrErrorCorrectLevel.M),
  );
  final n = code.moduleCount;
  final scale = 640 ~/ (n + 8);
  final left = (width - n * scale) ~/ 2;
  final top = (height - n * scale) ~/ 2;
  final luma = Uint8List(width * height)..fillRange(0, width * height, 255);
  for (var y = 0; y < n; y++) {
    for (var x = 0; x < n; x++) {
      if (!code.isDark(y, x)) continue;
      for (var dy = 0; dy < scale; dy++) {
        final row = (top + y * scale + dy) * width + left + x * scale;
        luma.fillRange(row, row + scale, 0);
      }
    }
  }
  return CameraImageData(
    format: const CameraImageFormat(ImageFormatGroup.yuv420, raw: 35),
    width: width,
    height: height,
    planes: [
      CameraImagePlane(
        bytes: luma,
        bytesPerRow: width,
        bytesPerPixel: 1,
        width: width,
        height: height,
      ),
    ],
  );
}

/// No engine here: the device has no remotes yet.
class _NoRemotes extends ConfigTransferController {
  _NoRemotes(super.ref);

  @override
  Future<ConfigModel> activeConfigModel() async => {};

  @override
  Future<MergeReport> applyMerge(
    ConfigModel incoming,
    List<ImportDecision> plan,
  ) async => MergeReport(created: [...incoming.keys], failed: const []);
}

const _cheap = Argon2Params(memory: 16, iterations: 1, parallelism: 1);

void main() {
  // The decoder runs in an isolate of its own, started here in real time.
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await warmUpBarcodeEngine();
  });

  // Tests count as Android: its screen is there, and does not turn by itself.
  setUp(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockStreamHandler(
      const EventChannel('airclone/display_rotation'),
      MockStreamHandler.inline(onListen: (_, _) {}),
    );
  });

  /// Lets the camera's turns run. Opening and closing wait on streams, which
  /// a fake clock alone does not move.
  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 10; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> open(WidgetTester t, _FakeCamera camera) async {
    CameraPlatform.instance = camera;
    t.view.physicalSize = const Size(800, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          configTransferControllerProvider.overrideWith(_NoRemotes.new),
        ],
        child: MaterialApp(
          theme: AppTheme.light(),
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
    await settle(t);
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
    await settle(t);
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

  /// Shows [text] to the camera until [done], giving the decoder real time.
  Future<void> show(
    WidgetTester t,
    _FakeCamera camera,
    String text,
    Finder done,
  ) async {
    final picture = _picture(text);
    for (var i = 0; i < 200 && done.evaluate().isEmpty; i++) {
      camera.show(picture);
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pump(const Duration(milliseconds: 20));
    }
    expect(done, findsWidgets);
    // What was started on the way (closing the camera) runs out.
    await settle(t);
  }

  /// The one-time code the screen shows, which the computer would type.
  String unlockCode(WidgetTester t) => t
      .widgetList<Text>(find.byType(Text))
      .map((w) => w.data ?? '')
      .singleWhere(RegExp(r'^[0-9A-Z]{4}-[0-9A-Z]{4}$').hasMatch);

  testWidgets('a config in one code reaches the preview; the camera stops', (
    t,
  ) async {
    final camera = _FakeCamera();
    await open(t, camera);
    final code = unlockCode(t);
    final payload = await t.runAsync(
      () => buildOfflineQrPayload(
        '[scannedone]\ntype = local\n',
        code,
        kdf: _cheap,
      ),
    );
    await scan(t);
    expect(camera.open, isTrue);

    await show(t, camera, payload!, find.text('Review before importing'));
    expect(find.textContaining('scannedone'), findsWidgets);
    expect(camera.calls, contains('dispose'));
  });

  testWidgets('a config in several codes reaches the preview; then it stops', (
    t,
  ) async {
    final camera = _FakeCamera();
    await open(t, camera);
    final code = unlockCode(t);
    // Values that do not compress away, so that one code cannot hold them.
    final config = [
      for (var i = 0; i < 40; i++)
        '[part$i]\ntype = s3\nsecret_access_key = '
            '${i * 2654435761 % 1000000}Zx${i}Qw${i * 7}\n',
    ].join();
    final parts = await t.runAsync(
      () => buildOfflineQrPayloads(config, code, kdf: _cheap, id: 'AB12'),
    );
    expect(parts!.length, greaterThan(1));
    await scan(t);

    for (var i = 0; i < parts.length - 1; i++) {
      await show(
        t,
        camera,
        parts[i],
        find.textContaining('Scanned ${i + 1} of ${parts.length} codes'),
      );
      expect(camera.open, isTrue, reason: 'codes are still missing');
    }
    await show(t, camera, parts.last, find.text('Review before importing'));
    expect(camera.calls, contains('dispose'));
  });

  testWidgets('after a large import, Done can be reached', (t) async {
    final camera = _FakeCamera();
    await open(t, camera);
    // Wide enough for the test font, which is wider than any real one.
    t.view.physicalSize = const Size(500, 700);
    final code = unlockCode(t);
    final config = [
      for (var i = 0; i < 40; i++) '[many$i]\ntype = local\n',
    ].join();
    final parts = await t.runAsync(
      () => buildOfflineQrPayloads(config, code, kdf: _cheap, id: 'CD34'),
    );
    await scan(t);
    for (final (i, part) in parts!.indexed) {
      await show(
        t,
        camera,
        part,
        i == parts.length - 1
            ? find.text('Review before importing')
            : find.textContaining('Scanned ${i + 1} of'),
      );
    }
    await t.ensureVisible(find.widgetWithText(FilledButton, 'Merge'));
    await t.tap(find.widgetWithText(FilledButton, 'Merge'));
    await settle(t);

    expect(t.takeException(), isNull, reason: 'nothing overflows');
    await t.ensureVisible(find.text('Done'));
    await t.pumpAndSettle();
    await t.tap(find.text('Done'));
    await t.pumpAndSettle();
    expect(find.text('Import QR Config'), findsNothing);
  });

  testWidgets('a foreign code is said; the camera stops', (t) async {
    final camera = _FakeCamera();
    await open(t, camera);
    await scan(t);

    await show(
      t,
      camera,
      'https://example.com/not-a-config',
      find.textContaining("isn't an Airclone config QR"),
    );
    expect(camera.calls, contains('dispose'));
  });

  testWidgets('the camera closes when the app goes to the background', (
    t,
  ) async {
    final camera = _FakeCamera();
    await open(t, camera);
    await scan(t);
    expect(camera.open, isTrue);

    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
    ]) {
      t.binding.handleAppLifecycleStateChanged(state);
    }
    await settle(t);
    expect(camera.calls, contains('dispose'));

    // Back again, for the tests that follow.
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      t.binding.handleAppLifecycleStateChanged(state);
    }
    await t.tap(find.byIcon(Icons.close));
    await settle(t);
  });

  testWidgets('a replaced Activity gets the camera back', (t) async {
    final camera = _FakeCamera();
    await open(t, camera);
    await scan(t);

    // What Android says while it replaces the Activity under a kept engine:
    // from "detached" straight to "resumed", so never "shown".
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.detached,
      AppLifecycleState.resumed,
    ]) {
      t.binding.handleAppLifecycleStateChanged(state);
    }
    await settle(t);
    expect(camera.count('dispose'), 1);
    expect(camera.count('create'), 2);
    expect(camera.open, isTrue);

    // And only once when it is "shown" as usual.
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      t.binding.handleAppLifecycleStateChanged(state);
    }
    await settle(t);
    expect(camera.count('create'), 3);
    expect(camera.open, isTrue);

    await t.tap(find.byIcon(Icons.close));
    await settle(t);
  });

  /// Android's side of the screen: its turns, and whether it would ask for the
  /// camera once more. Returns the function that turns the screen.
  Future<void> Function() android(WidgetTester t, {bool canAsk = false}) {
    const rotations = EventChannel('airclone/display_rotation');
    const native = MethodChannel('airclone/native');
    final messenger = t.binding.defaultBinaryMessenger;
    MockStreamHandlerEventSink? sink;
    var rotation = 0;
    messenger.setMockStreamHandler(
      rotations,
      MockStreamHandler.inline(
        onListen: (_, events) {
          sink = events;
        },
      ),
    );
    messenger.setMockMethodCallHandler(
      native,
      (call) async => call.method == 'canAskForCamera' ? canAsk : null,
    );
    addTearDown(() {
      messenger.setMockStreamHandler(rotations, null);
      messenger.setMockMethodCallHandler(native, null);
    });
    return () async {
      rotation = (rotation + 1) % 4;
      sink?.success(rotation);
      await t.pump(const Duration(milliseconds: 20));
    };
  }

  testWidgets('a turned screen opens the camera again, once', (t) async {
    final turn = android(t);
    final camera = _FakeCamera();
    await open(t, camera);
    await turn();
    await settle(t);
    expect(camera.count('create'), 0, reason: 'nothing to turn before a scan');
    await scan(t);
    expect(camera.count('create'), 1);

    // Three turns right after each other.
    await turn();
    await turn();
    await turn();
    await settle(t);
    expect(camera.count('create'), 2);
    expect(camera.count('dispose'), 1);
    expect(camera.open, isTrue);

    await t.tap(find.byIcon(Icons.close));
    await settle(t);
    expect(camera.count('dispose'), 2);
    await turn();
    await settle(t);
    expect(camera.count('create'), 2);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('codes already scanned stay when the screen turns', (t) async {
    final turn = android(t);
    final camera = _FakeCamera();
    await open(t, camera);
    final code = unlockCode(t);
    final config = [
      for (var i = 0; i < 40; i++)
        '[part$i]\ntype = s3\nsecret_access_key = '
            '${i * 2654435761 % 1000000}Zx${i}Qw${i * 7}\n',
    ].join();
    final parts = (await t.runAsync(
      () => buildOfflineQrPayloads(config, code, kdf: _cheap, id: 'AB12'),
    ))!;
    expect(parts.length, greaterThan(1));
    await scan(t);
    await show(
      t,
      camera,
      parts.first,
      find.textContaining('Scanned 1 of ${parts.length} codes'),
    );

    await turn();
    await settle(t);
    expect(camera.count('create'), 2);
    expect(
      find.textContaining('Scanned 1 of ${parts.length} codes'),
      findsOneWidget,
    );
    for (var i = 1; i < parts.length - 1; i++) {
      await show(
        t,
        camera,
        parts[i],
        find.textContaining('Scanned ${i + 1} of ${parts.length} codes'),
      );
    }
    await show(t, camera, parts.last, find.text('Review before importing'));
    expect(camera.open, isFalse);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('no "point the camera" under a camera error', (t) async {
    final camera = _FakeCamera(none: true);
    await open(t, camera);
    await scan(t);
    expect(find.text("Couldn't start the camera"), findsOneWidget);
    expect(find.textContaining('Point the camera'), findsNothing);
  });

  testWidgets('after one refusal Android is asked once more', (t) async {
    android(t, canAsk: true);
    final camera = _FakeCamera(refuse: true);
    await open(t, camera);
    await scan(t);
    expect(find.textContaining('Turn it on'), findsNothing);
    expect(camera.count('create'), 1);
    await t.tap(find.text('Try again'));
    await settle(t);
    expect(camera.count('create'), 2);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('refused for good: the way through Settings, no button', (
    t,
  ) async {
    android(t);
    final camera = _FakeCamera(refuse: true);
    await open(t, camera);
    await scan(t);
    expect(find.textContaining('Turn it on'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));

  testWidgets('an iPhone never asks twice', (t) async {
    android(t, canAsk: true);
    final camera = _FakeCamera(refuse: true);
    await open(t, camera);
    await scan(t);
    expect(find.textContaining('Turn it on'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}

// The QR scanner of "Import QR Config" on an iPhone simulator or a Mac, with the
// decoder that is linked into the app:
//
//   flutter test integration_test/qr_scanner_test.dart -d macos
//
// A simulator and a Mac in a virtual machine have no camera, so the frames come
// from a camera plugin that stands in for the real one and sends pictures made
// here, in the sizes and pixel formats AVFoundation sends. From there on it is
// the app's own path. Not covered by this: the camera itself (focus, exposure,
// motion blur, glare, a real screen or paper in front of it), and the question
// iOS and macOS put to the user.
//
// After `xcrun simctl privacy <udid> revoke camera com.gigaionllc.airclone`,
// add --dart-define=CAMERA_PERMISSION=revoked.
import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:airclone/src/state/config_io.dart';
import 'package:airclone/src/state/config_transfer_controller.dart';
import 'package:airclone/src/state/offline_qr.dart';
import 'package:airclone/src/ui/scan_from_desktop_sheet.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show DeviceOrientation;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_zxing/core.dart' show warmUpBarcodeEngine;
import 'package:integration_test/integration_test.dart';
import 'package:qr/qr.dart';

const _refused = String.fromEnvironment('CAMERA_PERMISSION') == 'revoked';

/// A camera that shows what a test gives it.
class _FakeCamera extends CameraPlatform {
  _FakeCamera({this.refuse = false});

  final bool refuse;
  var opened = 0;
  var closed = 0;
  bool? audio;
  final _frames = StreamController<CameraImageData>.broadcast();
  final _errors = StreamController<CameraErrorEvent>.broadcast();

  bool get open => opened > closed;
  void show(CameraImageData frame) => _frames.add(frame);

  @override
  Future<List<CameraDescription>> availableCameras() async => const [
    CameraDescription(
      name: 'test-camera',
      lensDirection: CameraLensDirection.back,
      sensorOrientation: 90,
    ),
  ];

  @override
  Future<int> createCameraWithSettings(
    CameraDescription cameraDescription,
    MediaSettings mediaSettings,
  ) async {
    audio = mediaSettings.enableAudio;
    if (refuse) throw CameraException('CameraAccessDenied', 'refused');
    opened++;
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
          1920,
          1080,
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
  Future<void> lockCaptureOrientation(
    int cameraId,
    DeviceOrientation orientation,
  ) async {}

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
  Future<void> dispose(int cameraId) async => closed++;
}

/// How a code stands in front of the camera.
class _Look {
  const _Look(
    this.name, {
    this.turn = 0,
    this.module = 7,
    this.dark = 0,
    this.light = 255,
    this.noise = 0,
  });
  final String name;

  /// In degrees.
  final double turn;

  /// Pixels of one square of the code.
  final double module;
  final int dark;
  final int light;

  /// How far a pixel is off, at most.
  final int noise;
}

const _straight = _Look('straight');
const _looks = [
  _straight,
  _Look('tilted', turn: 17),
  _Look('upside down and tilted', turn: 196),
  _Look('small', module: 3),
  _Look('dim', dark: 35, light: 95),
  _Look('noisy', noise: 45),
];

/// An iPhone sends the brightness and the colour apart (the scanner reads the
/// first), a Mac sends blue, green, red and alpha together.
enum _Source {
  phone(1080, 1920, ImageFormatGroup.yuv420),
  mac(1920, 1080, ImageFormatGroup.bgra8888);

  const _Source(this.width, this.height, this.format);
  final int width;
  final int height;
  final ImageFormatGroup format;
}

/// One camera frame with [text] as a QR in the middle.
CameraImageData _frame(String text, _Source source, _Look look) {
  final code = QrImage(
    QrCode.fromData(data: text, errorCorrectLevel: QrErrorCorrectLevel.M),
  );
  final n = code.moduleCount;
  final dark = [
    for (var y = 0; y < n; y++) [for (var x = 0; x < n; x++) code.isDark(y, x)],
  ];
  final width = source.width;
  final height = source.height;
  final luma = Uint8List(width * height)
    ..fillRange(0, width * height, look.light);
  // Every pixel near the middle asks which square of the code it shows.
  final a = look.turn * pi / 180;
  final c = cos(a);
  final s = sin(a);
  final half = n * look.module / 2;
  final reach = (half * 1.5).ceil();
  final random = Random(1);
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      var value = look.light;
      final dx = x - width / 2;
      final dy = y - height / 2;
      if (dx.abs() < reach && dy.abs() < reach) {
        final u = (c * dx + s * dy + half) / look.module;
        final v = (c * dy - s * dx + half) / look.module;
        if (u >= 0 && v >= 0 && u < n && v < n && dark[v.floor()][u.floor()]) {
          value = look.dark;
        }
      }
      if (look.noise > 0) {
        value += random.nextInt(2 * look.noise + 1) - look.noise;
      }
      luma[y * width + x] = value.clamp(0, 255);
    }
  }
  // AVFoundation pads its rows.
  const pad = 64;
  CameraImagePlane plane(Uint8List bytes, int stride, int perPixel, int rows) =>
      CameraImagePlane(
        bytes: bytes,
        bytesPerRow: stride,
        bytesPerPixel: perPixel,
        width: width,
        height: rows,
      );
  if (source == _Source.mac) {
    final stride = width * 4 + pad;
    final bgra = Uint8List(stride * height);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        final at = y * stride + x * 4;
        bgra.fillRange(at, at + 3, luma[y * width + x]);
        bgra[at + 3] = 255;
      }
    }
    return CameraImageData(
      format: CameraImageFormat(source.format, raw: 'BGRA'),
      width: width,
      height: height,
      planes: [plane(bgra, stride, 4, height)],
    );
  }
  final stride = width + pad;
  final y0 = Uint8List(stride * height);
  for (var y = 0; y < height; y++) {
    y0.setRange(y * stride, y * stride + width, luma, y * width);
  }
  final colour = Uint8List(stride * height ~/ 2)
    ..fillRange(0, stride * height ~/ 2, 128);
  return CameraImageData(
    // 420f, the number Apple gives it.
    format: CameraImageFormat(source.format, raw: 875704422),
    width: width,
    height: height,
    planes: [
      plane(y0, stride, 1, height),
      plane(colour, stride, 2, height ~/ 2),
    ],
  );
}

/// The app has no remotes, and what is imported is kept here to be looked at.
class _Import extends ConfigTransferController {
  _Import(super.ref);

  static ConfigModel? got;

  @override
  Future<ConfigModel> activeConfigModel() async => {};

  @override
  Future<MergeReport> applyMerge(
    ConfigModel incoming,
    List<ImportDecision> plan,
  ) async {
    got = incoming;
    return MergeReport(created: [...incoming.keys], failed: const []);
  }
}

/// Invented remotes, with the signs a config can hold.
ConfigModel _remotes(int count) => {
  for (var i = 0; i < count; i++)
    'invented-$i': {
      'type': 's3',
      'provider': 'Other',
      'access_key_id': 'AK${i * 7919 % 100000}',
      // Does not compress away, so that many remotes need several codes.
      'secret_access_key': 'Zx${i * 2654435761 % 1000000007}+/=#;[$i]',
      'endpoint': 'https://s3.example.invalid:9000/p$i?x=1&y=ü',
    },
};

const _cheap = Argon2Params(memory: 64, iterations: 1, parallelism: 1);

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  // The plugin that is linked into the app, before a test puts another there.
  late CameraPlatform real;
  final apple = Platform.isIOS || Platform.isMacOS;
  // A tap that misses ends the test there, not at a later wait.
  WidgetController.hitTestWarningShouldBeFatal = true;

  setUpAll(() async {
    real = CameraPlatform.instance;
    await warmUpBarcodeEngine();
  });
  tearDown(() {
    CameraPlatform.instance = real;
    _Import.got = null;
  });

  /// Lets the app run until [done] holds. `pumpAndSettle` never ends while a
  /// camera or a spinner is up.
  Future<void> until(
    WidgetTester t,
    bool Function() done, {
    Duration limit = const Duration(seconds: 30),
    void Function()? meanwhile,
  }) async {
    final since = Stopwatch()..start();
    while (!done()) {
      if (since.elapsed > limit) {
        final seen = t
            .widgetList<Text>(find.byType(Text))
            .map((w) => w.data ?? '')
            .join(' | ');
        fail('not reached in ${limit.inSeconds} s. On screen: $seen');
      }
      meanwhile?.call();
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> start(WidgetTester t) async {
    await t.pumpWidget(
      ProviderScope(
        overrides: [configTransferControllerProvider.overrideWith(_Import.new)],
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Builder(
            builder: (context) => Center(
              child: TextButton(
                // The way in that the app's menus use.
                onPressed: () => apple
                    ? importConfigByQr(context)
                    : showScanFromDesktopSheet(context),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// As a user taps: once it is there, scrolled into view and holds still. A
  /// screen of an iPhone or a Mac slides in from the side, and what is on it is
  /// outside the window until then.
  Future<void> tap(WidgetTester t, Finder what) async {
    await until(t, () => what.evaluate().isNotEmpty);
    await t.ensureVisible(what);
    Rect? before;
    await until(t, () {
      final now = t.getRect(what);
      final still = now == before;
      before = now;
      return still && what.hitTestable().evaluate().isNotEmpty;
    });
    await t.tap(what);
    await t.pump(const Duration(milliseconds: 100));
  }

  Future<void> openAndScan(WidgetTester t) async {
    await tap(t, find.text('open'));
    await tap(t, find.text('Scan the QR'));
  }

  Future<void> leave(WidgetTester t) async {
    await tap(t, find.byIcon(Icons.close));
    await until(t, () => find.text('Import QR Config').evaluate().isEmpty);
  }

  String unlockCode(WidgetTester t) => t
      .widgetList<Text>(find.byType(Text))
      .map((w) => w.data ?? '')
      .singleWhere(RegExp(r'^[0-9A-Z]{4}-[0-9A-Z]{4}$').hasMatch);

  Future<void> show(
    WidgetTester t,
    _FakeCamera camera,
    CameraImageData frame,
    Finder done,
  ) => until(
    t,
    () => done.evaluate().isNotEmpty,
    meanwhile: () => camera.show(frame),
  );

  /// From the code screen to the imported config, through [codes] in the order
  /// given, and compares it with what was exported.
  Future<void> imports(
    WidgetTester t,
    _Source source,
    _Look look, {
    required int remotes,
  }) async {
    final camera = _FakeCamera();
    CameraPlatform.instance = camera;
    await start(t);
    await tap(t, find.text('open'));
    await until(t, () => find.text('Scan the QR').evaluate().isNotEmpty);
    final exported = _remotes(remotes);
    // What "Export QR Config" does with the chosen remotes.
    final codes = (await t.runAsync(
      () => buildOfflineQrPayloads(
        serializeIni(exported),
        unlockCode(t),
        kdf: _cheap,
      ),
    ))!;
    expect(codes.length, remotes > 2 ? greaterThan(2) : 1);
    await tap(t, find.text('Scan the QR'));
    await until(t, () => camera.open);
    expect(camera.audio, isFalse);

    // Out of order: the last one first and the first one at the end.
    final order = codes.length == 1
        ? codes
        : [codes.last, ...codes.sublist(1, codes.length - 1), codes.first];
    for (var i = 0; i < order.length - 1; i++) {
      await show(
        t,
        camera,
        _frame(order[i], source, look),
        find.textContaining('Scanned ${i + 1} of ${codes.length} codes'),
      );
    }
    await show(
      t,
      camera,
      _frame(order.last, source, look),
      find.text('Review before importing'),
    );
    await until(t, () => !camera.open);
    await tap(t, find.widgetWithText(FilledButton, 'Merge'));
    await until(t, () => _Import.got != null);
    expect(_Import.got, exported);
    await tap(t, find.widgetWithText(FilledButton, 'Done'));
    await until(t, () => find.text('Import QR Config').evaluate().isEmpty);
  }

  for (final source in _Source.values) {
    for (final look in _looks) {
      testWidgets('one code, ${source.name} frames, ${look.name}', (t) async {
        await imports(t, source, look, remotes: 1);
      });
    }
    testWidgets('several codes out of order, ${source.name} frames', (t) async {
      await imports(t, source, _straight, remotes: 40);
    });

    testWidgets('a foreign code is refused, ${source.name} frames', (t) async {
      final camera = _FakeCamera();
      CameraPlatform.instance = camera;
      await start(t);
      await openAndScan(t);
      await until(t, () => camera.open);
      await show(
        t,
        camera,
        _frame('https://example.invalid/not-a-config', source, _straight),
        find.textContaining("isn't an Airclone config QR"),
      );
      await until(t, () => !camera.open);
      expect(_Import.got, isNull);
      await leave(t);
    });
  }

  testWidgets('a refused camera is said on the screen', (t) async {
    CameraPlatform.instance = _FakeCamera(refuse: true);
    await start(t);
    await openAndScan(t);
    await until(
      t,
      () => find.text('Camera access is off').evaluate().isNotEmpty,
    );
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(t.takeException(), isNull);
    await leave(t);
  });

  testWidgets('the camera opens and closes 20 times', (t) async {
    final camera = _FakeCamera();
    CameraPlatform.instance = camera;
    await start(t);
    for (var i = 1; i <= 20; i++) {
      await openAndScan(t);
      await until(t, () => camera.opened == i);
      await leave(t);
      await until(t, () => camera.closed == i);
    }
    expect(t.takeException(), isNull);
  });

  // From here on the plugin that is linked into the app.
  Future<bool> noCamera(WidgetTester t) async {
    final found = (await t.runAsync(real.availableCameras))!;
    if (found.isEmpty) return true;
    // A Mac with a camera would open it and ask its user.
    markTestSkipped('this machine has a camera: ${found.length}');
    return false;
  }

  testWidgets('without a camera: a clear text, 20 times, no spinner', (
    t,
  ) async {
    if (!await noCamera(t)) return;
    await start(t);
    for (var i = 0; i < 20; i++) {
      await openAndScan(t);
      await until(
        t,
        () => find.text("Couldn't start the camera").evaluate().isNotEmpty,
      );
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.textContaining('Import File Config'), findsOneWidget);
      await leave(t);
    }
    expect(t.takeException(), isNull);
  }, skip: !apple);

  testWidgets('the plugin says that the permission was refused', (t) async {
    // Only where it is refused: else this waits for the user's answer.
    const camera = CameraDescription(
      name: 'test-camera',
      lensDirection: CameraLensDirection.back,
      sensorOrientation: 90,
    );
    final error = await t.runAsync(() async {
      try {
        await real
            .createCameraWithSettings(
              camera,
              const MediaSettings(enableAudio: false),
            )
            .timeout(const Duration(seconds: 20));
        return null;
      } catch (e) {
        return e;
      }
    });
    expect(
      error,
      isA<CameraException>().having(
        (e) => e.code,
        'code',
        startsWith('CameraAccessDenied'),
      ),
    );
    binding.reportData = {'permission': 'refused'};
  }, skip: !(Platform.isIOS && _refused));
}

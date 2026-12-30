import 'dart:io';

import 'package:airclone/src/rclone/android_engine_source.dart';
import 'package:airclone/src/rclone/beta_engine.dart';
import 'package:airclone/src/rclone/engine_version_source.dart';
import 'package:airclone/src/rclone/engine_versions.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const channel = AndroidEngineSource.channel;
  final pin = pinnedEngineVersions[1];
  final file = 'librclone_${engineFileDigits(pin)}.so';
  late Directory folder;
  late List<String> asked;

  /// The platform side: the library folder, and [install] for a module.
  void platform(Future<void> Function()? install) {
    messenger.setMockMethodCallHandler(channel, (call) async {
      asked.add(call.method);
      if (call.method == 'nativeLibraryDir') return folder.path;
      if (call.method == 'installEngine') await install!();
      return null;
    });
  }

  setUp(() {
    folder = Directory.systemTemp.createTempSync('engines');
    asked = [];
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    folder.deleteSync(recursive: true);
  });

  test('the file is named after the series', () {
    expect(engineFileDigits(currentEngineVersion), '176');
  });

  test('an APK has what it has and downloads nothing', () async {
    platform(null);
    const source = AndroidEngineSource(fromStore: false);
    expect(source.delivery, EngineDelivery.insideApp);
    expect(await source.installedProgram(pin), isNull);
    await expectLater(
      source.makeAvailable(pin),
      throwsA(isA<BetaEngineError>()),
    );
    File('${folder.path}/$file').writeAsStringSync('x');
    expect(await source.installedProgram(pin), '${folder.path}/$file');
    await source.makeAvailable(pin);
    expect(asked, isNot(contains('installEngine')));
  });

  test('Google Play delivers it, with the progress told', () async {
    platform(() async {
      await messenger.handlePlatformMessage(
        channel.name,
        const StandardMethodCodec().encodeMethodCall(
          MethodCall('engineProgress', {
            'series': engineFileDigits(pin),
            'done': 5 * 1024 * 1024,
            'total': 20 * 1024 * 1024,
          }),
        ),
        (_) {},
      );
      File('${folder.path}/$file').writeAsStringSync('x');
    });
    final told = <String>[];
    const source = AndroidEngineSource(fromStore: true);
    await source.makeAvailable(pin, onStatus: told.add);
    expect(told.last, contains('25% of 20 MB'));
    expect(await source.installedProgram(pin), isNotNull);
  });

  for (final (code, words) in [
    ('network', 'no network'),
    ('space', 'not enough free space'),
    ('cancelled', 'cancelled'),
    ('unavailable', 'cannot deliver'),
    ('failed', 'could not download'),
  ]) {
    test('Google Play says $code: nothing changes, in plain words', () async {
      platform(() async => throw PlatformException(code: code));
      await expectLater(
        const AndroidEngineSource(fromStore: true).makeAvailable(pin),
        throwsA(
          isA<BetaEngineError>().having(
            (e) => e.message,
            'message',
            contains(words),
          ),
        ),
      );
    });
  }
}

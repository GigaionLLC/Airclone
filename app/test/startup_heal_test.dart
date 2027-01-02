/// What was remembered about a program that no longer runs is forgotten, and the
/// other program is used, as if nothing had been remembered.
@TestOn('vm')
library;

import 'dart:io';

import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/quick/quick_client.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/beta_harness.dart';

/// Programs that stopped running although their files are as they were.
final _dead = <String>{};
final _asked = <String>[];

class _Client implements RcloneClient {
  _Client(this.path);
  final String path;

  @override
  Future<void> start() async {
    if (_dead.contains(path)) throw StateError('a library is missing');
  }

  @override
  Future<EngineStatus> status() async => EngineStatus(
    EngineState.running,
    version: File(path).readAsStringSync().replaceFirst('rclone ', ''),
  );

  @override
  Future<void> quit() async {}

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async => {};

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Controller extends EngineController {
  @override
  bool get libraryHere => false;

  @override
  Future<String?> versionOf(String path) async {
    _asked.add(path);
    return _dead.contains(path) ? null : File(path).readAsStringSync();
  }

  @override
  RcloneClient programClient(
    String path, {
    String? configPath,
    String? password,
    Map<String, String> extraEnv = const {},
  }) => _Client(path);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late String mine;
  late String found;
  late Directory support;

  Future<EngineUi> launch() async {
    _asked.clear();
    final c = ProviderContainer(
      overrides: [engineControllerProvider.overrideWith(_Controller.new)],
    );
    addTearDown(c.dispose);
    c.listen(engineControllerProvider, (_, _) {});
    await c.read(engineControllerProvider.notifier).bootstrap();
    return c.read(engineControllerProvider);
  }

  String running(EngineUi ui) => (engineBehind(ui.client!) as _Client).path;

  setUp(() {
    _dead.clear();
    fakePrograms();
    support = useSupportFolder();
    found =
        '${support.path}${Platform.pathSeparator}engine'
        '${Platform.pathSeparator}$programName';
    mine = '${support.path}${Platform.pathSeparator}mine';
    File(mine).writeAsStringSync('rclone v1.76.9');
    File(
      '${support.path}/rclone.conf',
    ).writeAsStringSync('[a]\ntype = local\n');
    SharedPreferences.setMockInitialValues({
      'rclonePath': mine,
      'engineMode': 'auto',
      'configPath': '${support.path}/rclone.conf',
    });
  });

  test('the version is asked once, and a dead program gives way', () async {
    expect(running(await launch()), mine);
    expect(_asked, [mine]);
    expect(running(await launch()), mine);
    expect(_asked, isEmpty, reason: 'it is remembered');

    _dead.add(mine);
    final healed = await launch();
    expect(healed.phase, EnginePhase.ready);
    expect(running(healed), found);
    expect(_asked, [mine], reason: 'asked again, once');

    // It is not remembered as working, and is used again when it does.
    expect(running(await launch()), found);
    _dead.clear();
    expect(running(await launch()), mine);
  });

  test(
    'a saved path to the removed bundled engine uses the running one',
    () async {
      // The settings file still names engines/rclone-v1.74.4 from 1.5.0 after an
      // update removed it; a mount, a schedule and a background run all start
      // here and must not fail.
      final removed =
          '${support.path}${Platform.pathSeparator}engines'
          '${Platform.pathSeparator}rclone-v1.74.4';
      SharedPreferences.setMockInitialValues({
        'rclonePath': removed,
        'engineMode': 'binary',
        'configPath': '${support.path}/rclone.conf',
      });
      final ui = await launch();
      expect(ui.phase, EnginePhase.ready, reason: ui.message);
      expect(running(ui), found);
      expect(File(removed).existsSync(), isFalse);
    },
  );

  test('with no other program the reason is shown, without a loop', () async {
    await launch();
    _dead.addAll([mine, found]);
    final ui = await launch();
    expect(ui.phase, EnginePhase.error);
    expect(ui.message, contains('a library is missing'));
    expect(_asked, [mine]);
  });
}

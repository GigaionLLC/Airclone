/// A wrong config password: the card asks again, nothing keeps that password,
/// and the right one then works. With every engine there is here.
@TestOn('vm')
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:airclone/src/state/cache_crypto.dart';
import 'package:airclone/src/state/config_password_vault.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/remotes_provider.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/beta_harness.dart';

/// `[a]`, a local remote. Its password is "right".
const _locked = '''
# Encrypted rclone configuration File

RCLONE_ENCRYPT_V0:
KfsFgVilUb0SjbzSJdqEQ5qYlrLTULCdlp0EFoMRAVD4Eiv1L9IRlshwad8UA4foLOYOSaS+BcyOJA==''';

class _Vault extends ConfigPasswordVault {
  _Vault() : super(const FlutterSecureStorage());
  String? kept;

  @override
  Future<String?> read() async => kept;
  @override
  Future<void> save(String password) async => kept = password;
  @override
  Future<bool> clear() async {
    kept = null;
    return true;
  }
}

/// As rclone: it starts with any password, and says so when the config is read.
class _Client implements RcloneClient {
  _Client(this.world, this.password);
  final _Fake world;
  final String? password;

  @override
  Future<void> start() async {
    world.starts++;
    if (world.stuck) throw StateError('it cannot start');
  }

  @override
  Future<EngineStatus> status() async =>
      const EngineStatus(EngineState.running, version: kStable);

  @override
  Future<void> quit() async => world.quits++;

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    if (password != 'right') {
      throw RcloneException(
        method,
        'panic received: fatal error: Failed to load config file "x": using '
        'RCLONE_CONFIG_PASS env password, unable to decrypt configuration',
        statusCode: 500,
      );
    }
    return {
      'remotes': ['a'],
      'a': {'type': 'local'},
    };
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Fake extends EngineController {
  int starts = 0, quits = 0;
  bool stuck = false;

  @override
  bool get libraryHere => false;

  @override
  Future<String?> versionOf(String path) async => kStable;

  @override
  RcloneClient programClient(
    String path, {
    String? configPath,
    String? password,
    Map<String, String> extraEnv = const {},
  }) => _Client(this, password);
}

class _Library extends EngineController {
  _Library(this.libraryPath);

  @override
  final String libraryPath;

  @override
  bool get libraryHere => true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // A test of widgets answers every request itself; the engine is a real one.
  HttpOverrides.global = null;
  final program = Platform.environment['AIRCLONE_RCLONE'] ?? '';
  final library = Platform.environment['AIRCLONE_LIBRCLONE'] ?? '';

  late ProviderContainer c;
  late _Vault vault;
  EngineController engine() => c.read(engineControllerProvider.notifier);
  EngineUi now() => c.read(engineControllerProvider);

  void open(
    EngineController controller, {
    String path = '',
    String mode = 'binary',
    bool remember = true,
  }) {
    final dir = useSupportFolder();
    final config = File('${dir.path}${Platform.pathSeparator}rclone.conf')
      ..writeAsStringSync(_locked);
    SharedPreferences.setMockInitialValues({
      'rclonePath': path,
      'engineMode': mode,
      'configPath': config.path,
      'remember_config_password': remember,
    });
    vault = _Vault();
    c = ProviderContainer(
      overrides: [
        engineControllerProvider.overrideWith(() => controller),
        configPasswordVaultProvider.overrideWithValue(vault),
      ],
    );
    addTearDown(() async {
      await now().client?.quit();
      c.dispose();
    });
    c.listen(engineControllerProvider, (_, _) {});
  }

  void refused() {
    expect(now().phase, EnginePhase.needsPassword);
    expect(now().message, 'Wrong password, try again');
    expect(now().client, isNull);
    expect(c.read(cachePassphraseProvider), isNull);
  }

  for (final (name, start, skip) in [
    ('an engine like rclone', () => open(_Fake()), false),
    (
      'a real rclone',
      () => open(EngineController(), path: program),
      program.isEmpty ? 'AIRCLONE_RCLONE' : false,
    ),
    (
      'the real library',
      () => open(_Library(library), mode: 'inProcess'),
      library.isEmpty ? 'AIRCLONE_LIBRCLONE' : false,
    ),
  ]) {
    group(name, skip: skip, () {
      test('asks again after a wrong password, and takes the right', () async {
        start();
        await engine().bootstrap();
        expect(now().phase, EnginePhase.needsPassword, reason: now().message);
        expect(now().message, isNot(contains('Wrong')));

        for (final wrong in ['wrong', 'wrong', ' ']) {
          await engine().unlockAndStart(wrong);
          refused();
          expect(vault.kept, isNull, reason: 'a wrong password was kept');
        }

        await engine().unlockAndStart('right');
        expect(now().phase, EnginePhase.ready);
        expect(vault.kept, 'right');
        expect(c.read(cachePassphraseProvider), 'right');
        final clouds = await c.read(remotesProvider.future);
        expect(clouds.map((r) => r.name), contains('a'));

        await engine().restartEngine();
        expect(now().phase, EnginePhase.ready);
      });

      test('asks when the remembered password does not fit', () async {
        start();
        vault.kept = 'wrong';
        await engine().bootstrap();
        expect(now().phase, EnginePhase.needsPassword, reason: now().message);
        await engine().unlockAndStart('right');
        expect(now().phase, EnginePhase.ready);
        expect(vault.kept, 'right');
      });
    });
  }

  test('a wrong password starts one engine and leaves none', () async {
    final fake = _Fake();
    open(fake);
    await engine().bootstrap();
    await engine().unlockAndStart('wrong');
    expect((fake.starts, fake.quits), (1, 1));
  });

  test('an engine that does not start does not blame the password', () async {
    final fake = _Fake()..stuck = true;
    open(fake);
    await engine().bootstrap();
    await engine().unlockAndStart('right');
    expect(now().phase, EnginePhase.needsPassword);
    expect(now().message, 'The engine failed to start, try again');
  });
}

// Real rclones from rclone.org, about 60 MB, in a temporary folder and with an
// empty config. It only runs when asked:
//
//   AIRCLONE_BETA_TEST=1 flutter test test/beta_engine_host_test.dart
@TestOn('windows || linux || mac-os')
@Timeout(Duration(minutes: 15))
library;

import 'dart:io';

import 'package:airclone/src/rclone/beta_engine.dart';
import 'package:airclone/src/rclone/rclone_engine.dart';
import 'package:airclone/src/rclone/rclone_version.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/beta_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'the newest beta runs, a made-up one is refused, and stable comes back',
    () async {
      // The binding answers every request itself otherwise.
      HttpOverrides.global = null;
      final support = useSupportFolder(stable: false);
      final config = File('${support.path}/rclone.conf')..createSync();
      SharedPreferences.setMockInitialValues({'configPath': config.path});
      final c = ProviderContainer();
      addTearDown(c.dispose);
      c.listen(engineControllerProvider, (_, _) {});
      final engine = c.read(engineControllerProvider.notifier);
      EngineUi now() => c.read(engineControllerProvider);
      Future<String> says() async =>
          (await now().client!.rpc('core/version'))['version'] as String;
      Future<void> expectStable() async {
        expect(now().phase, EnginePhase.ready);
        expect(RcloneVersion.parse(await says())!.isBeta, isFalse);
      }

      await engine.installAndStart();
      await expectStable();
      final stable = File(await _stable());
      final before = stable.lastModifiedSync();
      printOnFailure('stable: ${await says()}');

      final newest = await BetaEngines.newest();
      final steps = <String>[];
      await engine.useBeta(
        newest,
        mayRestart: () async => true,
        onStatus: steps.add,
      );
      expect(now().phase, EnginePhase.ready);
      expect(await says(), newest);
      expect((await now().client!.rpc('config/listremotes'))['remotes'], []);
      final built = await c.read(engineBuiltProvider.future);
      expect(built, isNotNull);
      // ignore: avoid_print
      print('${steps.join(' ')}\n${engineLabel(now().version, built: built)}');

      try {
        await engine.useBeta(
          'v1.77.0-beta.1.000000000',
          mayRestart: () async => true,
        );
        fail('there is no such version');
      } on BetaEngineError catch (e) {
        // ignore: avoid_print
        print(e.message);
      }
      expect(await says(), newest, reason: 'the engine was left alone');

      await engine.useStable();
      await expectStable();

      // A beta that got damaged on the disk.
      final betas = (await BetaEngines.here())!;
      await betas.choose(newest);
      File(betas.programPath(newest)).writeAsStringSync('damaged');
      await engine.switchEngineAndStart();
      await expectStable();
      expect((await betas.choice()).left, newest);
      expect(stable.lastModifiedSync(), before, reason: 'never touched');
      await now().client!.quit();
    },
    skip: Platform.environment['AIRCLONE_BETA_TEST'] == '1'
        ? false
        : 'downloads two rclones',
  );
}

Future<String> _stable() async => (await RcloneEngine.findStable())!;

/// Changing between the stable engine and a beta, and back when it fails.
@TestOn('vm')
library;

import 'dart:async';
import 'dart:io';

import 'package:airclone/src/rclone/beta_engine.dart';
import 'package:airclone/src/state/quick/quick_client.dart';
import 'package:airclone/src/state/cache_crypto.dart';
import 'package:airclone/src/state/diagnostics.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/engine_mode.dart';
import 'package:airclone/src/state/settings_controller.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/beta_harness.dart';

/// Starts when [_World.starts] says so, and reports what its file says.
class _Client implements RcloneClient {
  _Client(this.world, this.says, this.password);
  final _World world;
  final String says;
  final String? password;
  final calls = <String>[];

  @override
  Future<void> start() async {
    world.log.add('start $says');
    if (!world.starts(says, password)) throw StateError('$says cannot start');
  }

  @override
  Future<EngineStatus> status() async =>
      EngineStatus(EngineState.running, version: says);

  @override
  Future<void> quit() async => world.log.add('stop $says');

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    calls.add(method);
    return {};
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Controller extends EngineController {
  _Controller(this.world);
  final _World world;

  @override
  Future<String?> versionOf(String path) async {
    final text = File(path).readAsStringSync();
    return text.contains('broken') ? null : text;
  }

  @override
  RcloneClient programClient(
    String path, {
    String? configPath,
    String? password,
    Map<String, String> extraEnv = const {},
  }) => _Client(
    world,
    File(path).readAsStringSync().replaceFirst('rclone ', ''),
    password,
  );
}

class _World {
  bool Function(String version, String? password) starts = (_, _) => true;
  final log = <String>[];
}

/// Then that one is found, and used, instead.
bool _rcloneOnPath() =>
    Process.runSync(Platform.isWindows ? 'where' : 'which', [
      'rclone',
    ]).exitCode ==
    0;

Future<void> _waitFor(
  bool Function() condition, {
  required String what,
  Duration limit = const Duration(seconds: 30),
}) async {
  final stopwatch = Stopwatch()..start();
  while (!condition()) {
    if (stopwatch.elapsed > limit) {
      fail('Timed out waiting for $what');
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _World world;
  late ProviderContainer c;
  late Directory support;

  ProviderContainer open() {
    final c = ProviderContainer(
      overrides: [
        engineControllerProvider.overrideWith(() => _Controller(world)),
      ],
    );
    addTearDown(c.dispose);
    c.listen(engineControllerProvider, (_, _) {});
    c.listen(betaChoiceProvider, (_, _) {});
    return c;
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    fakePrograms();
    support = useSupportFolder();
    world = _World();
    c = open();
  });

  EngineController engine() => c.read(engineControllerProvider.notifier);
  EngineUi now() => c.read(engineControllerProvider);
  Future<BetaChoice> choice() => c.read(betaChoiceProvider.future);
  Future<bool> use(String version, {bool agree = true}) =>
      engine().useBeta(version, mayRestart: () async => agree);

  test('to a beta, on to a newer one, and back without internet', () async {
    serveVersions([kBeta, kNewerBeta]);
    await engine().bootstrap();
    expect(now().version, kStable);

    expect(await use(kBeta), isTrue);
    expect((now().phase, now().version), (EnginePhase.ready, kBeta));
    expect(world.log, ['start $kStable', 'stop $kStable', 'start $kBeta']);
    expect(await c.read(engineBuiltProvider.future), DateTime(2026, 12, 21));

    expect(await use(kNewerBeta), isTrue);
    expect(now().version, kNewerBeta);
    expect((await choice()).version, kNewerBeta);
    expect(Directory('${support.path}/engine-beta/$kBeta').existsSync(), false);

    serveBetas((_) => throw const SocketException('no internet'));
    await engine().useStable();
    expect((now().phase, now().version), (EnginePhase.ready, kStable));
    expect((await choice()).version, isNull);
    expect((await choice()).left, isNull);
    expect(await c.read(engineBuiltProvider.future), isNull);
  });

  test('the program named in Settings is used from the start', () async {
    final own = File('${support.path}/mine')
      ..writeAsStringSync('rclone v1.76.9');
    SharedPreferences.setMockInitialValues({'rclonePath': own.path});
    await open().read(engineControllerProvider.notifier).bootstrap();
    expect(world.log, ['start v1.76.9']);
  });

  for (final says in ['rclone v1.60.1', 'broken']) {
    test('but not one that cannot be used: "$says"', () async {
      final own = File('${support.path}/mine')..writeAsStringSync(says);
      SharedPreferences.setMockInitialValues({'rclonePath': own.path});
      c = open();
      attachGlobalDiagnostics(c.read(diagnosticsProvider.notifier));
      await engine().bootstrap();
      expect(world.log, ['start $kStable']);
      expect(now().isReady, isTrue);
      final note = c.read(diagnosticsProvider).last;
      expect(note.message, contains('rclone engine path'));

      // With nothing else to run, its own message is better than none.
      File('${support.path}/engine/$programName').deleteSync();
      c = open();
      await engine().bootstrap();
      expect(world.log.last, isNot('start $kStable'), skip: _rcloneOnPath());
    });
  }

  test('it stays the choice when Airclone starts again', () async {
    serveVersions([kBeta]);
    await use(kBeta);
    // As after an update of Airclone, with a stable engine that is newer.
    File(
      '${support.path}/engine/$programName',
    ).writeAsStringSync('rclone v1.78.0');
    c = open();
    await engine().bootstrap();
    expect(now().version, kBeta);
  });

  test('without the yes, or without the download, nothing changes', () async {
    serveVersions([kBeta]);
    await engine().bootstrap();
    expect(await use(kBeta, agree: false), isFalse);
    await expectLater(
      use('v1.77.0-beta.1.000000000'),
      throwsA(isA<BetaEngineError>()),
    );
    expect(world.log, ['start $kStable']);
    expect(now().isReady, isTrue);
    expect((await choice()).version, isNull);
  });

  test('a beta that does not start is given up, and it says so', () async {
    serveVersions([kBeta]);
    attachGlobalDiagnostics(c.read(diagnosticsProvider.notifier));
    await engine().bootstrap();
    world.starts = (version, _) => version == kStable;
    expect(await use(kBeta), isTrue);
    expect((now().phase, now().version), (EnginePhase.ready, kStable));
    final it = await choice();
    expect((it.version, it.left, it.told), (null, kBeta, false));
    expect(it.why, contains('cannot start'));
    expect(
      c.read(diagnosticsProvider).last.message,
      contains('1.77.0 beta 10947'),
    );
  });

  test('so is one that is gone or damaged when Airclone starts', () async {
    serveVersions([kBeta]);
    for (final harm in <void Function(File)>[
      (f) => f.deleteSync(),
      (f) => f.writeAsStringSync('broken'),
      (f) => f.writeAsStringSync('rclone $kNewerBeta'),
    ]) {
      await use(kBeta);
      expect(now().version, kBeta);
      harm(File('${support.path}/engine-beta/$kBeta/$programName'));
      world.log.clear();
      c = open();
      await engine().bootstrap();
      expect(world.log, ['start $kStable']);
      expect(now().isReady, isTrue);
      expect((await choice()).left, kBeta);
    }
  });

  test('and one that is older than Airclone needs', () async {
    const old = 'v1.70.0-beta.8000.0123456789';
    final file = File('${support.path}/engine-beta/$old/$programName')
      ..createSync(recursive: true);
    file.writeAsStringSync('rclone $old');
    await (await BetaEngines.here())!.choose(old);
    await engine().bootstrap();
    expect(now().version, kStable);
    expect((await choice()).left, old);
  });

  test('a wrong password is not the fault of the beta', () async {
    serveVersions([kBeta]);
    await use(kBeta);
    world.starts = (_, password) => password == 'right';
    await engine().unlockAndStart('wrong');
    expect(now().phase, EnginePhase.needsPassword);
    expect((await choice()).version, kBeta);
    await engine().unlockAndStart('right');
    expect((now().phase, now().version), (EnginePhase.ready, kBeta));
  });

  test('the config stays unlocked across a change', () async {
    serveVersions([kBeta]);
    world.starts = (_, password) => password == 'right';
    await engine().bootstrap();
    await engine().unlockAndStart('right');
    await use(kBeta);
    expect((now().phase, now().version), (EnginePhase.ready, kBeta));
    await engine().useStable();
    expect((now().phase, now().version), (EnginePhase.ready, kStable));
    expect(c.read(cachePassphraseProvider), 'right');
  });

  test('when nothing starts any more, the old choice comes back', () async {
    serveVersions([kBeta]);
    await engine().bootstrap();
    world.starts = (_, _) => false;
    await expectLater(use(kBeta), throwsA(isA<BetaEngineError>()));
    expect((await choice()).version, isNull);
    expect((await choice()).left, isNull);
  });

  test('a beta that stops twice in a minute is given up', () async {
    serveVersions([kBeta]);
    await use(kBeta);
    final first = now().client!;
    engine().engineDied(first);
    await _waitFor(() {
      final ui = now();
      return ui.phase == EnginePhase.ready &&
          ui.version == kBeta &&
          ui.client != null &&
          engineBehind(ui.client!) != engineBehind(first);
    }, what: 'the first beta restart');
    await pumpEventQueue();
    expect(now().version, kBeta, reason: 'once can happen');

    const waiting = 'waiting for the beta to be given up';
    c.read(engineRestartNoteProvider.notifier).state = waiting;
    final noteChanged = Completer<void>();
    final notes = c.listen(engineRestartNoteProvider, (_, next) {
      if (next != waiting && !noteChanged.isCompleted) noteChanged.complete();
    });
    addTearDown(notes.close);

    final second = now().client!;
    engine().engineDied(second);
    await noteChanged.future.timeout(const Duration(seconds: 30));
    await _waitFor(() {
      final ui = now();
      return ui.phase == EnginePhase.ready &&
          ui.version == kStable &&
          ui.client != null &&
          engineBehind(ui.client!) != engineBehind(second);
    }, what: 'the beta to be given up');
    expect((now().phase, now().version), (EnginePhase.ready, kStable));
    expect((await choice()).why, contains('twice'));
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('drives are disconnected before the engine stops', () async {
    serveVersions([kBeta]);
    await engine().bootstrap();
    final before = engineBehind(now().client!) as _Client;
    await use(kBeta);
    expect(before.calls, contains('mount/unmountall'));
  });

  test('In-process without its library keeps the beta', () async {
    serveVersions([kBeta]);
    await use(kBeta);
    await c
        .read(settingsControllerProvider.notifier)
        .setEngineMode(EngineMode.inProcess);
    expect(librcloneLibraryAvailable(), isFalse);
    await engine().switchEngineAndStart();
    expect(now().version, kBeta);
  });
}

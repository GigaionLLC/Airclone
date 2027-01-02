/// The rclone version choice for the engine inside the app (librclone): one
/// library per process, restart needed, crash fallback, mayStart before every
/// open, and the same choice for scheduled/headless runs.
@TestOn('vm')
@Timeout(Duration(minutes: 3))
library;

import 'dart:convert';
import 'dart:io';

import 'package:airclone/src/headless/headless_runner.dart';
import 'package:airclone/src/rclone/beta_engine.dart';
import 'package:airclone/src/rclone/bundled_engine_source.dart';
import 'package:airclone/src/rclone/engine_version_source.dart';
import 'package:airclone/src/rclone/engine_versions.dart';
import 'package:airclone/src/rclone/program_hash.dart';
import 'package:airclone/src/rclone/startup_probe_memory.dart';
import 'package:airclone/src/state/diagnostics.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/engine_mode.dart';
import 'package:airclone/src/state/mount_controller.dart';
import 'package:airclone/src/ui/beta_engine_section.dart';
import 'package:airclone/src/ui/settings_screen.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/beta_harness.dart';
import 'support/older_download_harness.dart';

const _livingPid = 424242;
const _deadPid = 111111;

class _World {
  bool libraryHere = true;
  EngineVersionSource? source;
  String currentPath = '';
  String currentSha = '';
  final versions = <String, String>{};
  final probes = <String>[];
  final starts = <String>[];
  final programs = <String>[];
  final rpcs = <(String, String, String)>[];
  final failStarts = <String>{};
  final failProbes = <String>{};
  String? expectedPassword;
  int probeClients = 0;
  int libraryClients = 0;
  Future<void> Function(String kind, String path)? onStart;

  String versionFor(String path) =>
      versions[path] ?? currentEngineVersion.version;
}

class _FakeClient implements RcloneClient {
  _FakeClient(this.world, this.path, this.kind, this.password);
  final _World world;
  final String path;
  final String kind;
  final String? password;

  @override
  Future<void> start() async {
    await world.onStart?.call(kind, path);
    if (kind == 'probe' && world.failProbes.contains(path)) {
      throw StateError('probe cannot open');
    }
    if (kind != 'probe' && world.failStarts.contains(path)) {
      throw StateError('cannot open');
    }
    if (kind != 'probe' &&
        world.expectedPassword != null &&
        password != world.expectedPassword) {
      throw StateError('unable to decrypt configuration');
    }
    if (kind == 'probe') {
      world.probes.add(path);
    } else if (kind == 'library') {
      world.starts.add(path);
    } else if (kind == 'program') {
      world.programs.add(path);
    }
  }

  @override
  Future<EngineStatus> status() async =>
      EngineStatus(EngineState.running, version: world.versionFor(path));

  @override
  Future<void> quit() async {}

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    world.rpcs.add((kind, path, method));
    return {};
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TestController extends EngineController {
  _TestController(this.world, this.pidValue, this.startedValue);
  final _World world;
  final int pidValue;
  final int startedValue;

  @override
  int get processId => pidValue;

  @override
  int get processStartedAt => startedValue;

  @override
  bool get libraryHere => world.libraryHere;

  @override
  String get currentLibraryPath => world.currentPath;

  @override
  RcloneClient libraryClient(
    String path, {
    String? configPath,
    String? password,
    String? previewCacheDir,
    LibrcloneEngine? engine,
  }) {
    world.libraryClients++;
    return _FakeClient(world, path, 'library', password);
  }

  @override
  RcloneClient probeClient(String path) {
    world.probeClients++;
    return _FakeClient(world, path, 'probe', null);
  }

  @override
  RcloneClient programClient(
    String path, {
    String? configPath,
    String? password,
    Map<String, String> extraEnv = const {},
  }) => _FakeClient(world, path, 'program', password);

  @override
  Future<String?> versionOf(String path) async {
    try {
      final text = File(path).readAsStringSync();
      return text.contains('broken') ? null : text;
    } catch (_) {
      return null;
    }
  }
}

Future<void> _waitFor(
  bool Function() condition, {
  required String what,
  Duration limit = const Duration(seconds: 30),
}) async {
  final stopwatch = Stopwatch()..start();
  while (!condition()) {
    if (stopwatch.elapsed > limit) fail('Timed out waiting for $what');
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final originalHashOf = BetaEngines.hashOf;
  final originalSource = BetaEngines.platformSource;

  late Directory root;
  late _World world;
  late Directory support;
  late String stableProgram;

  ({String path, String sha256}) writeLib(String name, String version) {
    final text = 'library $version $name';
    final file = File('${root.path}/$name')..writeAsStringSync(text);
    final sha = sha256.convert(utf8.encode(text)).toString();
    world.versions[file.path] = version;
    return (path: file.path, sha256: sha);
  }

  Future<void> setChoiceSeries(PinnedEngineVersion pin) async {
    final engines = await BetaEngines.here();
    expect(engines, isNotNull);
    await engines!.chooseSeries(pin.series);
  }

  Future<BetaChoice> choice() async =>
      await (await BetaEngines.here())!.choice();

  ProviderContainer open(
    int pid,
    int started, {
    List<Override> overrides = const [],
  }) {
    final c = ProviderContainer(
      overrides: [
        engineControllerProvider.overrideWith(
          () => _TestController(world, pid, started),
        ),
        ...overrides,
      ],
    );
    addTearDown(c.dispose);
    c.listen(engineControllerProvider, (_, _) {});
    c.listen(betaChoiceProvider, (_, _) {});
    return c;
  }

  EngineUi ui(ProviderContainer c) => c.read(engineControllerProvider);
  EngineController engine(ProviderContainer c) =>
      c.read(engineControllerProvider.notifier);

  setUp(() {
    EngineController.backgroundTask = false;
    SharedPreferences.setMockInitialValues({'engineMode': 'inProcess'});
    fakePrograms();
    support = useSupportFolder();
    root = Directory.systemTemp.createTempSync('airclone-choice-');
    addTearDown(() {
      try {
        root.deleteSync(recursive: true);
      } catch (_) {}
    });
    world = _World();
    final current = writeLib('librclone-current', currentEngineVersion.version);
    world.currentPath = current.path;
    world.currentSha = current.sha256;
    stableProgram = '${support.path}/engine/$programName';
    world.versions[stableProgram] = currentEngineVersion.version;
    BetaEngines.hashOf = (path) async {
      try {
        return sha256.convert(File(path).readAsBytesSync()).toString();
      } catch (_) {
        return null;
      }
    };
    BetaEngines.platformSource = () => world.source;
    StartupProbeMemory.processAliveCheck = (attempt, _, _) async =>
        attempt.pid == _livingPid;
  });

  tearDown(() {
    BetaEngines.hashOf = originalHashOf;
    BetaEngines.platformSource = originalSource;
    StartupProbeMemory.processAliveCheck = null;
    EngineController.backgroundTask = false;
    EngineController.unattended = false;
    // ignore: invalid_use_of_visible_for_testing_member
    ProgramHashes.forget();
  });

  BundledEngineSource libraryList({
    Map<String, ({String path, String sha256})> extra = const {},
  }) => BundledEngineSource.libraries({
    currentEngineVersion.version: (
      path: world.currentPath,
      sha256: world.currentSha,
    ),
    ...extra,
  }, currentLibrary: world.currentPath);

  /// A direct desktop build: engines.json lists both libraries and no program.
  BundledEngineSource directSource(PinnedEngineVersion pin) {
    final sep = Platform.pathSeparator;
    final folder = Directory('${root.path}${sep}engines')..createSync();
    final oldLib = writeLib('engines${sep}librclone-1752', pin.version);
    File('${folder.path}${sep}engines.json').writeAsStringSync(
      jsonEncode({
        'engines': [
          {
            'version': currentEngineVersion.version,
            'kind': 'library',
            'sha256': world.currentSha,
          },
          {
            'version': pin.version,
            'kind': 'library',
            'file': 'librclone-1752',
            'sha256': oldLib.sha256,
          },
        ],
      }),
    );
    return BundledEngineSource(folder.path, currentLibrary: world.currentPath);
  }

  test(
    'a chosen older library runs in-process, its probe opens it and it stays '
    'chosen after a restart',
    () async {
      final pin = pinnedEngineVersions[1];
      final old = writeLib('librclone-1752', pin.version);
      world.source = libraryList(extra: {pin.version: old});
      await setChoiceSeries(pin);

      final c1 = open(1001, 11);
      await engine(c1).bootstrap();
      expect(ui(c1).phase, EnginePhase.ready, reason: ui(c1).message);
      expect(
        (ui(c1).version, ui(c1).mode),
        (pin.version, EngineMode.inProcess),
      );
      expect(world.probes, [
        old.path,
      ], reason: 'the probe opens the chosen one');
      expect(world.probes, isNot(contains(world.currentPath)));
      expect(world.starts, [old.path]);
      expect((await choice()).series, pin.series);

      final c2 = open(1002, 12);
      await engine(c2).bootstrap();
      expect(ui(c2).version, pin.version);
      expect(world.starts, [old.path, old.path]);
      expect((await choice()).series, pin.series);
    },
  );

  test('changing the library version in-process needs a restart, never opens a '
      'second library, and uses the new one at the next start', () async {
    final pin = pinnedEngineVersions[1];
    final old = writeLib('librclone-1752', pin.version);
    world.source = libraryList(extra: {pin.version: old});
    final c = open(2001, 21);
    await engine(c).bootstrap();
    expect(
      (ui(c).version, ui(c).mode),
      (currentEngineVersion.version, EngineMode.inProcess),
    );
    expect(world.starts, [world.currentPath]);

    var asked = false;
    final used = await engine(c).usePinnedStable(
      pin,
      mayRestart: () async {
        asked = true;
        return true;
      },
    );
    expect(used, isTrue);
    expect(asked, isFalse, reason: 'the running engine is not restarted');
    expect(ui(c).version, currentEngineVersion.version);
    expect(ui(c).mode, EngineMode.inProcess);
    expect(world.starts, [world.currentPath]);
    expect(world.probes, [world.currentPath]);
    final note = c.read(engineRestartNoteProvider);
    expect(note, contains(pin.version));
    expect(note, contains('after Airclone restarts'));
    expect((await choice()).series, pin.series);

    final c2 = open(2002, 22);
    await engine(c2).bootstrap();
    expect(ui(c2).version, pin.version);
    expect(world.starts, [world.currentPath, old.path]);
    expect(world.probes.last, old.path);
    expect(c2.read(engineRestartNoteProvider), isNull);
    expect((await choice()).series, pin.series);
  });

  test(
    'going back to the running library before a restart drops the note',
    () async {
      final pin = pinnedEngineVersions[1];
      final old = writeLib('librclone-1752', pin.version);
      world.source = libraryList(extra: {pin.version: old});
      final c = open(2101, 31);
      await engine(c).bootstrap();
      await engine(c).usePinnedStable(pin, mayRestart: () async => true);
      expect(c.read(engineRestartNoteProvider), isNotNull);
      expect((await choice()).series, pin.series);

      await engine(c).useStable();
      expect(c.read(engineRestartNoteProvider), isNull);
      expect((await choice()).series, isNull);
      expect(ui(c).version, currentEngineVersion.version);
      expect(world.starts, [world.currentPath]);
    },
  );

  test(
    'in-process to program, and back to the same open library, happen at once',
    () async {
      SharedPreferences.setMockInitialValues({
        'engineMode': 'inProcess',
        'configPath': '${support.path}/rclone.conf',
      });
      File('${support.path}/rclone.conf').writeAsStringSync('[a]\n');
      world.source = libraryList();
      final c = open(2201, 41);
      await engine(c).bootstrap();
      expect(ui(c).mode, EngineMode.inProcess);
      expect(world.starts, [world.currentPath]);

      expect(
        await engine(
          c,
        ).changeEngineMode(EngineMode.binary, mayRestart: () async => true),
        isTrue,
      );
      expect(ui(c).mode, EngineMode.binary);
      expect(world.programs, [stableProgram]);
      expect(world.starts, [world.currentPath]);

      expect(
        await engine(
          c,
        ).changeEngineMode(EngineMode.inProcess, mayRestart: () async => true),
        isTrue,
      );
      expect(ui(c).mode, EngineMode.inProcess);
      expect(world.starts, [world.currentPath, world.currentPath]);
      expect(c.read(engineRestartNoteProvider), isNull);
    },
  );

  test('no library open yet: going to in-process happens at once', () async {
    SharedPreferences.setMockInitialValues({
      'engineMode': 'binary',
      'configPath': '${support.path}/rclone.conf',
    });
    File('${support.path}/rclone.conf').writeAsStringSync('[a]\n');
    world.source = libraryList();
    final c = open(2301, 51);
    await engine(c).bootstrap();
    expect(ui(c).mode, EngineMode.binary);
    expect(world.starts, isEmpty);

    var asked = 0;
    expect(
      await engine(c).changeEngineMode(
        EngineMode.inProcess,
        mayRestart: () async {
          asked++;
          return true;
        },
      ),
      isTrue,
    );
    expect(asked, 1);
    expect(ui(c).mode, EngineMode.inProcess);
    expect(world.starts, [world.currentPath]);
    expect(c.read(engineRestartNoteProvider), isNull);
  });

  test(
    'mayStart is asked before the probe and before the start open a library',
    () async {
      world.source = BundledEngineSource.libraries({
        currentEngineVersion.version: (
          path: world.currentPath,
          sha256: '0' * 64,
        ),
      }, currentLibrary: world.currentPath);
      final c = open(3001, 61);
      await engine(c).bootstrap();
      expect(ui(c).phase, EnginePhase.error);
      expect(ui(c).message, kLibraryDamaged);
      expect(world.probeClients, 0);
      expect(world.libraryClients, 0);
      expect(world.probes, isEmpty);
      expect(world.starts, isEmpty);
    },
  );

  test(
    'a chosen library with the wrong hash is reported once, is never opened, '
    'and 1.76.1 runs',
    () async {
      final pin = pinnedEngineVersions[1];
      final old = writeLib('librclone-1752', pin.version);
      world.source = BundledEngineSource.libraries({
        currentEngineVersion.version: (
          path: world.currentPath,
          sha256: world.currentSha,
        ),
        pin.version: (path: old.path, sha256: '0' * 64),
      }, currentLibrary: world.currentPath);
      await setChoiceSeries(pin);

      final c1 = open(3101, 71);
      attachGlobalDiagnostics(c1.read(diagnosticsProvider.notifier));
      await engine(c1).bootstrap();
      expect(ui(c1).phase, EnginePhase.ready, reason: ui(c1).message);
      expect(ui(c1).version, currentEngineVersion.version);
      expect(world.probes, [world.currentPath]);
      expect(world.probes, isNot(contains(old.path)));
      expect(world.starts, [world.currentPath]);
      final after = await choice();
      expect((after.series, after.left), (null, pin.version));
      expect(
        after.why,
        contains('missing or damaged in this copy of Airclone'),
      );
      expect(after.why, contains(currentEngineVersion.version));
      final warnings = c1
          .read(diagnosticsProvider)
          .where((e) => e.area == 'engine' && e.level == DiagLevel.warning)
          .toList();
      expect(warnings, hasLength(1));
      expect(warnings.single.detail, isNot(contains('\n')));

      final c2 = open(3102, 72);
      attachGlobalDiagnostics(c2.read(diagnosticsProvider.notifier));
      await engine(c2).bootstrap();
      expect(ui(c2).version, currentEngineVersion.version);
      expect((await choice()).left, pin.version);
      expect(
        c2
            .read(diagnosticsProvider)
            .where((e) => e.area == 'engine' && e.level == DiagLevel.warning),
        isEmpty,
        reason: 'reported once, not every start',
      );
    },
  );

  test('a crash marker is written before opening; the first leftover is tried '
      'again, the second falls back to 1.76.1 with a message', () async {
    final pin = pinnedEngineVersions[1];
    final old = writeLib('librclone-1752', pin.version);
    world.source = libraryList(extra: {pin.version: old});
    await setChoiceSeries(pin);

    // A normal start writes its marker before open and clears it when ready.
    var seen = <StartupAttempt>[];
    world.onStart = (kind, path) async {
      if (kind == 'library' && path == old.path) {
        seen = [
          for (final e in await StartupProbeMemory(
            await SharedPreferences.getInstance(),
          ).attempts())
            e.attempt,
        ];
      }
    };
    final c0 = open(4001, 81);
    await engine(c0).bootstrap();
    expect(ui(c0).version, pin.version);
    expect(seen, hasLength(1));
    expect((seen.single.pid, seen.single.startedAt), (4001, 81));
    expect(
      (seen.single.kind, seen.single.version, seen.single.path),
      ('library', pin.version, old.path),
    );
    expect(seen.single.failures, 1);
    expect(
      await StartupProbeMemory(
        await SharedPreferences.getInstance(),
      ).attempts(),
      isEmpty,
    );

    // First dead leftover: try the same version once more (2nd attempt).
    final memory = StartupProbeMemory(await SharedPreferences.getInstance());
    await memory.starting(
      StartupAttempt(
        pid: _deadPid,
        startedAt: 1,
        kind: 'library',
        version: pin.version,
        path: old.path,
        failures: 1,
      ),
    );
    seen = <StartupAttempt>[];
    world.onStart = (kind, path) async {
      if (kind == 'library' && path == old.path) {
        seen = [
          for (final e in await StartupProbeMemory(
            await SharedPreferences.getInstance(),
          ).attempts())
            e.attempt,
        ];
      }
    };
    final c1 = open(4002, 82);
    await engine(c1).bootstrap();
    expect(ui(c1).version, pin.version);
    expect(seen.single.pid, 4002);
    expect(seen.single.failures, 2);
    expect((await choice()).series, pin.series);

    // Second dead leftover in a row: 1.76.1 runs and the choice says why.
    await StartupProbeMemory(await SharedPreferences.getInstance()).starting(
      StartupAttempt(
        pid: _deadPid,
        startedAt: 2,
        kind: 'library',
        version: pin.version,
        path: old.path,
        failures: 2,
      ),
    );
    world.onStart = null;
    final c2 = open(4003, 83);
    await engine(c2).bootstrap();
    expect(ui(c2).phase, EnginePhase.ready, reason: ui(c2).message);
    expect(ui(c2).version, currentEngineVersion.version);
    expect(world.starts.last, world.currentPath);
    expect(world.probes.last, world.currentPath);
    final it = await choice();
    expect((it.series, it.left), (null, pin.version));
    expect(it.why, kEngineDidNotStart);
    expect('${betaGivenUpText(it)} ${it.why}', contains('did not start'));
    expect(
      await StartupProbeMemory(
        await SharedPreferences.getInstance(),
      ).attempts(),
      isEmpty,
    );

    // The choice is still there to be chosen again and clears the message.
    await setChoiceSeries(pin);
    expect((await choice()).left, isNull);
  });

  test(
    'a dead marker for 1.76.1 itself is never counted into a loop',
    () async {
      world.source = libraryList();
      final memory = StartupProbeMemory(await SharedPreferences.getInstance());
      await memory.starting(
        const StartupAttempt(
          pid: _deadPid,
          startedAt: 4,
          kind: 'library',
          version: 'v1.76.1',
          path: '',
          failures: 2,
        ),
      );
      final c = open(4051, 85);
      await engine(c).bootstrap();
      expect(ui(c).phase, EnginePhase.ready, reason: ui(c).message);
      expect(ui(c).version, currentEngineVersion.version);
      expect(ui(c).mode, EngineMode.inProcess);
      final it = await choice();
      expect((it.series, it.left), (null, null));
      expect(await memory.attempts(), isEmpty);
    },
  );

  test(
    'a living process marker is not taken as a crash and not cleared',
    () async {
      final pin = pinnedEngineVersions[1];
      final old = writeLib('librclone-1752', pin.version);
      world.source = libraryList(extra: {pin.version: old});
      await setChoiceSeries(pin);
      final memory = StartupProbeMemory(await SharedPreferences.getInstance());
      await memory.starting(
        StartupAttempt(
          pid: _livingPid,
          startedAt: 99,
          kind: 'library',
          version: pin.version,
          path: old.path,
          failures: 2,
        ),
      );
      final c = open(4101, 91);
      await engine(c).bootstrap();
      expect(ui(c).phase, EnginePhase.ready, reason: ui(c).message);
      expect(
        ui(c).version,
        pin.version,
        reason: 'living marker is not a crash',
      );
      expect(world.starts, [old.path]);
      final attempts = await memory.attempts();
      expect(attempts.map((e) => e.attempt.pid), [_livingPid]);
      expect(attempts.single.attempt.startedAt, 99);
    },
  );

  test('a background start writes no marker before the engine opens', () async {
    final pin = pinnedEngineVersions[1];
    final old = writeLib('librclone-1752', pin.version);
    world.source = libraryList(extra: {pin.version: old});
    await setChoiceSeries(pin);
    var seenAtStart = <StartupAttempt>[];
    world.onStart = (kind, path) async {
      if (kind == 'library' && path == old.path) {
        seenAtStart = [
          for (final e in await StartupProbeMemory(
            await SharedPreferences.getInstance(),
          ).attempts())
            e.attempt,
        ];
      }
    };
    EngineController.backgroundTask = true;
    final c = open(4191, 99);
    await engine(c).bootstrap();
    expect(ui(c).phase, EnginePhase.ready, reason: ui(c).message);
    expect(ui(c).version, pin.version);
    expect(
      seenAtStart,
      isEmpty,
      reason: 'a background wake leaves no marker until the engine opened',
    );
    expect(
      await StartupProbeMemory(
        await SharedPreferences.getInstance(),
      ).attempts(),
      isEmpty,
    );
  });

  test('a background start does not count or clear a dead marker', () async {
    final pin = pinnedEngineVersions[1];
    final old = writeLib('librclone-1752', pin.version);
    world.source = libraryList(extra: {pin.version: old});
    await setChoiceSeries(pin);
    final memory = StartupProbeMemory(await SharedPreferences.getInstance());
    final deadKey = await memory.starting(
      StartupAttempt(
        pid: _deadPid,
        startedAt: 1,
        kind: 'library',
        version: pin.version,
        path: old.path,
        failures: 2,
      ),
    );
    EngineController.backgroundTask = true;
    final c = open(4192, 100);
    await engine(c).bootstrap();
    expect(ui(c).phase, EnginePhase.ready, reason: ui(c).message);
    expect(ui(c).version, pin.version);
    expect((await choice()).series, pin.series);
    expect((await memory.attempts()).map((e) => e.key), [deadKey]);
  });

  test(
    'a chosen library that cannot be opened falls back to 1.76.1 on the next '
    'start with the message',
    () async {
      final pin = pinnedEngineVersions[1];
      final old = writeLib('librclone-1752', pin.version);
      world.source = libraryList(extra: {pin.version: old});
      await setChoiceSeries(pin);
      world.failStarts.add(old.path);
      final c1 = open(4201, 101);
      await engine(c1).bootstrap();
      expect(ui(c1).phase, EnginePhase.error);
      expect(ui(c1).message, contains('did not start'));
      expect(ui(c1).message, contains(currentEngineVersion.version));
      final after = await choice();
      expect((after.series, after.left), (null, pin.version));
      expect(after.why, kEngineDidNotStart);
      expect(
        await StartupProbeMemory(
          await SharedPreferences.getInstance(),
        ).attempts(),
        isEmpty,
        reason: 'a caught error left no crash marker',
      );

      world.failStarts.clear();
      final c2 = open(4202, 102);
      await engine(c2).bootstrap();
      expect(ui(c2).phase, EnginePhase.ready, reason: ui(c2).message);
      expect(ui(c2).version, currentEngineVersion.version);
      expect(world.starts.last, world.currentPath);
      expect((await choice()).left, pin.version);
    },
  );

  test('auto: a chosen program that cannot start stays chosen in-process when '
      'its library is here', () async {
    final pin = pinnedEngineVersions[1];
    final folder = Directory('${root.path}/engines')..createSync();
    final program = File('${folder.path}/rclone-1.75.2')
      ..writeAsStringSync('rclone ${pin.version}');
    world.versions[program.path] = pin.version;
    Future<String> sha(File f) async =>
        sha256.convert(await f.readAsBytes()).toString();
    final oldLib = writeLib('librclone-1752', pin.version);
    final libFile = File('${folder.path}/librclone-1.75.2')
      ..writeAsStringSync(File(oldLib.path).readAsStringSync());
    world.versions[libFile.path] = pin.version;
    File('${folder.path}/engines.json').writeAsStringSync(
      jsonEncode({
        'engines': [
          {
            'version': pin.version,
            'kind': 'program',
            'file': 'rclone-1.75.2',
            'sha256': await sha(program),
          },
          {
            'version': pin.version,
            'kind': 'library',
            'file': 'librclone-1.75.2',
            'sha256': await sha(libFile),
          },
          {
            'version': currentEngineVersion.version,
            'kind': 'library',
            'sha256': world.currentSha,
          },
        ],
      }),
    );
    world.source = BundledEngineSource(
      folder.path,
      currentLibrary: world.currentPath,
    );
    SharedPreferences.setMockInitialValues({
      'engineMode': 'auto',
      'configPath': '${support.path}/rclone.conf',
    });
    File('${support.path}/rclone.conf').writeAsStringSync('[a]\n');
    await setChoiceSeries(pin);
    world.failStarts.add(program.path);

    final c = open(4301, 111);
    await engine(c).bootstrap();
    expect(ui(c).phase, EnginePhase.ready, reason: ui(c).message);
    expect((ui(c).version, ui(c).mode), (pin.version, EngineMode.inProcess));
    expect(world.starts, [libFile.path]);
    expect((await choice()).series, pin.series);
    expect(c.read(engineRestartNoteProvider), isNull);
  });

  test(
    'auto: when the chosen program fails and its library is missing, it says '
    'which version runs instead',
    () async {
      final pin = pinnedEngineVersions[1];
      final folder = Directory('${root.path}/engines')..createSync();
      final program = File('${folder.path}/rclone-1.75.2')
        ..writeAsStringSync('rclone ${pin.version}');
      world.versions[program.path] = pin.version;
      final sha = sha256.convert(await program.readAsBytes()).toString();
      File('${folder.path}/engines.json').writeAsStringSync(
        jsonEncode({
          'engines': [
            {
              'version': pin.version,
              'kind': 'program',
              'file': 'rclone-1.75.2',
              'sha256': sha,
            },
          ],
        }),
      );
      world.source = BundledEngineSource(
        folder.path,
        currentLibrary: world.currentPath,
      );
      SharedPreferences.setMockInitialValues({
        'engineMode': 'auto',
        'configPath': '${support.path}/rclone.conf',
      });
      File('${support.path}/rclone.conf').writeAsStringSync('[a]\n');
      await setChoiceSeries(pin);
      world.failStarts.add(program.path);

      final c = open(4401, 121);
      await engine(c).bootstrap();
      expect(ui(c).phase, EnginePhase.ready, reason: ui(c).message);
      expect(
        (ui(c).version, ui(c).mode),
        (currentEngineVersion.version, EngineMode.binary),
      );
      expect(world.programs.last, stableProgram);
      final it = await choice();
      expect((it.series, it.left), (null, pin.version));
      expect(
        it.why,
        contains('rclone ${currentEngineVersion.version} runs instead'),
      );
    },
  );

  test(
    'auto: when the program cannot run, 1.76.1 library runs in-process and is named',
    () async {
      SharedPreferences.setMockInitialValues({
        'engineMode': 'auto',
        'configPath': '${support.path}/rclone.conf',
      });
      File('${support.path}/rclone.conf').writeAsStringSync('[a]\n');
      world.source = libraryList();
      world.failStarts.add(stableProgram);
      final c = open(4501, 131);
      attachGlobalDiagnostics(c.read(diagnosticsProvider.notifier));
      await engine(c).bootstrap();
      expect(ui(c).phase, EnginePhase.ready, reason: ui(c).message);
      expect(
        (ui(c).version, ui(c).mode),
        (currentEngineVersion.version, EngineMode.inProcess),
      );
      expect(world.starts, [world.currentPath]);
      final notice = c.read(diagnosticsProvider).last;
      expect(notice.area, 'engine');
      expect(notice.message, contains(currentEngineVersion.version));
      expect(notice.message, contains('in-process'));
    },
  );

  test('a chosen older program changes at once in the program kind', () async {
    final pin = pinnedEngineVersions[1];
    final folder = Directory('${root.path}/engines')..createSync();
    final program = File('${folder.path}/rclone-1.75.2')
      ..writeAsStringSync('rclone ${pin.version}');
    world.versions[program.path] = pin.version;
    final sha = sha256.convert(await program.readAsBytes()).toString();
    File('${folder.path}/engines.json').writeAsStringSync(
      jsonEncode({
        'engines': [
          {
            'version': pin.version,
            'kind': 'program',
            'file': 'rclone-1.75.2',
            'sha256': sha,
          },
        ],
      }),
    );
    world.source = BundledEngineSource(
      folder.path,
      currentLibrary: world.currentPath,
    );
    SharedPreferences.setMockInitialValues({
      'engineMode': 'binary',
      'configPath': '${support.path}/rclone.conf',
    });
    File('${support.path}/rclone.conf').writeAsStringSync('[a]\n');
    final c = open(4301, 140);
    await engine(c).bootstrap();
    expect(ui(c).mode, EngineMode.binary);
    expect(ui(c).version, currentEngineVersion.version);

    var asked = false;
    expect(
      await engine(c).usePinnedStable(
        pin,
        mayRestart: () async {
          asked = true;
          return true;
        },
      ),
      isTrue,
    );
    expect(asked, isTrue);
    expect(ui(c).phase, EnginePhase.ready, reason: ui(c).message);
    expect((ui(c).version, ui(c).mode), (pin.version, EngineMode.binary));
    expect(world.programs.last, program.path);
    expect(c.read(engineRestartNoteProvider), isNull);
    expect((await choice()).series, pin.series);
  });

  test(
    'a wrong password and a too old version clear the start marker',
    () async {
      final pin = pinnedEngineVersions[1];
      final old = writeLib('librclone-1752', pin.version);
      world.source = libraryList(extra: {pin.version: old});
      await setChoiceSeries(pin);
      final memory = StartupProbeMemory(await SharedPreferences.getInstance());
      final c = open(6001, 151);
      await engine(c).bootstrap();
      expect(ui(c).phase, EnginePhase.ready, reason: ui(c).message);
      world.expectedPassword = 'right';
      await engine(c).unlockAndStart('wrong');
      expect(ui(c).phase, EnginePhase.needsPassword);
      expect(ui(c).message, 'Wrong password, try again');
      expect(await memory.attempts(), isEmpty, reason: 'not a crash');

      await engine(c).unlockAndStart('right');
      expect(ui(c).phase, EnginePhase.ready, reason: ui(c).message);
      expect(await memory.attempts(), isEmpty);

      // A version too old is an error that returned to us, not a crash.
      world.expectedPassword = null;
      world.versions[old.path] = 'v1.70.0';
      final c2 = open(6002, 152);
      await engine(c2).bootstrap();
      expect(ui(c2).phase, EnginePhase.error);
      expect(ui(c2).message, contains('older than the minimum'));
      expect(await memory.attempts(), isEmpty);
    },
  );

  test('old dead markers and their lock files are cleaned up', () async {
    world.source = libraryList();
    final memory = StartupProbeMemory(await SharedPreferences.getInstance());
    final old = StartupAttempt(
      pid: _deadPid,
      startedAt: 7,
      kind: 'library',
      version: pinnedEngineVersions[1].version,
      path: '${root.path}/gone',
      createdAt:
          StartupProbeMemory.now().microsecondsSinceEpoch -
          const Duration(hours: 2).inMicroseconds,
    );
    await memory.starting(old);
    final lock = File(StartupProbeMemory.lockPathFor(old.key))
      ..writeAsStringSync('');
    final c = open(6101, 161);
    await engine(c).bootstrap();
    expect(ui(c).phase, EnginePhase.ready, reason: ui(c).message);
    expect(await memory.attempts(), isEmpty);
    expect(lock.existsSync(), isFalse);
  });

  test(
    'headless and scheduled runs use the same choice and fallback',
    () async {
      final pin = pinnedEngineVersions[1];
      final old = writeLib('librclone-1752', pin.version);
      world.source = libraryList(extra: {pin.version: old});
      await setChoiceSeries(pin);
      final c1 = open(5001, 141);
      expect(await startEngineUnattended(c1), isNull);
      expect(ui(c1).version, pin.version);
      expect(world.starts, [old.path]);
      expect((await choice()).series, pin.series);

      // A headless run after two crashes goes back to 1.76.1 and carries the
      // message for the background log.
      final memory = StartupProbeMemory(await SharedPreferences.getInstance());
      await memory.starting(
        StartupAttempt(
          pid: _deadPid,
          startedAt: 3,
          kind: 'library',
          version: pin.version,
          path: old.path,
          failures: 2,
        ),
      );
      final c2 = open(5002, 142);
      expect(await startEngineUnattended(c2), isNull);
      expect(ui(c2).version, currentEngineVersion.version);
      final after = await choice();
      expect((after.series, after.left), (null, pin.version));
      expect(
        '${betaGivenUpText(after)} ${after.why}',
        contains('did not start'),
      );
    },
  );

  test(
    'a 1.5.0 choice of 1.74.4 falls back in program mode and says why once',
    () async {
      final current = currentEngineVersion.version;
      final config = File('${support.path}/rclone.conf')
        ..writeAsStringSync('[cloud]\ntype = local\n');
      SharedPreferences.setMockInitialValues({
        'engineMode': 'binary',
        'themeMode': 'dark',
        'configPath': config.path,
      });
      world.source = libraryList();
      final choiceFile = File('${support.path}/engine-beta/choice.json')
        ..createSync(recursive: true)
        ..writeAsStringSync('{"series":"v1.74","agreed":true}');

      final c = open(7001, 171);
      attachGlobalDiagnostics(c.read(diagnosticsProvider.notifier));
      await engine(c).bootstrap();
      expect(ui(c).phase, EnginePhase.ready, reason: ui(c).message);
      expect(ui(c).version, current);
      expect(ui(c).mode, EngineMode.binary);
      expect(world.programs, [stableProgram]);
      expect(world.starts, isEmpty);
      final after = await choice();
      expect((after.series, after.left), (null, 'v1.74.4'));
      expect(after.why, contains(kEngineNotIncludedInBuild));
      expect(
        after.why,
        'rclone v1.74.4 $kEngineNotIncludedInBuild, so rclone $current runs '
        'instead.',
      );
      expect(after.told, isFalse);
      expect(betaGivenUpText(after), after.why);
      expect(betaGivenUpMessage(after), after.why);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('engineMode'), 'binary');
      expect(prefs.getString('themeMode'), 'dark');
      expect(prefs.getString('configPath'), config.path);
      expect(config.readAsStringSync(), '[cloud]\ntype = local\n');
      final warnings = c
          .read(diagnosticsProvider)
          .where((e) => e.area == 'engine' && e.level == DiagLevel.warning)
          .toList();
      expect(warnings, hasLength(1));

      final c2 = open(7002, 172);
      await engine(c2).bootstrap();
      expect(ui(c2).version, current);
      expect(ui(c2).mode, EngineMode.binary);
      expect(world.programs, [stableProgram, stableProgram]);
      expect((await choice()).left, 'v1.74.4');
      expect(
        c2
            .read(diagnosticsProvider)
            .where((e) => e.area == 'engine' && e.level == DiagLevel.warning),
        isEmpty,
        reason: 'reported once, not every start',
      );
      expect(choiceFile.existsSync(), isTrue);
    },
  );

  test(
    'a desktop background run or schedule with a removed program choice uses '
    'the running version',
    () async {
      final current = currentEngineVersion.version;
      final config = File('${support.path}/rclone.conf')
        ..writeAsStringSync('[cloud]\ntype = local\n');
      world.source = libraryList();
      SharedPreferences.setMockInitialValues({
        'engineMode': 'binary',
        'themeMode': 'dark',
        'configPath': config.path,
      });
      // 1.5.0 saved the removed bundled program as the chosen series. A
      // background wake or OS schedule starts without a window and must not
      // try the deleted engines/rclone-v1.74.4 file.
      File('${support.path}/engine-beta/choice.json')
        ..createSync(recursive: true)
        ..writeAsStringSync('{"series":"v1.74","agreed":true}');
      EngineController.backgroundTask = true;

      final c = open(7006, 176);
      expect(await startEngineUnattended(c), isNull);
      expect(ui(c).phase, EnginePhase.ready, reason: ui(c).message);
      expect(ui(c).version, current);
      expect(ui(c).mode, EngineMode.binary);
      expect(world.programs, [stableProgram]);
      expect(await engine(c).program(), stableProgram);
      // A mounted drive started from here uses the engine that is running,
      // not the removed program file the choice named.
      await c
          .read(mountControllerProvider.notifier)
          .mount(fs: 'cloud:', mountPoint: 'X:');
      expect(world.rpcs.where((r) => r.$3 == 'mount/mount'), [
        ('program', stableProgram, 'mount/mount'),
      ]);
      final after = await choice();
      expect((after.series, after.left), (null, 'v1.74.4'));
      expect(after.why, contains(kEngineNotIncludedInBuild));
      expect(config.readAsStringSync(), '[cloud]\ntype = local\n');
      expect(
        (await SharedPreferences.getInstance()).getString('themeMode'),
        'dark',
      );
    },
  );

  test('a 1.5.0 choice of 1.73.5 falls back in-process and says why', () async {
    final current = currentEngineVersion.version;
    final old = writeLib('librclone-1752', olderEngineVersion.version);
    world.source = libraryList(extra: {olderEngineVersion.version: old});
    // Rewrite the choice file as 1.5.0 left it for the version this build no
    // longer carries.
    final choiceFile = File('${support.path}/engine-beta/choice.json')
      ..createSync(recursive: true)
      ..writeAsStringSync('{"series":"v1.73","agreed":true}');
    final config = File('${support.path}/rclone.conf')
      ..writeAsStringSync('[cloud]\ntype = local\n');
    SharedPreferences.setMockInitialValues({
      'engineMode': 'inProcess',
      'themeMode': 'dark',
      'configPath': config.path,
    });

    final c = open(7003, 173);
    await engine(c).bootstrap();
    expect(ui(c).phase, EnginePhase.ready, reason: ui(c).message);
    expect(ui(c).version, current);
    expect(ui(c).mode, EngineMode.inProcess);
    expect(world.starts, [world.currentPath]);
    final after = await choice();
    expect((after.series, after.left), (null, 'v1.73.5'));
    expect(
      after.why,
      'rclone v1.73.5 $kEngineNotIncludedInBuild, so rclone $current runs '
      'instead.',
    );
    expect(after.told, isFalse);
    expect(betaGivenUpText(after), after.why);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('engineMode'), 'inProcess');
    expect(prefs.getString('themeMode'), 'dark');
    expect(prefs.getString('configPath'), config.path);
    expect(config.readAsStringSync(), '[cloud]\ntype = local\n');
    final saved = jsonDecode(choiceFile.readAsStringSync()) as Map;
    expect(saved['left'], 'v1.73.5');
    expect(saved['series'], isNull);
  });

  test(
    'a choice file from another device naming an unavailable series falls back',
    () async {
      final current = currentEngineVersion.version;
      world.source = libraryList();
      SharedPreferences.setMockInitialValues({'engineMode': 'inProcess'});
      File('${support.path}/engine-beta/choice.json')
        ..createSync(recursive: true)
        ..writeAsStringSync('{"series":"v1.70"}');

      final c = open(7004, 174);
      await engine(c).bootstrap();
      expect(ui(c).phase, EnginePhase.ready, reason: ui(c).message);
      expect(ui(c).version, current);
      final after = await choice();
      expect((after.series, after.left), (null, 'v1.70'));
      expect(
        after.why,
        'rclone v1.70 $kEngineNotIncludedInBuild, so rclone $current runs '
        'instead.',
      );
      expect(after.told, isFalse);
      expect(
        (await SharedPreferences.getInstance()).getString('engineMode'),
        'inProcess',
      );
    },
  );

  test('a saved older choice on a direct build downloads in the background, '
      'keeps the running engine, and runs it on the next start', () async {
    final pin = pinnedEngineVersions[1];
    final server = OlderProgramServer()..install();
    world.source = directSource(pin);
    final downloaded = (await BetaEngines.here())!.stableProgramPath(pin);
    world.versions[downloaded] = pin.version;
    await setChoiceSeries(pin);
    final config = File('${support.path}/rclone.conf')
      ..writeAsStringSync('[cloud]\ntype = local\n');
    SharedPreferences.setMockInitialValues({
      'engineMode': 'binary',
      'configPath': config.path,
    });

    final c = open(7101, 181);
    await engine(c).bootstrap();
    final running = ui(c).client;
    expect(running, isNotNull);
    final fetch = engine(c).olderProgramFetchForTest(pin.version);
    expect(fetch, isNotNull);
    await fetch;
    await Future<void>.delayed(Duration.zero);
    expect(ui(c).phase, EnginePhase.ready, reason: ui(c).message);
    // The download runs beside the current engine; nothing restarts here.
    expect(
      (ui(c).version, ui(c).mode),
      (currentEngineVersion.version, EngineMode.binary),
    );
    expect(ui(c).client, same(running));
    expect(world.programs, [stableProgram]);
    expect(File(downloaded).readAsStringSync(), 'rclone ${pin.version}');
    expect(server.asked, hasLength(1));
    expect(
      c.read(engineRestartNoteProvider),
      'rclone ${pin.version} will be used after Airclone restarts. The '
      'engine running now is unchanged.',
    );
    var after = await choice();
    expect((after.series, after.left, after.why), (pin.series, null, null));

    // The next start uses it with no internet and asks the server nothing.
    server.offline = true;
    final before = server.asked.length;
    final c2 = open(7102, 182);
    await engine(c2).bootstrap();
    expect(ui(c2).phase, EnginePhase.ready, reason: ui(c2).message);
    expect((ui(c2).version, ui(c2).mode), (pin.version, EngineMode.binary));
    expect(world.programs.last, downloaded);
    expect(server.asked, hasLength(before));
    expect(c2.read(engineRestartNoteProvider), isNull);
    after = await choice();
    expect((after.series, after.left, after.why), (pin.series, null, null));
  });

  test(
    'a binary start offline keeps the choice, says why once and downloads it '
    'later when internet returns',
    () async {
      final pin = pinnedEngineVersions[1];
      final server = OlderProgramServer()..install();
      server.offline = true;
      world.source = directSource(pin);
      await setChoiceSeries(pin);
      final config = File('${support.path}/rclone.conf')
        ..writeAsStringSync('[cloud]\ntype = local\n');
      SharedPreferences.setMockInitialValues({
        'engineMode': 'binary',
        'configPath': config.path,
      });

      final c1 = open(7201, 191);
      attachGlobalDiagnostics(c1.read(diagnosticsProvider.notifier));
      await engine(c1).bootstrap();
      await engine(c1).olderProgramFetchForTest(pin.version);
      await Future<void>.delayed(Duration.zero);
      expect(ui(c1).phase, EnginePhase.ready, reason: ui(c1).message);
      expect(
        (ui(c1).version, ui(c1).mode),
        (currentEngineVersion.version, EngineMode.binary),
      );
      expect(world.programs, [stableProgram]);
      var it = await choice();
      expect(it.series, pin.series);
      expect(it.left, pin.version);
      expect(it.why, contains('not downloaded'));
      expect(it.why, contains('Settings > Engine'));
      expect(it.told, isFalse);
      expect(
        c1.read(diagnosticsProvider).last.message,
        contains('Settings > Engine'),
      );

      // The person was told; the choice is still remembered, not cleared.
      await (await BetaEngines.here())!.markTold();
      it = await choice();
      expect((it.series, it.left, it.told), (pin.series, pin.version, true));

      // Another offline start does not show the notice again.
      final c2 = open(7202, 192);
      await engine(c2).bootstrap();
      await engine(c2).olderProgramFetchForTest(pin.version);
      it = await choice();
      expect((it.series, it.left, it.told), (pin.series, pin.version, true));

      // Internet returns: the next start downloads it in the background,
      // keeping the running engine until the start after that.
      server.offline = false;
      final downloaded = (await BetaEngines.here())!.stableProgramPath(pin);
      world.versions[downloaded] = pin.version;
      final c3 = open(7203, 193);
      await engine(c3).bootstrap();
      final running = ui(c3).client;
      await engine(c3).olderProgramFetchForTest(pin.version);
      await Future<void>.delayed(Duration.zero);
      expect(ui(c3).phase, EnginePhase.ready, reason: ui(c3).message);
      expect(
        (ui(c3).version, ui(c3).mode),
        (currentEngineVersion.version, EngineMode.binary),
      );
      expect(ui(c3).client, same(running));
      expect(
        c3.read(engineRestartNoteProvider),
        contains('rclone ${pin.version} will be used after Airclone restarts'),
      );
      it = await choice();
      expect((it.series, it.left, it.why), (pin.series, null, null));

      // The following start runs the downloaded program, even offline.
      server.offline = true;
      final before = server.asked.length;
      final c4 = open(7204, 194);
      await engine(c4).bootstrap();
      expect(ui(c4).phase, EnginePhase.ready, reason: ui(c4).message);
      expect((ui(c4).version, ui(c4).mode), (pin.version, EngineMode.binary));
      expect(world.programs.last, downloaded);
      expect(server.asked, hasLength(before));
      expect(c4.read(engineRestartNoteProvider), isNull);
      it = await choice();
      expect((it.series, it.left, it.why), (pin.series, null, null));
    },
  );

  test('auto start offline runs the same-version in-process library and says the '
      'program is not downloaded', () async {
    final pin = pinnedEngineVersions[1];
    final server = OlderProgramServer()..install();
    server.offline = true;
    world.source = directSource(pin);
    await setChoiceSeries(pin);
    final config = File('${support.path}/rclone.conf')
      ..writeAsStringSync('[cloud]\ntype = local\n');
    SharedPreferences.setMockInitialValues({
      'engineMode': 'auto',
      'configPath': config.path,
    });
    final oldLib =
        '${root.path}${Platform.pathSeparator}engines${Platform.pathSeparator}librclone-1752';

    final c = open(7301, 201);
    await engine(c).bootstrap();
    await engine(c).olderProgramFetchForTest(pin.version);
    await Future<void>.delayed(Duration.zero);
    expect(ui(c).phase, EnginePhase.ready, reason: ui(c).message);
    expect((ui(c).version, ui(c).mode), (pin.version, EngineMode.inProcess));
    expect(world.starts, [oldLib]);
    expect(world.programs, isEmpty);
    final it = await choice();
    expect(it.series, pin.series);
    expect(it.left, pin.version);
    expect(it.why, contains('in-process copy'));
    expect(it.why, contains('Settings > Engine'));
  });

  test('Auto offline without the in-process library runs 1.76.1, keeps the '
      'choice and says how to get 1.75.2 back', () async {
    final pin = pinnedEngineVersions[1];
    final server = OlderProgramServer()..install();
    server.offline = true;
    world.source = directSource(pin);
    final sep = Platform.pathSeparator;
    File(
      '${root.path}${sep}engines${sep}librclone-1752',
    ).writeAsStringSync('damaged');
    await setChoiceSeries(pin);
    final config = File('${support.path}/rclone.conf')
      ..writeAsStringSync('[cloud]\ntype = local\n');
    SharedPreferences.setMockInitialValues({
      'engineMode': 'auto',
      'configPath': config.path,
    });
    final c = open(7351, 205);
    await engine(c).bootstrap();
    await engine(c).olderProgramFetchForTest(pin.version);
    await Future<void>.delayed(Duration.zero);
    expect(ui(c).phase, EnginePhase.ready, reason: ui(c).message);
    expect(
      (ui(c).version, ui(c).mode),
      (currentEngineVersion.version, EngineMode.binary),
    );
    final it = await choice();
    expect(it.series, pin.series);
    expect(it.left, pin.version);
    expect(it.why, contains('runs instead'));
    expect(it.why, contains('Settings > Engine'));
  });

  test(
    'choosing 1.75.2 in Auto offline throws a same-version in-process offer, '
    'and the old engine keeps running',
    () async {
      final pin = pinnedEngineVersions[1];
      final server = OlderProgramServer()..install();
      server.offline = true;
      world.source = directSource(pin);
      final config = File('${support.path}/rclone.conf')
        ..writeAsStringSync('[cloud]\ntype = local\n');
      SharedPreferences.setMockInitialValues({
        'engineMode': 'auto',
        'configPath': config.path,
      });
      final c = open(7401, 211);
      await engine(c).bootstrap();
      expect(
        (ui(c).version, ui(c).mode),
        (currentEngineVersion.version, EngineMode.binary),
      );

      Object? error;
      try {
        await engine(c).usePinnedStable(pin, mayRestart: () async => true);
      } catch (e) {
        error = e;
      }
      expect(error, isA<BetaEngineError>());
      final e = error! as BetaEngineError;
      expect(e.canUseInProcess, isTrue);
      expect(e.message, contains('server could not be reached'));
      // The old engine is still the one running and the choice is unchanged.
      expect(ui(c).phase, EnginePhase.ready);
      expect(ui(c).version, currentEngineVersion.version);
      expect(world.programs, [stableProgram]);
      expect((await choice()).series, isNull);

      final used = await engine(
        c,
      ).usePinnedLibrary(pin, mayRestart: () async => true);
      expect(used, isTrue);
      expect(ui(c).phase, EnginePhase.ready, reason: ui(c).message);
      expect((ui(c).version, ui(c).mode), (pin.version, EngineMode.inProcess));
      var chosen = await choice();
      expect(chosen.series, pin.series);
      expect(chosen.left, pin.version);
      expect(chosen.why, contains('in-process copy'));
      expect(chosen.why, contains('Settings > Engine'));
      expect(chosen.told, isTrue, reason: 'the dialog already said why');

      // Internet returns and the Settings button tries the download again.
      server.offline = false;
      final downloaded = (await BetaEngines.here())!.stableProgramPath(pin);
      world.versions[downloaded] = pin.version;
      final retried = await engine(
        c,
      ).usePinnedStable(pin, mayRestart: () async => true);
      expect(retried, isTrue);
      expect(ui(c).phase, EnginePhase.ready, reason: ui(c).message);
      expect((ui(c).version, ui(c).mode), (pin.version, EngineMode.binary));
      expect(world.programs.last, downloaded);
      chosen = await choice();
      expect(
        (chosen.series, chosen.left, chosen.why),
        (pin.series, null, null),
      );
    },
  );

  test('choosing 1.75.2 in Binary offline says to switch mode, and a wrong '
      'checksum leaves the old engine running', () async {
    final pin = pinnedEngineVersions[1];
    final server = OlderProgramServer()..install();
    server.offline = true;
    world.source = directSource(pin);
    final config = File('${support.path}/rclone.conf')
      ..writeAsStringSync('[cloud]\ntype = local\n');
    SharedPreferences.setMockInitialValues({
      'engineMode': 'binary',
      'configPath': config.path,
    });
    final c = open(7501, 221);
    await engine(c).bootstrap();
    expect(ui(c).phase, EnginePhase.ready);
    expect(ui(c).mode, EngineMode.binary);

    await expectLater(
      engine(c).usePinnedStable(pin, mayRestart: () async => true),
      throwsA(
        isA<BetaEngineError>().having(
          (e) => e.message,
          'message',
          allOf(
            contains('server could not be reached'),
            contains('Switch to Auto or In-process'),
          ),
        ),
      ),
    );
    expect(ui(c).phase, EnginePhase.ready);
    expect(
      (ui(c).version, ui(c).mode),
      (currentEngineVersion.version, EngineMode.binary),
    );
    expect(world.programs, [stableProgram]);
    expect((await choice()).series, isNull);

    // A wrong pinned program hash also changes nothing.
    server.offline = false;
    server.acceptProgram = false;
    await expectLater(
      engine(c).usePinnedStable(pin, mayRestart: () async => true),
      throwsA(
        isA<BetaEngineError>().having(
          (e) => e.message,
          'message',
          contains('program failed the pinned SHA256 check'),
        ),
      ),
    );
    expect(ui(c).phase, EnginePhase.ready);
    expect(ui(c).version, currentEngineVersion.version);
    expect(world.programs, [stableProgram]);
    expect((await choice()).series, isNull);
  });

  test(
    'unattended start never starts a download: Auto uses the in-process copy '
    'and Binary falls back to the current program with the reason',
    () async {
      final pin = pinnedEngineVersions[1];
      final server = OlderProgramServer()..install();
      world.source = directSource(pin);
      await setChoiceSeries(pin);
      final config = File('${support.path}/rclone.conf')
        ..writeAsStringSync('[cloud]\ntype = local\n');

      SharedPreferences.setMockInitialValues({
        'engineMode': 'auto',
        'configPath': config.path,
      });
      final auto = open(7601, 231);
      expect(await startEngineUnattended(auto), isNull);
      expect(
        (ui(auto).version, ui(auto).mode),
        (pin.version, EngineMode.inProcess),
      );
      expect(server.asked, isEmpty);
      expect((await choice()).series, pin.series);

      final before = server.asked.length;
      SharedPreferences.setMockInitialValues({
        'engineMode': 'binary',
        'configPath': config.path,
      });
      final binary = open(7602, 232);
      expect(await startEngineUnattended(binary), isNull);
      expect(
        (ui(binary).version, ui(binary).mode),
        (currentEngineVersion.version, EngineMode.binary),
      );
      expect(
        server.asked,
        hasLength(before),
        reason: 'headless/Web UI must not wait on a download',
      );
      final it = await choice();
      expect((it.series, it.left), (pin.series, pin.version));
      expect(it.why, contains('Settings > Engine'));
    },
  );

  test('a Web UI or headless process stays unattended when its engine dies and '
      'restarts, and makes no download request', () async {
    final pin = pinnedEngineVersions[1];
    final server = OlderProgramServer()..install();
    world.source = directSource(pin);
    await setChoiceSeries(pin);
    final config = File('${support.path}/rclone.conf')
      ..writeAsStringSync('[cloud]\ntype = local\n');
    SharedPreferences.setMockInitialValues({
      'engineMode': 'binary',
      'configPath': config.path,
    });

    final c = open(7701, 241);
    expect(await startEngineUnattended(c), isNull);
    expect(ui(c).phase, EnginePhase.ready, reason: ui(c).message);
    expect(EngineController.unattended, isTrue);
    expect(server.asked, isEmpty);

    // The engine dies and restarts by itself.
    final first = ui(c).client!;
    engine(c).engineDied(first);
    await _waitFor(
      () =>
          ui(c).phase == EnginePhase.ready &&
          ui(c).client != null &&
          !identical(ui(c).client, first),
      what: 'the unattended engine restart',
    );
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(server.asked, isEmpty);

    // A later restart/switch resolves the engine again (bootstrap): the
    // process-wide flag is still set, so no background download starts.
    await engine(c).switchEngineAndStart();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(ui(c).phase, EnginePhase.ready, reason: ui(c).message);
    expect(server.asked, isEmpty);
    expect(EngineController.unattended, isTrue);
  });

  test('every platform keeps a choice this build still carries', () async {
    final pin = olderEngineVersion;
    final old = writeLib('librclone-1752', pin.version);
    world.source = libraryList(extra: {pin.version: old});
    await setChoiceSeries(pin);
    final c = open(7005, 175);
    await engine(c).bootstrap();
    expect(ui(c).phase, EnginePhase.ready, reason: ui(c).message);
    expect(ui(c).version, pin.version);
    expect(ui(c).mode, EngineMode.inProcess);
    expect(world.starts, [old.path]);
    expect((await choice()).series, pin.series);
  });

  for (final engineMode in ['binary', 'auto']) {
    testWidgets(
      'choosing 1.75.2 through Settings reaches Now using rclone 1.75.2 '
      '($engineMode)',
      (t) async {
        final pin = olderEngineVersion;
        final server = OlderProgramServer()..install();
        world.source = directSource(pin);
        final config = File('${support.path}/rclone.conf')
          ..writeAsStringSync('[cloud]\ntype = local\n');
        final downloaded = (await BetaEngines.here())!.stableProgramPath(pin);
        world.versions[downloaded] = pin.version;
        SharedPreferences.setMockInitialValues({
          'engineMode': engineMode,
          'configPath': config.path,
        });
        final c = open(
          8101,
          301,
          overrides: [
            betaEngineAllowedProvider.overrideWithValue(true),
            newestStableProvider.overrideWith(
              (_) async => currentEngineVersion.version,
            ),
            installedStableProvider.overrideWith(
              (_) async => 'rclone ${currentEngineVersion.version}',
            ),
            inProcessLibraryAvailableProvider.overrideWithValue(false),
          ],
        );
        await t.runAsync(() async {
          await engine(c).bootstrap();
        });
        expect(ui(c).phase, EnginePhase.ready, reason: ui(c).message);
        expect(ui(c).version, currentEngineVersion.version);
        t.view
          ..physicalSize = const Size(900, 6000)
          ..devicePixelRatio = 1;
        addTearDown(t.view.reset);
        await t.pumpWidget(
          UncontrolledProviderScope(
            container: c,
            child: MaterialApp(
              theme: AppTheme.light(),
              home: const Scaffold(
                body: Center(
                  child: SizedBox(
                    width: 760,
                    child: SingleChildScrollView(child: SettingsContent()),
                  ),
                ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        await t.runAsync(() async {
          await t.tap(
            find.descendant(
              of: find.byType(BetaEngineSection),
              matching: find.byType(DropdownButtonFormField<String>),
            ),
          );
        });
        await t.pumpAndSettle();
        await t.runAsync(() async {
          await t.tap(find.text('v1.75.2 (older)').last);
        });
        for (var i = 0; i < 200; i++) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await t.pump();
          if (find.text('Use rclone v1.75.2?').evaluate().isNotEmpty) break;
        }
        expect(find.text('Use rclone v1.75.2?'), findsOneWidget);
        await t.runAsync(() async {
          await t.tap(find.text('Use older version'));
        });
        for (var i = 0; i < 200; i++) {
          await t.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await t.pump();
          if (find.text('Now using rclone v1.75.2.').evaluate().isNotEmpty ||
              find
                  .text('That did not work. Please try again.')
                  .evaluate()
                  .isNotEmpty) {
            break;
          }
        }
        expect(find.text('That did not work. Please try again.'), findsNothing);
        expect(find.text('Now using rclone v1.75.2.'), findsOneWidget);
        expect(ui(c).phase, EnginePhase.ready, reason: ui(c).message);
        expect((ui(c).version, ui(c).mode), (pin.version, EngineMode.binary));
        await t.runAsync(() async {
          expect((await choice()).series, pin.series);
          expect(
            await (await BetaEngines.here())!.installedProgram(pin),
            downloaded,
          );
        });
        expect(server.asked, hasLength(1));
      },
      variant: TargetPlatformVariant.only(TargetPlatform.windows),
    );
  }
}

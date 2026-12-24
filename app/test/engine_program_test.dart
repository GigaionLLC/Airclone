/// The program in Settings, and that everything that starts rclone starts the
/// one the engine is.
@TestOn('vm')
@Timeout(Duration(minutes: 3))
library;

import 'dart:convert';
import 'dart:io';

import 'package:airclone/src/rclone/beta_engine.dart';
import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/state/quick/quick_client.dart';
import 'package:airclone/src/state/archive_command.dart';
import 'package:airclone/src/state/archive_service.dart';
import 'package:airclone/src/state/build_flavor.dart';
import 'package:airclone/src/state/cache_crypto.dart';
import 'package:airclone/src/state/config_encryption.dart';
import 'package:airclone/src/state/config_io.dart';
import 'package:airclone/src/state/config_transfer_controller.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/engine_use.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/state/settings_controller.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/beta_harness.dart';

/// Starts unless its file says "stuck".
class _Client implements RcloneClient {
  _Client(this.path);
  final String path;

  String get _says => File(path).readAsStringSync();

  @override
  Future<void> start() async {
    if (_says.contains('stuck')) throw StateError('it cannot start');
  }

  @override
  Future<EngineStatus> status() async => EngineStatus(
    EngineState.running,
    version: _says.replaceFirst('rclone ', ''),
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
  _Controller({this.library = false});

  final bool library;

  @override
  bool get libraryHere => library;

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
  }) => _Client(path);
}

/// The real engine, which says what it is asked.
class _Telling extends EngineController {
  Future<void> Function(String method)? before, after;

  @override
  RcloneClient programClient(
    String path, {
    String? configPath,
    String? password,
    Map<String, String> extraEnv = const {},
  }) => _TellingClient(this, path, configPath);
}

class _TellingClient extends HttpRcloneClient {
  _TellingClient(this.controller, String path, String? configPath)
    : super(
        instanceTag: 'airclone-test',
        rclonePath: path,
        configPath: configPath,
      );
  final _Telling controller;

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    await controller.before?.call(method);
    final reply = await super.rpc(method, params);
    await controller.after?.call(method);
    return reply;
  }
}

/// Remembers which programs were asked for their version.
class _Asked extends _Controller {
  final asked = <String>[];

  @override
  Future<String?> versionOf(String path) {
    asked.add(path);
    return super.versionOf(path);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory support;
  late ProviderContainer c;

  EngineController engine() => c.read(engineControllerProvider.notifier);
  EngineUi now() => c.read(engineControllerProvider);
  String own() => c.read(settingsControllerProvider).rclonePathOverride;
  String running() => (engineBehind(now().client!) as _Client).path;
  Future<bool> use(String path, {bool agree = true}) =>
      engine().useProgram(path, mayRestart: () async => agree);

  /// None of them can really be started, so what the system says about that names
  /// the program each tool tried.
  Future<Map<String, String>> tools() async {
    Future<String> said(Future<void> Function() tool) async {
      try {
        await tool();
        return 'it was started';
      } catch (e) {
        return '$e';
      }
    }

    final transfer = c.read(configTransferControllerProvider);
    final archives = c.read(archiveServiceProvider);
    return {
      'list an archive': await said(
        () => archives.listContents(
          buildArchiveCommand(op: ArchiveOp.list, source: 'a.zip'),
        ),
      ),
      if (now().isReady)
        'make an archive': await said(() async {
          final id = await archives.runJob(
            buildArchiveCommand(
              op: ArchiveOp.create,
              source: 'a',
              dest: 'a.zip',
              format: ArchiveFormat.zip,
            ),
            replaces: true,
          );
          throw c
              .read(jobsControllerProvider)
              .firstWhere((j) => j.id == id)
              .error!;
        }),
      'open an encrypted config': await said(
        () => transfer.parseImport(
          bytes: utf8.encode('x'),
          format: ConfigFormat.rcloneEncrypted,
          rclonePassword: 'x',
        ),
      ),
      if (now().isReady)
        'encrypt the config': await said(
          () => transfer.applyConfigEncryption(
            ConfigEncryptionOp.encrypt,
            newPassword: 'x',
          ),
        ),
    };
  }

  Future<void> expectTools(String path) async {
    for (final MapEntry(:key, :value) in (await tools()).entries) {
      expect(value, contains('$path '), reason: key);
    }
  }

  File program(String name, String says) =>
      File('${support.path}${Platform.pathSeparator}$name')
        ..writeAsStringSync(says);

  void open({
    String path = '',
    String mode = 'auto',
    bool ownConfig = true,
    EngineController Function() controller = _Controller.new,
  }) {
    SharedPreferences.setMockInitialValues({
      'rclonePath': path,
      'engineMode': mode,
      if (ownConfig) 'configPath': '${support.path}/rclone.conf',
    });
    c = ProviderContainer(
      overrides: [engineControllerProvider.overrideWith(controller)],
    );
    addTearDown(c.dispose);
    c.listen(engineControllerProvider, (_, _) {});
  }

  late String found;

  setUp(() {
    fakePrograms();
    support = useSupportFolder();
    found =
        '${support.path}${Platform.pathSeparator}engine'
        '${Platform.pathSeparator}$programName';
    File(
      '${support.path}/rclone.conf',
    ).writeAsStringSync('[a]\ntype = local\n');
  });

  test(
    'another program is used at once, by the engine and the tools',
    () async {
      open();
      await engine().bootstrap();
      expect(running(), found);
      await expectTools(found);

      final mine = program('mine', 'rclone v1.76.9').path;
      // As Windows copies a path.
      expect(await use(' "$mine" '), isTrue);
      expect((own(), running(), now().version), (mine, mine, 'v1.76.9'));
      await expectTools(mine);
      await engine().restartEngine();
      expect(running(), mine);

      expect(await use(''), isTrue);
      expect((own(), running()), ('', found));
      await expectTools(found);
    },
  );

  test('a program the engine refused is refused by the tools too', () async {
    for (final says in ['broken', 'rclone v1.60.1']) {
      open(path: program('mine', says).path);
      await engine().bootstrap();
      expect(running(), found);
      await expectTools(found);
    }
  });

  test('one that cannot be used changes nothing', () async {
    open();
    await engine().bootstrap();
    final before = now().client;
    for (final (path, why) in [
      (programName, 'whole path'),
      ('${support.path}${Platform.pathSeparator}none', 'no such file'),
      (program('broken', 'broken').path, 'does not run'),
      (program('old', 'rclone v1.60.1').path, 'too old'),
    ]) {
      await expectLater(
        use(path),
        throwsA(
          isA<EngineProgramError>().having(
            (e) => e.message,
            'why',
            contains(why),
          ),
        ),
      );
    }
    expect(
      await use(program('mine', 'rclone v1.76.9').path, agree: false),
      false,
    );
    expect(own(), '');
    expect(now().client, same(before), reason: 'it was not restarted');
    await expectTools(found);
  });

  test('one that does not start gives way to the one before', () async {
    final mine = program('mine', 'rclone v1.76.9').path;
    open(path: mine);
    await engine().bootstrap();
    final stuck = program('stuck', 'rclone v1.77.0 stuck').path;
    for (final password in [null, 'secret']) {
      c.read(cachePassphraseProvider.notifier).state = password;
      await expectLater(use(stuck), throwsA(isA<EngineProgramError>()));
      expect((own(), running(), now().isReady), (mine, mine, true));
      expect(c.read(cachePassphraseProvider), password);
    }
    c.read(cachePassphraseProvider.notifier).state = null;
    await expectTools(mine);
  });

  test('a beta comes first for the tools too, and stays', () async {
    serveVersions([kBeta]);
    open();
    await engine().bootstrap();
    await engine().useBeta(kBeta, mayRestart: () async => true);
    final beta = (await BetaEngines.here())!.programPath(kBeta);
    expect(running(), beta);
    // The download made it one that can be started, and a shell would do that.
    if (!Platform.isWindows) Process.runSync('chmod', ['-x', beta]);
    await expectTools(beta);

    final mine = program('mine', 'rclone v1.76.9').path;
    expect(
      await engine().useProgram(mine, mayRestart: () => fail('no restart')),
      isTrue,
    );
    expect(running(), beta);
    await expectTools(beta);

    await engine().useStable();
    expect(running(), mine);
    await expectTools(mine);
  });

  test('with the library as the engine only the tools need one', () async {
    open(
      mode: 'inProcess',
      path: program('broken', 'broken').path,
      controller: () => _Controller(library: true),
    );
    await engine().bootstrap();
    await expectTools(found);
    final mine = program('mine', 'rclone v1.76.9').path;
    expect(
      await engine().useProgram(mine, mayRestart: () => fail('no restart')),
      isTrue,
    );
    await expectTools(mine);
  });

  // The rest of the app has to ask the engine.
  test('nothing else looks for a program', () {
    final elsewhere = [
      for (final f in Directory('lib').listSync(recursive: true))
        if (f is File && f.path.endsWith('.dart'))
          if (f.readAsStringSync().contains(
            RegExp(r'RcloneEngine\s*\.\s*(find|ensureInstalled|bundled)'),
          ))
            f.uri.pathSegments.last,
    ];
    expect(
      elsewhere,
      unorderedEquals([
        'rclone_engine.dart',
        'engine_controller.dart',
        // `airclone --version`, which has no engine.
        'beta_engine.dart',
        // The stable one, for comparing it with the beta in use.
        'beta_engine_section.dart',
      ]),
    );
  });

  // Two real programs, and a job of the old one that goes on. Opt-in: set
  // AIRCLONE_RCLONE to an rclone executable. CI does.
  final exe = Platform.environment['AIRCLONE_RCLONE'] ?? '';
  group('with a real rclone', () {
    late Directory programs;
    late String first, second;

    // Once for all tests: a virus scanner reads each new copy, which can take
    // longer than an engine may need to start.
    setUpAll(() async {
      programs = Directory.systemTemp.createTempSync('airclone_programs_test');
      Future<String> copy(String name) async {
        final path = [
          programs.path,
          name,
          programName,
        ].join(Platform.pathSeparator);
        Directory(File(path).parent.path).createSync();
        File(exe).copySync(path);
        await Process.run(path, ['version']);
        return path;
      }

      first = await copy('first');
      second = await copy('second');
    });

    tearDownAll(() async {
      for (var i = 0; i < 20 && programs.existsSync(); i++) {
        try {
          programs.deleteSync(recursive: true);
        } catch (_) {
          // Windows holds on to a program for a moment after its end.
          await Future<void>.delayed(const Duration(milliseconds: 250));
        }
      }
    });

    setUp(() {
      // The binding answers every request itself otherwise.
      HttpOverrides.global = null;
      File('${support.path}/src/big')
        ..createSync(recursive: true)
        ..writeAsBytesSync(List.filled(20 << 20, 7));
    });

    Future<void> start({
      bool ownConfig = true,
      EngineController Function() controller = EngineController.new,
    }) async {
      open(path: first, ownConfig: ownConfig, controller: controller);
      final started = c;
      addTearDown(
        () async => started.read(engineControllerProvider).client?.quit(),
      );
      await engine().bootstrap();
      expect(now().phase, EnginePhase.ready, reason: now().message);
    }

    /// Runs [command], with another program from when it is under way, and tells
    /// how it ended.
    Future<Job> run(
      ArchiveCommand command, {
      required bool stops,
      Future<void> Function()? meanwhile,
    }) async {
      final before = now().client;
      final id = await c
          .read(archiveServiceProvider)
          .runJob(command, replaces: true);
      Job job() => c.read(jobsControllerProvider).firstWhere((j) => j.id == id);
      expect(job().isActive, isTrue, reason: job().error);
      expect((await engineUseNow(c)).isFree, isTrue, reason: 'it goes on');
      await meanwhile?.call();
      expect(await use(second), isTrue);
      expect(now().client, isNot(same(before)));
      expect(await engine().program(), second);
      expect(job().isActive, isTrue, reason: 'it was not cut off');
      if (stops) await c.read(jobsControllerProvider.notifier).stop(id);
      for (var i = 0; i < 120 && job().isActive; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
      return job();
    }

    // Slow enough for a busy PC to change the engine meanwhile.
    List<String> slow(bool stops) => ['--bwlimit', stops ? '256k' : '1M'];

    ArchiveCommand create(String dest, {required bool stops}) =>
        buildArchiveCommand(
          op: ArchiveOp.create,
          source: '${support.path}/src',
          dest: dest,
          format: ArchiveFormat.tar,
          extraFlags: slow(stops),
        );

    List<String> namesIn(String folder) => [
      for (final f in Directory('${support.path}/$folder').listSync())
        f.uri.pathSegments.lastWhere((s) => s.isNotEmpty),
    ]..sort();

    /// What the next start of the app would ask about.
    List<String> notes() {
      final dir = Directory('${support.path}/leftovers');
      return [
        if (dir.existsSync())
          for (final f in dir.listSync())
            if (f.path.endsWith('.json')) (f as File).readAsStringSync(),
      ];
    }

    test('a Stop at the very end leaves a whole archive', () async {
      Directory('${support.path}/out').createSync();
      final archive = File('${support.path}/out/a.tar')
        ..writeAsStringSync('old');
      final controller = _Telling();
      await start(controller: () => controller);
      late final int id;
      Future<void>? stop;
      controller.before = (method) async {
        if (method != 'operations/deletefile') return;
        // It has time to look at the old file while that is still there.
        stop ??= c.read(jobsControllerProvider.notifier).stop(id);
        await Future<void>.delayed(const Duration(seconds: 1));
      };
      id = await c
          .read(archiveServiceProvider)
          .runJob(
            buildArchiveCommand(
              op: ArchiveOp.create,
              source: '${support.path}/src',
              dest: '${support.path}/out/a.tar',
              format: ArchiveFormat.tar,
            ),
            replaces: true,
          );
      Job job() => c.read(jobsControllerProvider).firstWhere((j) => j.id == id);
      for (var i = 0; i < 120 && job().isActive; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
      expect(stop, isNotNull);
      await stop;
      expect(job().status, JobStatus.success, reason: job().error);
      expect(namesIn('out'), ['a.tar']);
      expect(archive.lengthSync(), greaterThan(20 << 20));
    });

    test('nothing is written when the engine changes before that', () async {
      Directory('${support.path}/out').createSync();
      File('${support.path}/out/a.tar').writeAsStringSync('old');
      final controller = _Telling();
      await start(controller: () => controller);
      var moved = false;
      controller.after = (method) async {
        if (method == 'operations/movefile') moved = true;
        // The last look, after the old one was set aside.
        if (!moved || method != 'operations/stat') return;
        controller.after = null;
        await engine().restartEngine();
      };
      final id = await c
          .read(archiveServiceProvider)
          .runJob(
            create('${support.path}/out/a.tar', stops: false),
            replaces: true,
          );
      expect(controller.after, isNull);
      final job = c.read(jobsControllerProvider).firstWhere((j) => j.id == id);
      expect(job.status, JobStatus.failed);
      expect(job.error, contains('nothing was written'));
      expect(namesIn('out'), ['a.tar']);
      expect(File('${support.path}/out/a.tar').readAsStringSync(), 'old');
      expect(notes(), isEmpty);
    });

    /// "store:" is another folder for each of the two programs.
    void twoStores() {
      for (final (program, folder) in [(first, 'one'), (second, 'two')]) {
        Directory('${support.path}/$folder').createSync();
        final place = '${support.path}/$folder'.replaceAll(r'\', '/');
        final config = File('${File(program).parent.path}/rclone.conf')
          ..writeAsStringSync('[store]\ntype = alias\nremote = $place\n');
        addTearDown(config.deleteSync);
      }
    }

    test('what is left is named when the config was replaced', () async {
      void storeIs(String folder) {
        final place = '${support.path}/$folder'.replaceAll(r'\', '/');
        File(
          '${support.path}/rclone.conf',
        ).writeAsStringSync('[store]\ntype = alias\nremote = $place\n');
      }

      for (final folder in ['one', 'two']) {
        File('${support.path}/$folder/out/big')
          ..createSync(recursive: true)
          ..writeAsStringSync('old');
        File('${support.path}/$folder/a.tar').writeAsStringSync('old');
      }
      final made = await Process.run(first, [
        'archive',
        'create',
        '${support.path}/src',
        '${support.path}/a.tar',
      ]);
      expect(made.exitCode, 0, reason: '${made.stderr}');
      for (final (command, folder, own) in [
        (create('store:a.tar', stops: true), 'one', ['a.tar', 'out']),
        (
          buildArchiveCommand(
            op: ArchiveOp.extract,
            source: '${support.path}/a.tar',
            dest: 'store:out',
            extraFlags: slow(true),
          ),
          'one/out',
          ['big'],
        ),
      ]) {
        final before = notes().length;
        storeIs('one');
        await start();
        final job = await run(
          command,
          stops: true,
          meanwhile: () async {
            // Its program has read the config when it has begun to write.
            for (var i = 0; i < 200; i++) {
              if (namesIn(folder).length > own.length) break;
              await Future<void>.delayed(const Duration(milliseconds: 100));
            }
            expect(namesIn(folder), hasLength(own.length + 1));
            storeIs('two');
          },
        );
        final left = namesIn(folder).singleWhere((n) => !own.contains(n));
        expect(job.error, contains('"$left"'));
        expect(notes(), hasLength(before + 1));
        await now().client!.quit();
        // For the next one only what belongs there.
        if (folder == 'one') File('${support.path}/one/$left').deleteSync();
      }
      expect(namesIn('two'), ['a.tar', 'out']);
      expect(namesIn('two/out'), ['big']);
    });

    for (final stops in [false, true]) {
      final end = stops ? ', and a Stop' : '';
      test('a running archive job survives the change$end', () async {
        Directory('${support.path}/out').createSync();
        final archive = File('${support.path}/out/a.tar')
          ..writeAsStringSync('old');
        await start();
        final job = await run(
          create('${support.path}/out/a.tar', stops: stops),
          stops: stops,
        );
        expect(
          job.status,
          stops ? JobStatus.canceled : JobStatus.success,
          reason: job.error,
        );
        expect(archive.lengthSync(), stops ? 3 : greaterThan(20 << 20));
        // The old one was set aside by an engine that is gone.
        expect(namesIn('out'), ['a.tar']);
        expect(notes(), isEmpty);
      });

      test('the old archive is named when the new program has another '
          'config$end', () async {
        twoStores();
        File('${support.path}/one/a.tar').writeAsStringSync('old');
        File('${support.path}/two/a.tar').writeAsStringSync('of another');
        await start(ownConfig: false);
        final job = await run(
          create('store:a.tar', stops: stops),
          stops: stops,
        );
        expect(job.status, JobStatus.failed);
        final old = namesIn('one').singleWhere((n) => n != 'a.tar');
        expect(job.error, contains('now called "$old"'));
        expect(File('${support.path}/one/$old').readAsStringSync(), 'old');
        expect(notes().single, contains(old));
        // What only has the same name was left alone.
        expect(namesIn('two'), ['a.tar']);
        expect(
          File('${support.path}/two/a.tar').readAsStringSync(),
          'of another',
        );
      });

      test('what was extracted is named when the new program has another '
          'config$end', () async {
        twoStores();
        for (final folder in ['one', 'two']) {
          File('${support.path}/$folder/out/big')
            ..createSync(recursive: true)
            ..writeAsStringSync('old');
        }
        final made = await Process.run(first, [
          'archive',
          'create',
          '${support.path}/src',
          '${support.path}/a.tar',
        ]);
        expect(made.exitCode, 0, reason: '${made.stderr}');
        await start(ownConfig: false);
        final job = await run(
          buildArchiveCommand(
            op: ArchiveOp.extract,
            source: '${support.path}/a.tar',
            dest: 'store:out',
            extraFlags: slow(stops),
          ),
          stops: stops,
        );
        expect(job.status, stops ? JobStatus.canceled : JobStatus.failed);
        final left = namesIn('one/out').singleWhere((n) => n != 'big');
        expect(job.error, contains('"$left"'));
        expect(notes().single, contains(left));
        for (final folder in ['one', 'two']) {
          expect(
            File('${support.path}/$folder/out/big').readAsStringSync(),
            'old',
          );
        }
        expect(namesIn('two/out'), ['big']);
      });
    }
  }, skip: exe.isEmpty ? 'AIRCLONE_RCLONE' : false);

  // Also run with --dart-define=AIRCLONE_MAS=true, as CI does: the Mac App Store
  // build may start no program.
  test('a build that may start no program refuses one', () async {
    final controller = _Asked();
    open(controller: () => controller);
    final path = program('mine', 'rclone v1.76.9').path;
    await expectLater(
      engine().useProgram(path, mayRestart: () => fail('no restart')),
      throwsA(isA<EngineProgramError>()),
    );
    expect(controller.asked, isEmpty);
    expect(own(), '');
  }, skip: subprocessAllowedHere);
}

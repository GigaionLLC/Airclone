/// The program in Settings, and that everything that starts rclone starts the
/// one the engine is.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:airclone/src/rclone/beta_engine.dart';
import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/state/archive_command.dart';
import 'package:airclone/src/state/archive_service.dart';
import 'package:airclone/src/state/cache_crypto.dart';
import 'package:airclone/src/state/config_encryption.dart';
import 'package:airclone/src/state/config_io.dart';
import 'package:airclone/src/state/config_transfer_controller.dart';
import 'package:airclone/src/state/engine_controller.dart';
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory support;
  late ProviderContainer c;

  EngineController engine() => c.read(engineControllerProvider.notifier);
  EngineUi now() => c.read(engineControllerProvider);
  String own() => c.read(settingsControllerProvider).rclonePathOverride;
  String running() => (now().client! as _Client).path;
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
    EngineController Function() controller = _Controller.new,
  }) {
    SharedPreferences.setMockInitialValues({
      'rclonePath': path,
      'engineMode': mode,
      'configPath': '${support.path}/rclone.conf',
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
  // AIRCLONE_RCLONE to an rclone executable.
  final exe = Platform.environment['AIRCLONE_RCLONE'] ?? '';
  for (final stops in [false, true]) {
    test(
      'a running archive job survives the change${stops ? ', and a Stop' : ''}',
      () async {
        // The binding answers every request itself otherwise.
        HttpOverrides.global = null;
        final [first, second] = [
          for (final name in ['first', 'second'])
            File(exe)
                .copySync(
                  '${support.path}${Platform.pathSeparator}$name-$programName',
                )
                .path,
        ];
        Directory('${support.path}/src').createSync();
        File(
          '${support.path}/src/big',
        ).writeAsBytesSync(List.filled(20 << 20, 7));
        final archive = File('${support.path}/a.tar')..writeAsStringSync('old');
        open(path: first, controller: EngineController.new);
        await engine().bootstrap();
        expect(now().phase, EnginePhase.ready, reason: now().message);
        final before = now().client;
        final id = await c
            .read(archiveServiceProvider)
            .runJob(
              buildArchiveCommand(
                op: ArchiveOp.create,
                source: '${support.path}/src',
                dest: '${support.path}/a.tar',
                format: ArchiveFormat.tar,
                // Slow enough for a busy PC to change the engine meanwhile.
                extraFlags: ['--bwlimit', stops ? '256k' : '1M'],
              ),
              replaces: true,
            );
        Job job() =>
            c.read(jobsControllerProvider).firstWhere((j) => j.id == id);
        expect(await use(second), isTrue);
        expect(now().client, isNot(same(before)));
        expect(await engine().program(), second);
        expect(job().isActive, isTrue, reason: 'it was not cut off');
        if (stops) await c.read(jobsControllerProvider.notifier).stop(id);
        for (var i = 0; i < 120 && job().isActive; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 250));
        }
        expect(
          job().status,
          stops ? JobStatus.canceled : JobStatus.success,
          reason: job().error,
        );
        expect(archive.lengthSync(), stops ? 3 : greaterThan(20 << 20));
        // The old one was set aside by an engine that is gone.
        expect(
          [
            for (final f in support.listSync())
              if (f.path.contains('a.tar')) f.uri.pathSegments.last,
          ],
          ['a.tar'],
        );
        await now().client!.quit();
      },
      skip: exe.isEmpty ? 'AIRCLONE_RCLONE' : false,
      timeout: const Timeout(Duration(minutes: 3)),
    );
  }
}

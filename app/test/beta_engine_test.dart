/// Getting a beta of rclone, and remembering which one is used.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:airclone/src/headless/cli_info.dart';
import 'package:airclone/src/rclone/beta_engine.dart';
import 'package:airclone/src/rclone/bundled_engine_source.dart';
import 'package:airclone/src/rclone/engine_versions.dart';
import 'package:airclone/src/rclone/rclone_engine.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

import 'support/beta_harness.dart';
import 'support/older_download_harness.dart';

Matcher _says(String text) => throwsA(
  isA<BetaEngineError>().having((e) => e.message, 'message', contains(text)),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // The binding answers every request with 400 otherwise, and here none may
  // leave the test at all.
  setUp(fakePrograms);
  // The programs here are text: one that says it is a pinned version stands for
  // the file with the pinned hash.
  setUp(() {
    final real = BetaEngines.hashOf;
    addTearDown(() => BetaEngines.hashOf = real);
    BetaEngines.hashOf = (path) async {
      final text = await File(path).readAsString();
      for (final pin in pinnedEngineVersions) {
        if (text == 'rclone ${pin.version}') {
          return pin.programSha256[RcloneEngine.targetTriple()];
        }
      }
      return sha256.convert(text.codeUnits).toString();
    };
  });

  group('where there are betas', () {
    bool allowed({
      bool desktop = true,
      bool store = false,
      bool programs = true,
      Map<String, String> env = const {},
    }) => betaEngineAllowedFor(
      desktop: desktop,
      storeManaged: store,
      mayRunPrograms: programs,
      environment: env,
    );

    test('only where Airclone may bring its own engine', () {
      expect(allowed(), isTrue);
      expect(allowed(env: {'APPIMAGE': '/x'}), isTrue);
      expect(allowed(desktop: false), isFalse, reason: 'phone, browser');
      expect(allowed(store: true), isFalse, reason: 'Microsoft Store');
      expect(allowed(programs: false), isFalse, reason: 'Mac App Store');
      expect(allowed(env: {'FLATPAK_ID': 'x'}), isFalse, reason: 'Flatpak');
      expect(allowed(env: {'SNAP': '/snap/x'}), isFalse);
    });
  });

  group('the download', () {
    late BetaEngines betas;
    late Directory root;
    setUp(() {
      root = Directory('${useSupportFolder().path}/engine-beta');
      betas = BetaEngines(root);
    });

    /// What is in the folder, except for the choice.
    List<String> left() => root.existsSync()
        ? [
            for (final e in root.listSync())
              e.uri.pathSegments.lastWhere((s) => s.isNotEmpty),
          ]
        : [];

    test('the newest one, over HTTPS from rclone.org', () async {
      final asked = serveVersions([kBeta]);
      expect(await BetaEngines.newest(), kBeta);
      await betas.install(kBeta);
      final triple = RcloneEngine.targetTriple();
      expect(
        [for (final r in asked) '${r.url}'],
        [
          'https://beta.rclone.org/version.txt',
          'https://beta.rclone.org/$kBeta/rclone-$kBeta-$triple.zip',
        ],
      );
      expect(asked.every((r) => !r.followRedirects), isTrue);
      expect(left(), [kBeta]);
      expect(await betas.works(kBeta), isTrue);
      expect(
        await BetaEngines.builtOn(kBeta),
        DateTime(2026, 12, 21),
        reason: 'the date of the file on the server',
      );
      expect((await betas.choice()).version, isNull, reason: 'not used yet');

      await betas.install(kBeta);
      expect(asked, hasLength(2), reason: 'it is there already');
    });

    test('an older-program download with status and cancel callbacks '
        'whose closures hold unsendable objects', () async {
      final pin = olderEngineVersion;
      OlderProgramServer().install();
      final statusPort = ReceivePort();
      final cancelPort = ReceivePort();
      addTearDown(() {
        statusPort.close();
        cancelPort.close();
      });
      final statuses = <String>[];
      final control = BetaDownloadControl()
        ..onCancel = () {
          if (identical(statusPort, cancelPort)) cancelPort.close();
        };
      await betas.installStable(
        pin,
        onStatus: (message) {
          statuses.add(message);
          if (identical(statusPort, cancelPort)) statusPort.close();
        },
        control: control,
      );
      expect(statuses, isNotEmpty);
      expect(statuses.last, contains('Checking rclone ${pin.version}'));
      final path = await betas.installedProgram(pin);
      expect(path, isNotNull);
      expect(File(path!).readAsStringSync(), 'rclone ${pin.version}');
    });

    test('a beta download status callback whose closure holds an unsendable '
        'object', () async {
      serveVersions([kBeta]);
      final statusPort = ReceivePort();
      final otherPort = ReceivePort();
      addTearDown(() {
        statusPort.close();
        otherPort.close();
      });
      final statuses = <String>[];
      await betas.install(
        kBeta,
        onStatus: (message) {
          statuses.add(message);
          if (identical(statusPort, otherPort)) statusPort.close();
        },
      );
      expect(statuses, isNotEmpty);
      expect(await betas.works(kBeta), isTrue);
    });

    test('a version that is gone', () async {
      serveVersions([kBeta]);
      await expectLater(
        betas.install('v1.77.0-beta.1.000000000'),
        _says('rclone 1.77.0 beta 1 was not found'),
      );
      await expectLater(
        betas.install('v1.77.0-beta.1.000000000'),
        _says('removes old betas'),
      );
      expect(left(), isEmpty);
    });

    test('a name that is no version never reaches the server', () async {
      final asked = serveVersions([kBeta]);
      for (final name in ['../x', 'v1.76.1', '$kBeta/..', kBeta.substring(1)]) {
        await expectLater(betas.install(name), _says('Type the whole version'));
      }
      await expectLater(
        betas.install('v1.73.5-beta.9000.aaaaaaaaa'),
        _says('too old'),
      );
      expect(asked, isEmpty);
    });

    test('a program that says it is another version is not used', () async {
      for (final says in [kNewerBeta, kStable, '${kBeta}0', 'broken']) {
        serveBetas((_) => http.Response.bytes(betaZip(kBeta, says: says), 200));
        await expectLater(
          betas.install(kBeta),
          _says(says == 'broken' ? 'does not run' : 'it is "rclone $says"'),
        );
        expect(left(), isEmpty, reason: 'nothing of it stays');
      }
    });

    test('another address is not followed', () async {
      for (final to in [
        'https://example.com/x.zip',
        'http://beta.rclone.org/x.zip',
        'https://beta.rclone.org.example.com/x.zip',
        'https://beta.rclone.org@example.com/x.zip',
        'https://beta.rclone.org:8443/x.zip',
        '//example.com/x.zip',
      ]) {
        final asked = serveBetas(
          (_) => http.Response('', 302, headers: {'location': to}),
        );
        await expectLater(betas.install(kBeta), _says('another address'));
        expect(asked, hasLength(1), reason: to);
      }
      final asked = serveBetas(
        (_) => http.Response('', 302, headers: {'location': '/again'}),
      );
      await expectLater(betas.install(kBeta), _says('in circles'));
      expect(asked, hasLength(4));
    });

    test('too much, damaged, nothing in it, an error, no internet', () async {
      serveBetas((_) => http.Response('rclone $kBeta' * 1000, 200));
      await expectLater(BetaEngines.newest(), _says('far bigger'));
      serveBetas((_) => http.Response('rclone v1.77.0', 200));
      await expectLater(BetaEngines.newest(), _says('did not say'));
      serveBetas((_) => http.Response('not a zip', 200));
      await expectLater(betas.install(kBeta), throwsA(isA<BetaEngineError>()));
      serveBetas(
        (_) => http.Response.bytes(betaZip(kBeta, triple: 'plan9-386'), 200),
      );
      await expectLater(betas.install(kBeta), _says('no rclone in'));
      serveBetas((_) => http.Response('', 503));
      await expectLater(betas.install(kBeta), _says('503'));
      serveBetas((_) => throw const SocketException('no'));
      await expectLater(betas.install(kBeta), _says('internet connection'));
      expect(left(), isEmpty);
    });

    test('only betas are cleared away, and not the one in use', () async {
      serveVersions([kBeta, kNewerBeta]);
      await betas.install(kBeta);
      await betas.install(kNewerBeta);
      Directory('${root.path}/mine').createSync();
      await betas.removeOthers(kNewerBeta);
      expect(left()..sort(), ['mine', kNewerBeta]);
    });
  });

  group('the choice', () {
    late Directory support;
    late BetaEngines betas;
    setUp(() async {
      support = useSupportFolder();
      betas = (await BetaEngines.here())!;
      serveVersions([kBeta]);
    });

    test('is what every part of Airclone runs, until it is left', () async {
      final stable = (await RcloneEngine.findExisting())!;
      expect(File(stable).readAsStringSync(), 'rclone $kStable');
      await betas.install(kBeta);
      expect(await RcloneEngine.findExisting(), stable);

      await betas.choose(kBeta);
      expect(await RcloneEngine.findExisting(), betas.programPath(kBeta));
      expect(
        await RcloneEngine.findExisting(overridePath: stable),
        betas.programPath(kBeta),
        reason: 'the later choice',
      );
      expect(await RcloneEngine.findStable(), stable);

      await betas.leave();
      expect(await RcloneEngine.findExisting(), stable);
      expect(File(stable).readAsStringSync(), 'rclone $kStable');
      expect((await betas.choice()).agreed, isTrue, reason: 'asked only once');
    });

    test('why it was given up is kept until the next choice', () async {
      await betas.choose(kBeta);
      await betas.leave(because: 'It did not start.');
      var now = await betas.choice();
      expect((now.version, now.left, now.told), (null, kBeta, false));
      await betas.markTold();
      now = await betas.choice();
      expect((now.left, now.why, now.told), (kBeta, 'It did not start.', true));
      await betas.choose(kBeta);
      now = await betas.choice();
      expect((now.version, now.left), (kBeta, null));
    });

    test(
      'an older choice is kept by series and falls back when missing',
      () async {
        final pin = olderEngineVersion;
        await betas.chooseSeries(pin.series);
        expect((await betas.choice()).series, pin.series);
        expect(await betas.chosenProgram(), isNull);
        final program = File(betas.stableProgramPath(pin));
        await program.parent.create(recursive: true);
        await program.writeAsString('rclone ${pin.version}');
        expect(await betas.worksStable(pin), isTrue);
        expect(await RcloneEngine.findExisting(), program.path);
        await betas.leave(because: 'The program is missing.');
        final choice = await betas.choice();
        expect(
          (choice.series, choice.left, choice.told),
          (null, pin.version, false),
        );
      },
    );

    test('a downloaded program that has changed is not one to start', () async {
      final pin = olderEngineVersion;
      final program = File(betas.stableProgramPath(pin));
      await program.parent.create(recursive: true);
      await program.writeAsString('rclone ${pin.version}');
      await betas.chooseSeries(pin.series);
      expect(await betas.intact(program.path), isTrue);
      expect(await betas.chosenProgram(), program.path);

      await program.writeAsString('something else');
      expect(await betas.intact(program.path), isFalse);
      expect(await betas.chosenProgram(), isNull);
      expect(await betas.installedProgram(pin), isNull);
      expect(await betas.worksStable(pin), isFalse);
      expect(await RcloneEngine.findExisting(), isNot(program.path));
      expect(await program.readAsString(), 'something else', reason: 'kept');
    });

    test('a beta is held to the hash noted at its download', () async {
      serveVersions([kBeta]);
      await betas.install(kBeta);
      await betas.choose(kBeta);
      expect((await betas.choice()).hash, isNotNull);
      final program = File(betas.programPath(kBeta));
      expect(await betas.intact(program.path), isTrue);
      await program.writeAsString('rclone $kBeta and more');
      expect(await betas.intact(program.path), isFalse);
      expect(await betas.chosenProgram(), isNull);
      expect(await betas.works(kBeta), isFalse);
      expect(program.existsSync(), isTrue);
    });

    test('a program from elsewhere is not checked', () async {
      expect(await betas.intact('/usr/bin/rclone'), isTrue);
    });

    test('stable archive must match the in-app SHA256 pin', () {
      final bytes = [1, 2, 3];
      final pin = PinnedEngineVersion('v1.75.2', '2026-10-09', {
        'linux-amd64': sha256.convert(bytes).toString(),
      });
      expect(pinnedArchiveMatches(pin, 'linux-amd64', bytes), isTrue);
      expect(pinnedArchiveMatches(pin, 'linux-amd64', [1, 2, 4]), isFalse);
      expect(pinnedArchiveMatches(pin, 'windows-amd64', bytes), isFalse);
    });

    test('an altered older download never becomes an engine', () async {
      final pin = olderEngineVersion;
      final asked = serveBetas(
        (_) => http.Response.bytes(betaZip(pin.version), 200),
      );
      await expectLater(betas.installStable(pin), _says('pinned SHA256'));
      expect(asked.single.url.host, 'downloads.rclone.org');
      expect(await betas.installedProgram(pin), isNull);
      expect((await betas.choice()).series, isNull);
    });

    test('a file that is damaged or was changed means stable', () async {
      final file = File('${support.path}/engine-beta/choice.json')
        ..createSync(recursive: true);
      for (final text in [
        '',
        '[]',
        '{"version":7}',
        '{"version":"../../../evil"}',
        '{"version":"v1.76.1"}',
      ]) {
        file.writeAsStringSync(text);
        expect((await betas.choice()).version, isNull, reason: text);
        expect(await RcloneEngine.findExisting(), contains('engine'));
      }
    });

    test('--version names it', () async {
      expect(await BetaEngines.inUse(), isNull);
      await betas.install(kBeta);
      await betas.choose(kBeta);
      expect(
        versionText('1.2.0', beta: await BetaEngines.inUse()),
        'Airclone 1.2.0\n'
        'Engine: rclone $kBeta (rclone 1.77.0 beta 10947, built December 21, '
        '2026)\n',
      );
      expect(versionText('1.2.0'), 'Airclone 1.2.0\n');
    });

    test(
      'a choice of a retired 1.5.0 series is moved to left and named',
      () async {
        final file = File('${support.path}/engine-beta/choice.json')
          ..createSync(recursive: true)
          ..writeAsStringSync('{"series":"v1.73","agreed":true}');
        final choice = await betas.choice();
        expect(choice.series, 'v1.73');
        await betas.leave(
          because:
              'rclone v1.73.5 is not included in this version of Airclone.',
        );
        final after = await betas.choice();
        expect(
          (after.series, after.left, after.why),
          (
            null,
            'v1.73.5',
            'rclone v1.73.5 is not included in this version of Airclone.',
          ),
        );
        expect(after.told, isFalse);
        expect(file.existsSync(), isTrue);
      },
    );

    test('chooseSeries refuses a retired or unknown series', () async {
      for (final series in ['v1.74', 'v1.73', 'v1.70', 'v1.76', 'bad']) {
        await expectLater(
          betas.chooseSeries(series),
          throwsA(isA<BetaEngineError>()),
          reason: series,
        );
      }
    });

    test('engineVersionForSeries names retired and unknown series', () {
      expect(engineVersionForSeries('v1.74'), 'v1.74.4');
      expect(engineVersionForSeries('v1.73'), 'v1.73.5');
      expect(engineVersionForSeries('v1.75'), 'v1.75.2');
      expect(engineVersionForSeries('v1.70'), 'v1.70');
    });

    test('--version names an older choice and its fallback', () async {
      final pin = olderEngineVersion;
      await betas.chooseSeries(pin.series);
      expect(await BetaEngines.inUse(), contains('using current stable'));
      final program = File(betas.stableProgramPath(pin));
      await program.parent.create(recursive: true);
      await program.writeAsString('rclone ${pin.version}');
      expect(
        await BetaEngines.inUse(),
        '${pin.version} (chosen older series, released ${pin.released})',
      );
    });

    test('--version names a retired 1.5.0 choice as not included', () async {
      File('${support.path}/engine-beta/choice.json')
        ..createSync(recursive: true)
        ..writeAsStringSync('{"series":"v1.74"}');
      expect(
        await BetaEngines.inUse(),
        '${currentEngineVersion.version} (chosen v1.74.4 is not included; '
        'using current stable)',
      );
    });

    test('--version names an older library when no program is there', () async {
      final pin = olderEngineVersion;
      final original = BetaEngines.platformSource;
      addTearDown(() => BetaEngines.platformSource = original);
      final library = File('${support.path}/librclone-1.75.2')
        ..writeAsStringSync('library');
      final source = BundledEngineSource.libraries({
        pin.version: (
          path: library.path,
          sha256: sha256.convert(utf8.encode('library')).toString(),
        ),
      });
      BetaEngines.platformSource = () => source;
      await betas.chooseSeries(pin.series);
      expect(
        await BetaEngines.inUse(),
        '${pin.version} (chosen older series, released ${pin.released})',
      );
    });
  });

  test('the note that a test release has beside its engine', () async {
    final dir = Directory.systemTemp.createTempSync('airclone_note');
    addTearDown(() => dir.deleteSync(recursive: true));
    expect(await betaNoteIn(dir.path), isNull);
    final file = File('${dir.path}/$kBetaNoteFile');
    file.writeAsStringSync(
      jsonEncode({'version': kBeta, 'built': '2026-12-21'}),
    );
    final note = await betaNoteIn(dir.path);
    expect(note, (version: kBeta, built: DateTime(2026, 12, 21)));
    file.writeAsStringSync('{"version":"v1.76.1"}');
    expect(await betaNoteIn(dir.path), isNull);
  });
}

// The guard for an older rclone in front of the REAL in-process library:
// FfiRcloneClient.before is set by EngineController.libraryClient the same way
// it is on HttpRcloneClient. The unit tests use a fake librclone; this one runs
// against a built library from AIRCLONE_LIBRCLONE (librclone.yml loops over all
// four pinned ones on Linux).
//
// A refusal must happen before the engine acts: the file outside the folder
// through the link stays as it was. For the current version the ordinary
// in-process copy is checked as well.
import 'dart:io';

import 'package:airclone/src/rclone/rclone_engine.dart';
import 'package:airclone/src/state/old_engine_guard.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_test/flutter_test.dart';

final _lib = Platform.environment['AIRCLONE_LIBRCLONE'] ?? '';

void main() {
  final skip = _lib.isEmpty
      ? 'set AIRCLONE_LIBRCLONE to a built librclone'
      : false;
  if (skip == false && !File(_lib).existsSync()) {
    // A wrong path is a failure, not a skip, when the workflow set the variable.
    test('AIRCLONE_LIBRCLONE exists', () {
      expect(File(_lib).existsSync(), isTrue, reason: _lib);
    });
    return;
  }

  group('OldEngineGuard in front of real librclone', skip: skip, () {
    late Directory home;
    late String top;
    late FfiRcloneClient client;
    late OldEngineGuard guard;
    late String version;

    setUp(() async {
      home = Directory.systemTemp.createTempSync('airclone-guard-lib-');
      top = home.path;
      final outside = '$top/outside';
      for (final file in ['d/plain/f', 'outside/k']) {
        File('$top/$file')
          ..createSync(recursive: true)
          ..writeAsStringSync(file);
      }
      Link('$top/d/way').createSync(outside);
      File('$top/r.conf').writeAsStringSync('');
      client = FfiRcloneClient(libraryPath: _lib, configPath: '$top/r.conf');
      await client.start();
      version = (await client.rpc('core/version'))['version'] as String;
      guard = OldEngineGuard(client);
      client.before = guard.check;
    });

    tearDown(() async {
      await client.quit();
      if (home.existsSync()) home.deleteSync(recursive: true);
    });

    test('the library says one of the pinned versions', () {
      expect(version, anyOf('v1.76.1', 'v1.75.2', 'v1.74.4', 'v1.73.5'));
    });

    test('an ordinary copy runs in-process', () async {
      Directory('$top/src/sub').createSync(recursive: true);
      File('$top/src/a.txt').writeAsStringSync('hello-in-process');
      File('$top/src/sub/b.txt').writeAsStringSync('nested');
      await client.rpc('sync/copy', {'srcFs': '$top/src', 'dstFs': '$top/dst'});
      expect(File('$top/dst/a.txt').readAsStringSync(), 'hello-in-process');
      expect(File('$top/dst/sub/b.txt').readAsStringSync(), 'nested');
    });

    test(
      'an older version is refused on a link before the engine acts',
      () async {
        if (RcloneEngine.compareRcloneVersions(version, kTrustedWithLinks) >=
            0) {
          // The current version is trusted with links; the guard lets it through.
          await guard.check('operations/list', {
            'fs': '$top/d/',
            'remote': 'way',
          });
          return;
        }
        await expectLater(
          guard.check('operations/deletefile', {
            'fs': '$top/d/',
            'remote': 'way/k',
          }),
          throwsA(
            isA<RcloneException>().having(
              (e) => e.message,
              'message',
              contains('Switch to rclone $kTrustedWithLinks'),
            ),
          ),
        );
        expect(File('$top/outside/k').readAsStringSync(), 'outside/k');
      },
    );

    test('a dry-run refusal still changes nothing outside', () async {
      if (RcloneEngine.compareRcloneVersions(version, kTrustedWithLinks) >= 0) {
        return;
      }
      await expectLater(
        guard.check('operations/deletefile', {
          'fs': '$top/d/',
          'remote': 'way/k',
          'dryRun': true,
        }),
        throwsA(isA<RcloneException>()),
      );
      expect(File('$top/outside/k').existsSync(), isTrue);
    });
  });
}

// The guard for an older rclone with the links that Windows has: a junction, a
// directory symlink and a file symlink, and the other ways of writing a path
// there. It runs the engine in AIRCLONE_RCLONE, which has to be older than
// 1.76.1. On other systems the common cases run with their own symlinks.
//
// CI sets AIRCLONE_WINDOWS_GUARD to the version it downloaded. Then not running
// is a failure.
import 'dart:io';

import 'package:airclone/src/rclone/program_hash.dart';
import 'package:airclone/src/rclone/rclone_engine.dart';
import 'package:airclone/src/state/old_engine_guard.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_test/flutter_test.dart';

final _exe = Platform.environment['AIRCLONE_RCLONE'] ?? '';
final _required = Platform.environment['AIRCLONE_WINDOWS_GUARD'] ?? '';

String _windows(String path) => path.replaceAll('/', r'\');

/// Why the links are not tried: there is no engine, or it is new enough to be
/// trusted with them, so that nothing is refused.
String? _whyNot() {
  if (_exe.isEmpty) return 'AIRCLONE_RCLONE';
  final said = Process.runSync(_exe, ['version']).stdout.toString();
  final version = RegExp(r'v\d+\.\d+\.\d+').firstMatch(said)?.group(0);
  if (version == null) return null;
  return RcloneEngine.compareRcloneVersions(version, kTrustedWithLinks) >= 0
      ? 'AIRCLONE_RCLONE is $version, which is not an older one'
      : null;
}

void _mklink(List<String> kind, String at, String to) {
  final made = Process.runSync('cmd', [
    '/c',
    'mklink',
    ...kind,
    _windows(at),
    _windows(to),
  ]);
  expect(made.exitCode, 0, reason: 'mklink $kind $at: ${made.stderr}');
}

/// The 8.3 form of [path], which is [path] itself where the disk keeps none.
String _short(String path) {
  final script = File('${Directory.systemTemp.path}/airclone-short-$pid.cmd')
    ..writeAsStringSync('@for %%I in (%1) do @echo %%~sI\r\n');
  try {
    final said = Process.runSync('cmd', [
      '/c',
      _windows(script.path),
      _windows(path),
    ]);
    return '${said.stdout}'.trim().replaceAll(r'\', '/');
  } finally {
    script.deleteSync();
  }
}

void main() {
  test('the Windows cases run where CI asks for them', () async {
    expect(Platform.isWindows, isTrue);
    expect(File(_exe).existsSync(), isTrue, reason: 'AIRCLONE_RCLONE');
    final said = Process.runSync(_exe, ['version']).stdout.toString();
    expect(said, startsWith('rclone $_required'));
  }, skip: _required.isEmpty ? 'AIRCLONE_WINDOWS_GUARD' : false);

  group('the links of this system', skip: _whyNot(), () {
    late Directory home;
    late String top;
    late String outside;
    late HttpRcloneClient client;

    /// Set for a junction right below the drive, and removed again.
    String? atDrive;

    setUp(() async {
      home = Directory.systemTemp.createTempSync('airclone guard ');
      top = home.path.replaceAll(r'\', '/');
      outside = '$top/outside';
      for (final file in ['d/plain/f', 'outside/k', 'outside/sub/k']) {
        File('$top/$file')
          ..createSync(recursive: true)
          ..writeAsStringSync(file);
      }
      // A folder for each link, so that each is found on its own.
      for (final folder in ['junction', 'dirlink', 'filelink']) {
        Directory('$top/d/in-$folder').createSync();
        File('$top/d/in-$folder/f').writeAsStringSync('f');
      }
      if (Platform.isWindows) {
        _mklink(['/J'], '$top/d/in-junction/to', outside);
        _mklink(['/D'], '$top/d/in-dirlink/to', outside);
        _mklink([], '$top/d/in-filelink/to', '$outside/k');
        // A junction higher up: `up/d` is `d` seen through it.
        _mklink(['/J'], '$top/up', top);
        final drive = '${top.substring(0, 2)}/airclone-guard-$pid';
        _mklink(['/J'], drive, outside);
        atDrive = drive;
      } else {
        Link('$top/d/in-junction/to').createSync(outside);
        Link('$top/d/in-dirlink/to').createSync(outside);
        Link('$top/d/in-filelink/to').createSync('$outside/k');
        Link('$top/up').createSync(top);
      }
      File('$top/r.conf').writeAsStringSync('');
      client = HttpRcloneClient(
        instanceTag: 'guard-windows',
        rclonePath: _exe,
        configPath: '$top/r.conf',
      );
      await client.start();
      client.before = OldEngineGuard(client).check;
    });

    tearDown(() async {
      await client.quit();
      // The links first, so that nothing is removed through one.
      if (atDrive case final link?) {
        Process.runSync('cmd', ['/c', 'rmdir', _windows(link)]);
        atDrive = null;
      }
      for (final link in [
        'up',
        'd/in-junction/to',
        'd/in-dirlink/to',
        'd/in-filelink/to',
      ]) {
        try {
          Link('$top/$link').deleteSync();
        } on FileSystemException {
          // Gone already.
        }
      }
      home.deleteSync(recursive: true);
    });

    Map<String, String> snapshot() => {
      for (final e in Directory(outside).listSync(recursive: true))
        e.path.substring(outside.length): e is File ? e.readAsStringSync() : '',
    };

    Future<void> refused(String method, Map<String, dynamic> params) async {
      final before = snapshot();
      await expectLater(
        client.rpc(method, params),
        throwsA(
          isA<RcloneException>().having(
            (e) => e.message,
            'message',
            contains('Switch to rclone 1.76.1'),
          ),
        ),
        reason: '$method $params',
      );
      expect(snapshot(), before, reason: '$method $params');
    }

    /// Delete, move, copy, sync and purge, at and through [link] in [fs].
    Future<void> nothingThrough(String fs, String link) async {
      final whole = '$fs$link';
      final plain = '$top/d/plain';
      await refused('operations/deletefile', {'fs': fs, 'remote': '$link/k'});
      await refused('operations/purge', {'fs': fs, 'remote': link});
      await refused('operations/delete', {'fs': whole});
      await refused('operations/movefile', {
        'srcFs': fs,
        'srcRemote': '$link/k',
        'dstFs': '$top/d/',
        'dstRemote': 'moved',
      });
      await refused('operations/copyfile', {
        'srcFs': '$top/d/',
        'srcRemote': 'plain/f',
        'dstFs': fs,
        'dstRemote': '$link/k',
      });
      await refused('sync/copy', {'srcFs': plain, 'dstFs': whole});
      await refused('sync/sync', {'srcFs': plain, 'dstFs': whole});
      await refused('sync/move', {'srcFs': whole, 'dstFs': '$top/d/new'});
    }

    test('a junction and a directory symlink', () async {
      for (final kind in ['junction', 'dirlink']) {
        final fs = '$top/d/in-$kind/';
        await nothingThrough(fs, 'to');
        // And the folder that holds one.
        await refused('operations/purge', {
          'fs': '$top/d/',
          'remote': 'in-$kind',
        });
      }
    });

    test('a file symlink', () async {
      final fs = '$top/d/in-filelink/';
      await refused('operations/deletefile', {'fs': fs, 'remote': 'to'});
      await refused('operations/movefile', {
        'srcFs': fs,
        'srcRemote': 'to',
        'dstFs': fs,
        'dstRemote': 'moved',
      });
      await refused('operations/copyfile', {
        'srcFs': fs,
        'srcRemote': 'f',
        'dstFs': fs,
        'dstRemote': 'to',
      });
      await refused('operations/purge', {
        'fs': '$top/d/',
        'remote': 'in-filelink',
      });
    });

    test('a junction higher up in the path', () async {
      await refused('operations/deletefile', {
        'fs': '$top/up/d/',
        'remote': 'plain/f',
      });
      await refused('operations/purge', {
        'fs': '$top/up/d/plain',
        'remote': '',
      });
      expect(File('$top/d/plain/f').existsSync(), isTrue);
      if (atDrive case final link?) {
        // Right below the drive, as the whole place and as its start.
        await refused('operations/deletefile', {'fs': link, 'remote': 'k'});
        await refused('operations/purge', {'fs': '$link/sub', 'remote': ''});
      }
    });

    test('another case, backslashes and the long form', () async {
      final d = '$top/d/in-junction';
      await nothingThrough('${d.toUpperCase()}/', 'TO');
      await nothingThrough('${_windows(d)}\\', 'to');
      for (final params in [
        {'fs': '$top/d/', 'remote': r'in-junction\to\k'},
        {'fs': _windows('$top/d/'), 'remote': r'in-junction\to\k'},
        {'fs': '\\\\?\\${_windows(d)}', 'remote': 'to/k'},
        {'fs': '\\\\?\\${_windows('$top/d/')}', 'remote': 'in-junction/to/k'},
      ]) {
        await refused('operations/deletefile', params);
      }
    }, skip: Platform.isWindows ? false : 'Windows');

    test('the 8.3 form is no link', () async {
      final short = _short(home.path);
      expect(short, contains('~'), reason: 'this disk keeps no short names');
      await client.rpc('operations/copyfile', {
        'srcFs': '$short/d/',
        'srcRemote': 'plain/f',
        'dstFs': '$short/d/',
        'dstRemote': 'plain/g',
      });
      await client.rpc('operations/purge', {
        'fs': '$short/d/',
        'remote': 'plain',
      });
      expect(Directory('$top/d/plain').existsSync(), isFalse);
      await refused('operations/deletefile', {
        'fs': '$short/d/in-junction/',
        'remote': 'to/k',
      });
    }, skip: Platform.isWindows ? false : 'Windows');

    test("the system's SHA256 is the same as Dart's", () async {
      final spaced = File('$top/a file')..writeAsStringSync('abc');
      for (final path in [spaced.path, _exe]) {
        final system = await ProgramHashes.system(path);
        expect(system, isNotNull, reason: path);
        expect(system, await ProgramHashes.inDart(path), reason: path);
      }
    });
  });
}

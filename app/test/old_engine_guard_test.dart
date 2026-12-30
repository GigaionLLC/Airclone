// What an rclone before 1.76.1 is not asked to do with links. The first group
// needs no engine. The second runs the one in AIRCLONE_RCLONE, whatever its
// version, and looks that nothing outside the folder changes.
import 'dart:io';

import 'package:airclone/src/state/old_engine_guard.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_test/flutter_test.dart';

final _exe = Platform.environment['AIRCLONE_RCLONE'] ?? '';

class _Engine implements RcloneClient {
  _Engine(this.version, [this.remotes = const {}]);
  final String version;
  final Map<String, Map<String, Object?>> remotes;

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async => switch (method) {
    'core/version' => {'version': version},
    'config/get' => {...?remotes[params!['name']]},
    _ => throw StateError(method),
  };

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late Directory home;
  late String d;
  late String outside;

  setUp(() {
    home = Directory.systemTemp.createTempSync('airclone-guard-');
    addTearDown(() => home.deleteSync(recursive: true));
    d = '${home.path}/d';
    outside = '${home.path}/outside';
    for (final file in ['d/plain/f', 'd/dir/f', 'outside/k', 'outside/sub/k']) {
      File('${home.path}/$file')
        ..createSync(recursive: true)
        ..writeAsStringSync(file);
    }
    Link('$d/dir/in').createSync(outside);
    Link('$d/way').createSync(outside);
  });

  Map<String, String> snapshot() => {
    for (final e in Directory(outside).listSync(recursive: true))
      e.path.substring(outside.length): e is File ? e.readAsStringSync() : '',
  };

  /// Everything that changes something, on what is or holds a link.
  List<(String, Map<String, dynamic>)> onLinks() {
    final fs = '$d/';
    Map<String, dynamic> at(String remote) => {'fs': fs, 'remote': remote};
    Map<String, dynamic> from(String a, String b) => {
      'srcFs': fs,
      'srcRemote': a,
      'dstFs': fs,
      'dstRemote': b,
    };
    return [
      ('operations/deletefile', at('way/k')),
      ('operations/deletefile', at('way')),
      ('operations/rmdir', at('way/sub')),
      ('operations/rmdir', at('dir/in')),
      ('operations/rmdirs', at('dir')),
      ('operations/purge', at('way')),
      ('operations/purge', at('dir')),
      ('operations/delete', {'fs': '$d/dir'}),
      ('operations/mkdir', at('way/new')),
      ('operations/movefile', from('way/k', 'plain/k')),
      ('operations/movefile', from('plain/f', 'way/k')),
      ('operations/copyfile', from('plain/f', 'way/k')),
      (
        'operations/movefile',
        {
          'srcFs': ':local,links=true,copy_links=false:$d',
          'srcRemote': 'way.rclonelink',
          'dstFs': ':local,links=true,copy_links=false:$d',
          'dstRemote': 'moved.rclonelink',
        },
      ),
      ('sync/copy', {'srcFs': '$d/plain', 'dstFs': '$d/dir'}),
      ('sync/sync', {'srcFs': '$d/plain', 'dstFs': '$d/dir'}),
      ('sync/sync', {'srcFs': '$d/plain', 'dstFs': '$d/way'}),
      ('sync/move', {'srcFs': '$d/dir', 'dstFs': '$d/new'}),
      ('sync/bisync', {'path1': '$d/plain', 'path2': '$d/dir'}),
      (
        'core/command',
        {
          'command': 'purge',
          'arg': ['$d/dir'],
        },
      ),
    ];
  }

  group('before 1.76.1', () {
    for (final version in ['v1.73.5', 'v1.74.4', 'v1.75.2']) {
      test('$version is refused everything on a link', () async {
        final guard = OldEngineGuard(_Engine(version));
        for (final (method, params) in onLinks()) {
          await expectLater(
            guard.check(method, params),
            throwsA(
              isA<RcloneException>().having(
                (e) => e.message,
                'message',
                contains('Switch to rclone 1.76.1'),
              ),
            ),
            reason: '$method $params',
          );
        }
      });
    }

    test('ordinary files and folders go on working', () async {
      final guard = OldEngineGuard(_Engine('v1.73.5'));
      for (final (method, params) in <(String, Map<String, dynamic>)>[
        ('operations/deletefile', {'fs': '$d/', 'remote': 'plain/f'}),
        ('operations/purge', {'fs': '$d/', 'remote': 'plain'}),
        ('sync/copy', {'srcFs': '$d/plain', 'dstFs': '$d/new'}),
        ('operations/list', {'fs': '$d/', 'remote': 'way'}),
        ('operations/purge', {'fs': 'drive:', 'remote': 'x'}),
      ]) {
        final cloud = OldEngineGuard(
          _Engine('v1.73.5', {
            'drive': {'type': 'drive'},
          }),
        );
        await (params['fs'] == 'drive:' ? cloud : guard).check(method, params);
      }
    });

    test('a link is found through remotes on the disk', () async {
      final guard = OldEngineGuard(
        _Engine('v1.75.2', {
          'mine': {'type': 'alias', 'remote': '$d/dir'},
          'all': {'type': 'union', 'upstreams': '$d/plain $d/dir'},
          'two': {'type': 'combine', 'upstreams': 'a=$d/plain b=$d/dir'},
          'locked': {'type': 'crypt', 'remote': '$d/dir'},
        }),
      );
      for (final (fs, path) in [
        ('mine:', ''),
        ('all:', ''),
        ('two:', 'b'),
        ('locked:', 'anything'),
      ]) {
        await expectLater(
          guard.check('operations/purge', {'fs': fs, 'remote': path}),
          throwsA(isA<RcloneException>()),
          reason: fs,
        );
      }
      await guard.check('operations/purge', {'fs': 'two:', 'remote': 'a'});
    });

    test('what cannot be found out is refused', () async {
      final guard = OldEngineGuard(_Engine('v1.75.2'));
      await expectLater(
        guard.check('operations/purge', {'fs': 'unknown:', 'remote': 'x'}),
        throwsA(isA<RcloneException>()),
      );
    });
  });

  test('1.76.1 is asked about nothing', () async {
    final guard = OldEngineGuard(_Engine('v1.76.1'));
    for (final (method, params) in onLinks()) {
      await guard.check(method, params);
    }
  });

  test('the engine: what a link leads to stays, whatever is asked', () async {
    File('${home.path}/r.conf').writeAsStringSync('');
    final client = HttpRcloneClient(
      instanceTag: 'old-guard',
      rclonePath: _exe,
      configPath: '${home.path}/r.conf',
    );
    await client.start();
    addTearDown(client.quit);
    client.before = OldEngineGuard(client).check;
    final version = (await client.rpc('core/version'))['version'] as String;
    if (version.startsWith('v1.76.1')) return;
    final before = snapshot();
    for (final (method, params) in onLinks()) {
      await expectLater(
        client.rpc(method, params),
        throwsA(isA<RcloneException>()),
        reason: '$method $params',
      );
      expect(snapshot(), before, reason: '$method $params');
    }
    await client.rpc('operations/copyfile', {
      'srcFs': '$d/',
      'srcRemote': 'plain/f',
      'dstFs': '$d/',
      'dstRemote': 'plain/g',
    });
    await client.rpc('operations/purge', {'fs': '$d/', 'remote': 'plain'});
    expect(Directory('$d/plain').existsSync(), isFalse);
    expect(snapshot(), before);
  }, skip: _exe.isEmpty ? 'AIRCLONE_RCLONE' : false);
}

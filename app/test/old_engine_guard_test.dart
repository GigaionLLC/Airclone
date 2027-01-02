// What an rclone before 1.76.1 is not asked to do with links. The first group
// needs no engine. The second runs the one in AIRCLONE_RCLONE, whatever its
// version, and looks that nothing outside the folder changes.
import 'dart:async';
import 'dart:io';

import 'package:airclone/src/assistant/errors.dart';
import 'package:airclone/src/state/old_engine_guard.dart';
import 'package:airclone/src/webui/webui_rc_policy.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_test/flutter_test.dart';

import 'assistant_rig.dart';

final _exe = Platform.environment['AIRCLONE_RCLONE'] ?? '';

/// librclone as the client sees it: notes what reaches it, answers the version.
class _Library implements LibrcloneEngine {
  _Library(this.version);
  final String version;
  final reached = <String>[];

  @override
  Future<(int, String)> rpc(String method, String input) async {
    if (method == 'core/version') return (200, '{"version":"$version"}');
    reached.add(method);
    return (200, '{}');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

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
      // Only two-way sync knows a dry run of its own: these would be done.
      ('operations/deletefile', {...at('way/k'), 'dryRun': true}),
      ('sync/copy', {'srcFs': '$d/plain', 'dstFs': '$d/way', 'dryRun': true}),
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

  test('a dry run of two-way sync changes nothing and runs', () async {
    await OldEngineGuard(_Engine('v1.75.2')).check('sync/bisync', {
      'path1': '$d/way',
      'path2': '$d/plain',
      'dryRun': true,
    });
  });

  group('a command in the words of rclone', () {
    Future<void> ask(List<String> words, {Object? opt}) =>
        OldEngineGuard(_Engine('v1.75.2')).check('core/command', {
          'command': words.first,
          'arg': words.sublist(1),
          'opt': ?opt,
        });
    final refused = throwsA(isA<RcloneException>());

    test('only what just reads runs', () async {
      for (final words in const [
        ['version'],
        ['ls', 'a:', '--max-depth', '1'],
        ['lsjson', 'a:x', '-R'],
        ['check', 'a:', 'b:', '--one-way'],
        ['tree', 'a:', '-a'],
      ]) {
        await ask(words);
      }
    });

    test('everything else is refused', () async {
      for (final words in const [
        ['bisync', 'a', 'b'],
        ['bisync', 'a', 'b', '--dry-run'],
        ['-v', 'bisync', 'a', 'b'],
        ['--config', 'x', 'ls'],
        ['rc', 'sync/bisync', '--loopback'],
        ['--', 'bisync', 'a', 'b'],
        ['ls', '--', 'a:'],
        ['copy', 'a', 'b'],
        ['delete', 'a'],
        ['archive', 'create', 'a', 'b'],
        ['BISYNC', 'a', 'b'],
        ['ncdu', 'a:'],
        ['ls', 'a:', '--rc'],
        ['ls', 'a:', '--rc=true'],
        ['ls', 'a:', '--rc-addr=x'],
        ['ls', 'a:', '--rc', '--rc-addr', 'x', '--rc-no-auth'],
        ['ls', 'a:', '--log-file', 'way/k'],
        ['ls', 'a:', '--log-file=way/k'],
        ['check', 'a:', 'b:', '--combined', 'way/k'],
        ['tree', 'a:', '-o', 'way/k'],
        ['tree', 'a:', '-aoway/k'],
      ]) {
        await expectLater(ask(words), refused, reason: words.join(' '));
      }
      await expectLater(ask(['ls'], opt: {'log-file': 'way/k'}), refused);
    });

    test('several calls in one are refused', () async {
      final guard = OldEngineGuard(_Engine('v1.75.2'));
      await expectLater(guard.check('job/batch', {}), refused);
      await expectLater(guard.check('backend/command', {}), refused);
    });
  });

  group('the look ends', () {
    Matcher says(String words) => throwsA(
      isA<RcloneException>().having(
        (e) => e.message,
        'message',
        contains(words),
      ),
    );

    test('when it takes too long', () async {
      final guard = OldEngineGuard(_Engine('v1.75.2'), limit: Duration.zero);
      await expectLater(
        guard.check('operations/purge', {'fs': '$d/', 'remote': 'plain'}),
        says('took too long'),
      );
    });

    test('when the one who asked stops', () async {
      final guard = OldEngineGuard(_Engine('v1.75.2'));
      await expectLater(
        runZoned(
          () =>
              guard.check('operations/purge', {'fs': '$d/', 'remote': 'plain'}),
          zoneValues: {kLookStopped: () => true},
        ),
        says('Stopped while looking'),
      );
    });

    test('a huge folder, with the app going on meanwhile', () async {
      for (var i = 0; i < 200; i++) {
        final folder = Directory('$d/many/$i')..createSync(recursive: true);
        for (var j = 0; j < 250; j++) {
          File('${folder.path}/$j').createSync();
        }
      }
      var beats = 0;
      var last = DateTime.now();
      var pause = Duration.zero;
      final beat = Timer.periodic(const Duration(milliseconds: 5), (_) {
        beats++;
        final now = DateTime.now();
        if (now.difference(last) > pause) pause = now.difference(last);
        last = now;
      });
      final watch = Stopwatch()..start();
      await OldEngineGuard(
        _Engine('v1.75.2'),
      ).check('operations/purge', {'fs': '$d/', 'remote': 'many'});
      beat.cancel();
      // ignore: avoid_print
      print(
        '50,000 files: ${watch.elapsedMilliseconds} ms, '
        'longest pause ${pause.inMilliseconds} ms',
      );
      expect(beats, greaterThan(0));
      expect(pause, lessThan(const Duration(milliseconds: 500)));
    });
  });

  test('1.76.1 is asked about nothing', () async {
    final guard = OldEngineGuard(_Engine('v1.76.1'));
    for (final (method, params) in onLinks()) {
      await guard.check(method, params);
    }
  });

  group('in front of the engine inside the app', () {
    FfiRcloneClient client(_Library library) {
      final ffi = FfiRcloneClient(libraryPath: '', engine: library);
      ffi.before = OldEngineGuard(ffi).check;
      return ffi;
    }

    test('nothing on a link, and no two-way sync, reaches it', () async {
      final library = _Library('v1.75.2');
      final ffi = client(library);
      final refused = [
        ...onLinks(),
        ('sync/bisync', <String, dynamic>{'path1': d, 'path2': outside}),
        ('job/batch', <String, dynamic>{'inputs': <Object>[]}),
        ('core/command', <String, dynamic>{'command': 'copy'}),
      ];
      for (final (method, params) in refused) {
        await expectLater(
          ffi.rpc(method, params),
          throwsA(isA<RcloneException>()),
          reason: '$method $params',
        );
      }
      await expectLater(
        ffi.putObject('$d/', 'way/k', Stream.value([1])),
        throwsA(isA<RcloneException>()),
      );
      expect(library.reached.where((m) => m != 'config/get'), isEmpty);
    });

    test('ordinary folders and 1.76.1 go on working', () async {
      final old = _Library('v1.75.2');
      await client(
        old,
      ).rpc('operations/purge', {'fs': '$d/', 'remote': 'plain'});
      expect(old.reached, ['operations/purge']);
      final current = _Library('v1.76.1');
      await client(
        current,
      ).rpc('operations/purge', {'fs': '$d/', 'remote': 'way'});
      expect(current.reached, ['operations/purge']);
    });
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

  test('the engine: two-way sync by no command, whichever way in', () async {
    final config = File('${home.path}/r.conf')..writeAsStringSync('');
    final client = HttpRcloneClient(
      instanceTag: 'old-commands',
      rclonePath: _exe,
      configPath: config.path,
    );
    await client.start();
    addTearDown(client.quit);
    client.before = OldEngineGuard(client).check;
    final version = (await client.rpc('core/version'))['version'] as String;
    if (version.startsWith('v1.76.1')) return;
    final words = ['bisync', '$d/plain', '$d/dir', '--resync'];
    final refused = throwsA(isA<RcloneException>());
    final before = snapshot();
    // The console and what was saved from it.
    for (final command in [
      words,
      ['-v', ...words],
      ['rc', 'sync/bisync'],
    ]) {
      await expectLater(
        client.commandStream(command.first, command.sublist(1)),
        refused,
      );
      // The Assistant and airclone-cli.
      await expectLater(client.startCommand(command), refused);
      // The rc method itself. The Web UI never forwards it.
      await expectLater(
        client.rpc('core/command', {
          'command': command.first,
          'arg': command.sublist(1),
        }),
        refused,
      );
    }
    // What the Web UI does forward.
    await expectLater(
      client.rpc('sync/bisync', {'path1': '$d/plain', 'path2': '$d/dir'}),
      refused,
    );
    expect(rcPolicyFor('core/command').allowed, isFalse);
    expect(File('$d/dir/f').existsSync(), isTrue);
    expect(Directory('$d/dir').listSync(), hasLength(2));
    expect(snapshot(), before);

    // And through the Assistant's own console, as airclone-cli asks it.
    final rig = AssistantRig(client);
    await rig.consoleOn();
    for (final command in [
      words,
      ['-v', ...words],
    ]) {
      await expectLater(
        rig.ask('console', {'words': command, 'cwd': home.path}, by: terminal),
        throwsA(isA<AssistantError>()),
        reason: command.join(' '),
      );
    }
    expect(Directory('$d/dir').listSync(), hasLength(2));
    expect(snapshot(), before);
  }, skip: _exe.isEmpty ? 'AIRCLONE_RCLONE' : false);
}

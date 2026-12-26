import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import 'support/binary.dart';
import 'support/fake_bridge.dart';

void main() {
  late String binary;

  setUpAll(() async {
    binary = await compileCliBinary();
  });

  Future<({FakeBridgeApp app, Map<String, String> env})> startApp(
    FakeFrameHandler? onCall,
  ) async {
    final temp = await Directory.systemTemp.createTemp('airclone_cli_test_');
    final env = await baseEnv(temp);
    final app = FakeBridgeApp(Directory(env['XDG_RUNTIME_DIR']!));
    await app.start();
    addTearDown(() async {
      await app.close();
      await temp.delete(recursive: true);
    });
    app.onCall = (session, frame) async {
      await onCall?.call(session, frame);
    };
    return (app: app, env: env);
  }

  List<Map<String, Object?>> callsOf(FakeBridgeApp app) => [
    for (final session in app.sessions)
      for (final frame in session.received)
        if (frame['op'] == 'call' || frame['op'] == 'settings') frame,
  ];

  test('places text and JSON goldens plus hello contract', () async {
    final ctx = await startApp((session, frame) async {
      await session.sendResult('${frame['id']}', {
        'places': [
          {
            'id': 'p_3fa9c2d18a01',
            'name': 'Google Drive',
            'kind': 'cloud',
            'type': 'drive',
            'roots': ['Backups'],
          },
          {
            'id': 'p_local',
            'name': 'This device',
            'kind': 'localFolder',
            'type': 'folder',
            'roots': [],
          },
        ],
      });
    });

    final text = await runCliBinary(binary, ['places'], environment: ctx.env);
    expect(text.exitCode, 0);
    expect(text.stdout, File('test/golden/places_text.txt').readAsStringSync());
    expect(text.stderr, isEmpty);

    final json = await runCliBinary(binary, [
      'places',
      '--json',
    ], environment: ctx.env);
    expect(json.exitCode, 0);
    expect(json.stdout, File('test/golden/places_json.txt').readAsStringSync());
    expect(json.stderr, isEmpty);

    final hellos = [
      for (final s in ctx.app.sessions)
        for (final f in s.received)
          if (f['op'] == 'hello') f,
    ];
    expect(hellos, isNotEmpty);
    final hello = hellos.first;
    expect(hello['v'], 1);
    expect(hello['mode'], 'cli');
    expect(hello['only'], isNull);
    expect((hello['client'] as Map)['name'], isA<String>());
    expect((hello['client'] as Map)['version'], isA<String>());
    final calls = callsOf(ctx.app);
    expect(calls, hasLength(2));
    expect(calls.first['command'], 'places');
    expect(calls.first['args'], isEmpty);
  });

  test(
    'ls text and JSON goldens, hostile shown, limit and colon path',
    () async {
      final ctx = await startApp((session, frame) async {
        final args = (frame['args'] as Map).cast<String, Object?>();
        await session.sendResult('${frame['id']}', {
          'place': 'p_3fa9c2d18a01',
          'path': args['path'],
          'entries': [
            {
              'name': 'Photos',
              'isDir': true,
              'size': 0,
              'modTime': '2026-12-20T12:00:00Z',
              'mime': '',
            },
            {
              'name': 'bad\u001b[31m.txt',
              'isDir': false,
              'size': 12,
              'modTime': '2026-12-20T12:00:00Z',
              'mime': 'text/plain',
              'shown': 'badU+001B[31m.txt',
            },
          ],
        });
      });

      final text = await runCliBinary(binary, [
        'ls',
        'Google Drive:Backups',
      ], environment: ctx.env);
      expect(text.exitCode, 0);
      expect(text.stdout, File('test/golden/ls_text.txt').readAsStringSync());
      expect(text.stdout, isNot(contains('\u001b')));

      final json = await runCliBinary(binary, [
        'ls',
        'Google Drive:Backups',
        '--limit',
        '25',
        '--json',
      ], environment: ctx.env);
      expect(json.exitCode, 0);
      expect(json.stdout, File('test/golden/ls_json.txt').readAsStringSync());
      expect(json.stdout, isNot(contains('\u001b')));
      expect((jsonDecode(json.stdout) as Map)['ok'], true);

      final calls = callsOf(ctx.app);
      expect(calls[0]['command'], 'list');
      expect((calls[0]['args'] as Map)['place'], 'Google Drive');
      expect((calls[0]['args'] as Map)['path'], 'Backups');
      expect((calls[0]['args'] as Map).containsKey('limit'), isFalse);
      expect((calls[1]['args'] as Map)['limit'], 25);

      // Colons inside a path stay part of the path.
      final colon = await runCliBinary(binary, [
        'stat',
        'Google Drive:dir:a:b',
        '--json',
      ], environment: ctx.env);
      expect(colon.exitCode, 0);
      final colonCall = callsOf(ctx.app).last;
      expect((colonCall['args'] as Map)['place'], 'Google Drive');
      expect((colonCall['args'] as Map)['path'], 'dir:a:b');
    },
  );

  test('all section 4 commands send the right typed bridge calls', () async {
    final ctx = await startApp((session, frame) async {
      final id = '${frame['id']}';
      final command = frame['command'] as String;
      final args = (frame['args'] as Map).cast<String, Object?>();
      switch (command) {
        case 'search':
          await session.sendResult(id, {
            'hits': [
              {
                'name': 'invoice.pdf',
                'path': '2026/invoice.pdf',
                'isDir': false,
              },
            ],
            'scanned': 1234,
          }, truncated: false);
        case 'details':
          await session.sendResult(id, {
            'name': 'report.pdf',
            'path': 'Docs/report.pdf',
            'isDir': false,
            'size': 2100000,
            'modTime': '2026-12-20T12:00:00Z',
            'mime': 'application/pdf',
            'features': ['Copy'],
            'quota': null,
          });
        case 'folder_size':
          await session.sendResult(id, {
            'files': 1234,
            'bytes': 56700000000,
            'sizeless': 2,
            'complete': true,
          });
        case 'read_file':
          await session.sendResult(id, {
            'path': args['path'],
            'bytes': 5,
            'mime': 'text/plain',
            'text': 'h\u00e9llo',
            'truncated': false,
          });
        case 'new_folder':
          await session.sendResult(id, {
            'path': 'Backups/New',
            'created': true,
            'dryRun': args['dryRun'] ?? false,
          });
        case 'copy':
          await session.sendResult(id, {
            'jobId': 12,
            'status': 'done',
            'files': 3,
            'bytes': 4200000,
            'dryRun': args['dryRun'] ?? false,
          });
        case 'move':
          await session.sendResult(id, {
            'jobId': 13,
            'status': 'done',
            'files': 3,
            'bytes': 4200000,
            'dryRun': args['dryRun'] ?? false,
          });
        case 'rename':
          await session.sendResult(id, {
            'path': 'Docs/report-2026.pdf',
            'ok': true,
            'dryRun': args['dryRun'] ?? false,
          });
        case 'delete':
          await session.sendResult(id, {
            'report': {
              'deleted': 2,
              'binned': 2,
              'failed': 0,
              'refused': 0,
              'stopped': false,
            },
            'approval': 'approved',
            if (args['dryRun'] == true) 'dryRun': true,
          });
        case 'tasks':
          if (args['action'] == 'list') {
            await session.sendResult(id, {
              'tasks': [
                {
                  'id': 't_ab12',
                  'name': 'Nightly backup',
                  'src': 'Drive:Photos',
                  'dst': 'NAS:Backup',
                  'mode': 'copy',
                  'schedule': 'daily',
                  'lastRun': '2026-12-25T03:00:00Z',
                },
              ],
            });
          } else {
            await session.sendResult(id, {'jobId': 16, 'status': 'done'});
          }
        case 'transfers':
          if (args['action'] == 'list') {
            await session.sendResult(id, {
              'transfers': [
                {
                  'jobId': 12,
                  'type': 'copy',
                  'state': 'running',
                  'bytes': 1764000,
                  'total': 4200000,
                  'speed': 1250000,
                  'error': null,
                },
              ],
            });
          } else {
            await session.sendResult(id, {'stopped': true});
          }
      }
    });

    Future<ProcessResult> run(List<String> args) =>
        runCliBinary(binary, args, environment: ctx.env);

    final find = await run([
      'find',
      'Google Drive:Backups',
      'invoice',
      '2026',
      '--limit',
      '10',
    ]);
    expect(find.exitCode, 0);
    expect(find.stdout, '2026/invoice.pdf\n');
    final stat = await run(['stat', 'Google Drive:Docs/report.pdf']);
    expect(stat.exitCode, 0);
    expect(
      stat.stdout,
      'file  report.pdf  2.1 MB  2026-12-20 12:00  application/pdf\n',
    );
    final size = await run(['size', 'Google Drive:Backups', '--timeout', '30']);
    expect(size.exitCode, 0);
    expect(size.stdout, '1234 files, 56.7 GB (2 unknown)\n');
    final cat = await run(['cat', 'Google Drive:Notes/a.txt']);
    expect(cat.exitCode, 0);
    expect(cat.stdout, 'h\u00e9llo');
    final catJson = await run(['cat', 'Google Drive:Notes/a.txt', '--json']);
    expect(catJson.exitCode, 0);
    expect((jsonDecode(catJson.stdout) as Map)['data']['text'], 'h\u00e9llo');
    final mkdir = await run(['mkdir', 'Google Drive:Backups/New']);
    expect(mkdir.exitCode, 0);
    expect(mkdir.stdout, 'Created Backups/New\n');
    final mkdirDry = await run([
      'mkdir',
      'Google Drive:Backups/New',
      '--dry-run',
      '--json',
    ]);
    expect(mkdirDry.exitCode, 2);
    expect(
      ((jsonDecode(mkdirDry.stdout) as Map)['error'] as Map)['code'],
      'bad_arguments',
    );
    final copy = await run([
      'copy',
      'Google Drive:Photos',
      'NAS:Backup/Photos',
    ]);
    expect(copy.exitCode, 0);
    expect(copy.stdout, 'Copied Photos → Backup/Photos (3 files, 4.2 MB)\n');
    final move = await run([
      'move',
      'Google Drive:Photos',
      'NAS:Backup/Photos',
      '--dry-run',
    ]);
    expect(move.exitCode, 0);
    expect(move.stdout, 'Would move Photos → Backup/Photos\n');
    final rename = await run([
      'rename',
      'Google Drive:Docs/report.pdf',
      'report-2026.pdf',
    ]);
    expect(rename.exitCode, 0);
    expect(rename.stdout, 'Renamed report.pdf → report-2026.pdf\n');
    final delete = await run([
      'delete',
      'Google Drive:Temp/a.txt',
      'Google Drive:Temp/b.txt',
    ]);
    expect(delete.exitCode, 0);
    expect(delete.stdout, 'Moved 2 items to Trash\n');
    final deleteDry = await run([
      'delete',
      'Google Drive:Temp/a.txt',
      '--dry-run',
      '--json',
    ]);
    expect(deleteDry.exitCode, 0);
    expect((jsonDecode(deleteDry.stdout) as Map)['data']['dryRun'], true);
    final taskList = await run(['task', 'list']);
    expect(taskList.exitCode, 0);
    expect(
      taskList.stdout,
      contains('t_ab12  Nightly backup  copy  daily  last 2026-12-25 03:00'),
    );
    final taskRun = await run(['task', 'run', 't_ab12', '--wait', '--json']);
    expect(taskRun.exitCode, 0);
    expect((jsonDecode(taskRun.stdout) as Map)['data'], {
      'jobId': 16,
      'status': 'done',
    });
    final transfers = await run(['transfers']);
    expect(transfers.exitCode, 0);
    expect(transfers.stdout, '12  copy  running  42%\n');
    final stop = await run(['stop', '12', '--json']);
    expect(stop.exitCode, 0);
    expect((jsonDecode(stop.stdout) as Map)['data'], {'stopped': true});

    final calls = callsOf(ctx.app);
    List<Map<String, Object?>> argsFor(String command, Map args) {
      return calls
          .where((f) => f['command'] == command)
          .map((f) => (f['args'] as Map).cast<String, Object?>())
          .where(
            (a) =>
                a.length == args.length &&
                args.entries.every(
                  (e) => jsonEncode(a[e.key]) == jsonEncode(e.value),
                ),
          )
          .toList();
    }

    expect(
      argsFor('search', {
        'place': 'Google Drive',
        'path': 'Backups',
        'query': 'invoice 2026',
        'limit': 10,
      }),
      hasLength(1),
    );
    expect(
      argsFor('details', {'place': 'Google Drive', 'path': 'Docs/report.pdf'}),
      hasLength(1),
    );
    expect(
      argsFor('folder_size', {
        'place': 'Google Drive',
        'path': 'Backups',
        'timeout': 30,
      }),
      hasLength(1),
    );
    expect(
      argsFor('read_file', {'place': 'Google Drive', 'path': 'Notes/a.txt'}),
      hasLength(2),
    );
    expect(
      argsFor('new_folder', {
        'place': 'Google Drive',
        'parent': 'Backups',
        'name': 'New',
      }),
      hasLength(1),
    );
    expect(
      argsFor('copy', {
        'srcPlace': 'Google Drive',
        'srcPath': 'Photos',
        'dstPlace': 'NAS',
        'dstPath': 'Backup/Photos',
      }),
      hasLength(1),
    );
    expect(
      argsFor('move', {
        'srcPlace': 'Google Drive',
        'srcPath': 'Photos',
        'dstPlace': 'NAS',
        'dstPath': 'Backup/Photos',
        'dryRun': true,
      }),
      hasLength(1),
    );
    expect(
      argsFor('rename', {
        'place': 'Google Drive',
        'path': 'Docs/report.pdf',
        'newName': 'report-2026.pdf',
      }),
      hasLength(1),
    );
    expect(
      argsFor('delete', {
        'place': 'Google Drive',
        'paths': ['Temp/a.txt', 'Temp/b.txt'],
      }),
      hasLength(1),
    );
    expect(
      argsFor('delete', {
        'place': 'Google Drive',
        'paths': ['Temp/a.txt'],
        'dryRun': true,
      }),
      hasLength(1),
    );
    expect(argsFor('tasks', {'action': 'list'}), hasLength(1));
    expect(
      argsFor('tasks', {'action': 'run', 'taskId': 't_ab12'}),
      hasLength(1),
    );
    expect(argsFor('transfers', {'action': 'list'}), hasLength(1));
    expect(argsFor('transfers', {'action': 'stop', 'jobId': 12}), hasLength(1));
  });

  test('exit codes follow the plan table for every error family', () async {
    const expectations = {
      'approval_declined': 3,
      'approval_timeout': 3,
      'approval_stale': 3,
      'needs_approval': 3,
      'not_allowed_place': 4,
      'not_allowed_permission': 4,
      'path_outside': 4,
      'link_outside': 4,
      'limit': 4,
      'binary': 4,
      'too_large': 4,
      'no_window': 4,
      'off': 4,
      'cli_off': 4,
      'host_unavailable': 4,
      'busy': 4,
      'handover': 4,
      'config_locked': 2,
      'engine': 2,
      'bad_request': 2,
      'place_unclear': 2,
      'settings_damaged': 4,
      'not_found': 1,
      'exists': 1,
      'cancelled': 1,
      'something_odd': 1,
    };
    String currentCode = 'not_found';
    final ctx = await startApp((session, frame) async {
      await session.sendError(
        '${frame['id']}',
        currentCode,
        'Message for $currentCode.',
      );
    });

    for (final entry in expectations.entries) {
      currentCode = entry.key;
      final text = await runCliBinary(binary, ['places'], environment: ctx.env);
      expect(text.exitCode, entry.value, reason: '${entry.key} text');
      expect(text.stdout, isEmpty, reason: '${entry.key} text stdout');
      expect(text.stderr, contains('Message for ${entry.key}.'));

      final json = await runCliBinary(binary, [
        'places',
        '--json',
      ], environment: ctx.env);
      expect(json.exitCode, entry.value, reason: '${entry.key} json');
      final decoded = jsonDecode(json.stdout) as Map;
      expect(decoded['ok'], false);
      expect((decoded['error'] as Map)['code'], entry.key);
      expect((decoded['error'] as Map)['message'], 'Message for ${entry.key}.');
      expect(json.stderr, isEmpty);
    }
  });

  test(
    'error frame code and message are carried into the JSON envelope',
    () async {
      final ctx = await startApp((session, frame) async {
        await session.send({
          'op': 'error',
          'id': frame['id'],
          'code': 'approval_declined',
          'message': 'You declined; nothing was done.',
        });
      });
      final json = await runCliBinary(binary, [
        'delete',
        'Google Drive:x',
        '--json',
      ], environment: ctx.env);
      expect(json.exitCode, 3);
      final error = (jsonDecode(json.stdout) as Map)['error'] as Map;
      expect(error['code'], 'approval_declined');
      expect(error['message'], 'You declined; nothing was done.');
    },
  );

  test(
    'bad arguments and unknown flags exit 2; JSON envelope on stdout',
    () async {
      final temp = await Directory.systemTemp.createTemp('airclone_bad_args_');
      addTearDown(() => temp.delete(recursive: true));
      final env = await baseEnv(temp);

      final cases = <List<String>>[
        ['bogus'],
        ['ls'],
        ['ls', 'a', 'b'],
        ['ls', 'Drive:x', '--limit', '0'],
        ['ls', 'Drive:x', '--limit', 'x'],
        ['ls', 'Drive:x', '--bogus'],
        ['ls', ':x'],
        ['mkdir', 'Drive:'],
        ['mkdir', 'Drive:a/'],
        ['rename', 'Drive:a'],
        ['delete'],
        ['delete', 'A:x', 'B:y'],
        ['stop', 'abc'],
        ['stop', '-1'],
        ['task'],
        ['task', 'nope'],
        ['task', 'run'],
        ['cli'],
        ['cli', 'bogus'],
        ['mcp'],
        ['mcp', 'allow', 'Drive'],
        ['mcp', 'allow', 'Drive', 'nope'],
        ['--only', 'look', 'places'],
        ['--mcp', 'places'],
        ['--mcp', '--only', 'write'],
        [],
      ];
      for (final args in cases) {
        final result = await runCliBinary(binary, args, environment: env);
        expect(result.exitCode, 2, reason: '$args');
        expect(result.stdout, isEmpty, reason: '$args');
        expect(result.stderr, startsWith('airclone: '), reason: '$args');

        final json = await runCliBinary(binary, [
          ...args,
          '--json',
        ], environment: env);
        expect(json.exitCode, 2, reason: '$args --json');
        final decoded = jsonDecode(json.stdout) as Map;
        expect(decoded['ok'], false, reason: '$args');
        expect(
          (decoded['error'] as Map)['code'],
          'bad_arguments',
          reason: '$args',
        );
      }
    },
  );

  test('help works without display or bridge and matches goldens', () async {
    final temp = await Directory.systemTemp.createTemp('airclone_help_');
    addTearDown(() => temp.delete(recursive: true));
    final env = await baseEnv(temp);

    final root = await runCliBinary(binary, ['--help'], environment: env);
    expect(root.exitCode, 0);
    expect(root.stdout, File('test/golden/help_root.txt').readAsStringSync());
    expect(root.stderr, isEmpty);

    final lsHelp = await runCliBinary(binary, [
      'ls',
      '--help',
    ], environment: env);
    expect(lsHelp.exitCode, 0);
    expect(
      lsHelp.stdout,
      '${File('test/golden/help_ls.txt').readAsStringSync()}\n',
    );
    expect(lsHelp.stdout.split('\n').length - 1, inInclusiveRange(8, 20));

    final mcpHelp = await runCliBinary(binary, [
      '--mcp',
      '--help',
    ], environment: env);
    expect(mcpHelp.exitCode, 0);
    expect(mcpHelp.stdout, contains('--only look|read'));
    expect(mcpHelp.stdout.split('\n').length - 1, inInclusiveRange(8, 20));

    final cliHelp = await runCliBinary(binary, [
      'cli',
      '--help',
    ], environment: env);
    expect(cliHelp.exitCode, 0);
    expect(cliHelp.stdout, contains('typed yes'));
  });

  test(
    'missing sibling app gives a clear exit 2 and starts nothing from PATH',
    () async {
      final temp = await Directory.systemTemp.createTemp('airclone_missing_');
      addTearDown(() => temp.delete(recursive: true));
      final env = await baseEnv(temp);
      // Put a fake airclone on PATH that would touch a marker if ever executed.
      final pathDir = Directory('${temp.path}/bin');
      await pathDir.create();
      final marker = '${temp.path}/path-was-used';
      final pathApp = File('${pathDir.path}/airclone');
      await pathApp.writeAsString('#!/bin/sh\necho used > "$marker"\n');
      await Process.run('chmod', ['+x', pathApp.path]);
      env['PATH'] = '${pathDir.path}:${env['PATH']}';

      final result = await runCliBinary(binary, ['places'], environment: env);
      expect(result.exitCode, 2);
      expect(result.stdout, isEmpty);
      expect(result.stderr, contains('not found beside this program'));
      expect(File(marker).existsSync(), isFalse);
    },
  );

  test(
    'spawns the app beside the executable with --assistant-host and retries',
    () async {
      final temp = await Directory.systemTemp.createTemp('airclone_spawn_');
      addTearDown(() => temp.delete(recursive: true));
      final binDir = Directory('${temp.path}/bin')..createSync();
      final helper = '${binDir.path}/airclone-cli';
      await File(binary).copy(helper);
      final script = File('${temp.path}/fake_server.py');
      await script.writeAsString('''
import socket, os, sys, json
path = sys.argv[1]
os.makedirs(os.path.dirname(path), exist_ok=True)
try: os.unlink(path)
except FileNotFoundError: pass
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
s.bind(path); s.listen(1)
os.chmod(os.path.dirname(path), 0o700)
os.chmod(path, 0o600)
c, _ = s.accept()
f = c.makefile("rwb")
try:
    for line in f:
        msg = json.loads(line)
        if msg.get("op") == "hello":
            res = {"op":"welcome","v":1,"app":"1.4.0","assistant":True,"cli":True}
        elif msg.get("op") == "call":
            res = {"op":"result","id":msg["id"],"data":{"places":[{"id":"p_1","name":"Spawned","kind":"cloud","type":"drive","roots":[]}]},"truncated":False,"cursor":None}
        else:
            continue
        f.write((json.dumps(res)+"\\n").encode()); f.flush()
except Exception:
    pass
''');
      final appPath = '${binDir.path}/airclone';
      await File(appPath).writeAsString('''#!/bin/sh
printf "%s" "\$*" > "\$ARGS_FILE"
exec python3 "\$FAKE_SERVER" "\$SOCKET_PATH"
''');
      await Process.run('chmod', ['+x', appPath]);
      final env = await baseEnv(temp);
      env['ARGS_FILE'] = '${temp.path}/args.txt';
      env['FAKE_SERVER'] = script.path;
      env['SOCKET_PATH'] = '${env['XDG_RUNTIME_DIR']}/airclone/bridge.sock';

      final result = await runCliBinary(helper, ['places'], environment: env);
      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(result.stdout, 'Spawned  cloud drive  p_1\n');
      expect(
        File('${temp.path}/args.txt').readAsStringSync(),
        '--assistant-host',
      );
    },
  );

  test(
    'inside an AppImage mount it starts the AppImage file, not the sibling binary',
    () async {
      if (Platform.isWindows) return;
      final temp = await Directory.systemTemp.createTemp('airclone_appimage_');
      addTearDown(() => temp.delete(recursive: true));
      final mount = Directory('${temp.path}/mount')..createSync();
      final binDir = Directory('${mount.path}/usr/bin')
        ..createSync(recursive: true);
      final helper = '${binDir.path}/airclone-cli';
      await File(binary).copy(helper);
      await File(
        '${binDir.path}/airclone',
      ).writeAsString('#!/bin/sh\ntouch "\$SIBLING_FILE"\nexit 0\n');
      await Process.run('chmod', ['+x', '${binDir.path}/airclone']);
      final image = File('${temp.path}/Airclone-x86_64.AppImage');
      await image.writeAsString('''#!/bin/sh
printf "%s" "\$*" > "\$ARGS_FILE"
exec python3 "\$FAKE_SERVER" "\$SOCKET_PATH"
''');
      await Process.run('chmod', ['+x', image.path]);
      final script = File('${temp.path}/fake_server.py');
      await script.writeAsString('''
import socket, os, sys, json
path = sys.argv[1]
os.makedirs(os.path.dirname(path), exist_ok=True)
try: os.unlink(path)
except FileNotFoundError: pass
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
s.bind(path); s.listen(1)
os.chmod(os.path.dirname(path), 0o700)
os.chmod(path, 0o600)
c, _ = s.accept()
f = c.makefile("rwb")
try:
    for line in f:
        msg = json.loads(line)
        if msg.get("op") == "hello":
            res = {"op":"welcome","v":1,"app":"1.4.0","assistant":True,"cli":True}
        elif msg.get("op") == "call":
            res = {"op":"result","id":msg["id"],"data":{"places":[{"id":"p_1","name":"FromAppImage","kind":"cloud","type":"drive","roots":[]}]},"truncated":False,"cursor":None}
        else:
            continue
        f.write((json.dumps(res)+"\\n").encode()); f.flush()
except Exception:
    pass
''');
      final env = await baseEnv(temp);
      env['APPIMAGE'] = image.path;
      env['APPDIR'] = mount.path;
      env['ARGS_FILE'] = '${temp.path}/args.txt';
      env['SIBLING_FILE'] = '${temp.path}/sibling.txt';
      env['FAKE_SERVER'] = script.path;
      env['SOCKET_PATH'] = '${env['XDG_RUNTIME_DIR']}/airclone/bridge.sock';

      final result = await runCliBinary(helper, ['places'], environment: env);
      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(result.stdout, 'FromAppImage  cloud drive  p_1\n');
      expect(
        File('${temp.path}/args.txt').readAsStringSync(),
        '--assistant-host',
      );
      expect(File('${temp.path}/sibling.txt').existsSync(), isFalse);
    },
  );

  test('CLI --timeout sends a typed cancel and exits 1', () async {
    final seen = <Map<String, Object?>>[];
    final ctx = await startApp((session, frame) async {
      seen.add(frame);
      // Never answer.
    });
    final watch = Stopwatch()..start();
    final result = await runCliBinary(binary, [
      'places',
      '--timeout',
      '1',
      '--json',
    ], environment: ctx.env);
    watch.stop();
    expect(result.exitCode, 1);
    expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
    final decoded = jsonDecode(result.stdout) as Map;
    expect(decoded['ok'], false);
    expect((decoded['error'] as Map)['code'], 'cancelled');
    expect((decoded['error'] as Map)['message'], contains('Timed out'));
    final callId = seen.first['id'];
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final cancelled = [
      for (final s in ctx.app.sessions)
        for (final f in s.received)
          if (f['op'] == 'cancel') f,
    ];
    expect(cancelled, isNotEmpty);
    expect(cancelled.first['id'], callId);
  });

  test('size --timeout passes timeout arg to folder_size', () async {
    final ctx = await startApp((session, frame) async {
      final args = (frame['args'] as Map).cast<String, Object?>();
      await session.sendResult('${frame['id']}', {
        'files': 1,
        'bytes': 10,
        'sizeless': 0,
        'complete': true,
        'timeoutSeen': args['timeout'],
      });
    });
    final result = await runCliBinary(binary, [
      'size',
      'Drive:x',
      '--timeout',
      '12',
      '--json',
    ], environment: ctx.env);
    expect(result.exitCode, 0);
    final data = (jsonDecode(result.stdout) as Map)['data'] as Map;
    expect(data['timeoutSeen'], 12);
  });

  test('not_found with more than one colon points to the place id', () async {
    final ctx = await startApp((session, frame) async {
      await session.sendError(
        '${frame['id']}',
        'not_found',
        'There is nothing with that name.',
      );
    });
    final text = await runCliBinary(binary, [
      'stat',
      'Data (D:):Backups',
    ], environment: ctx.env);
    expect(text.exitCode, 1);
    expect(text.stderr, contains('use its id from airclone places'));

    final json = await runCliBinary(binary, [
      'stat',
      'Data (D:):Backups',
      '--json',
    ], environment: ctx.env);
    expect(json.exitCode, 1);
    final error = (jsonDecode(json.stdout) as Map)['error'] as Map;
    expect(error['code'], 'not_found');
    expect(error['message'], contains('use its id from airclone places'));

    final single = await runCliBinary(binary, [
      'stat',
      'Data:Backups',
    ], environment: ctx.env);
    expect(single.exitCode, 1);
    expect(single.stderr, isNot(contains('use its id')));
  });

  test('spawn retry gives up with exit 2 after no bridge appears', () async {
    final temp = await Directory.systemTemp.createTemp(
      'airclone_spawn_timeout_',
    );
    addTearDown(() => temp.delete(recursive: true));
    final binDir = Directory('${temp.path}/bin')..createSync();
    final helper = '${binDir.path}/airclone-cli';
    await File(binary).copy(helper);
    final appPath = '${binDir.path}/airclone';
    await File(appPath).writeAsString('#!/bin/sh\nexit 0\n');
    await Process.run('chmod', ['+x', appPath]);
    final env = await baseEnv(temp);

    final watch = Stopwatch()..start();
    final result = await runCliBinary(helper, ['places'], environment: env);
    watch.stop();
    expect(result.exitCode, 2);
    expect(result.stdout, isEmpty);
    expect(result.stderr, contains('Could not start Airclone'));
    // It really retried close to the 15 s window rather than failing at once.
    expect(watch.elapsed, greaterThan(const Duration(seconds: 14)));
  }, timeout: const Timeout(Duration(seconds: 40)));
}

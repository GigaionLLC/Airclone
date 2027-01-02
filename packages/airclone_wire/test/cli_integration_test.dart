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
    'a welcome warning goes to stderr, never stdout, and --json stays JSON',
    () async {
      const warning =
          'The rclone v1.75.2 program is not downloaded, so rclone v1.76.1 runs '
          'instead.';
      final ctx = await startApp((session, frame) async {
        await session.sendResult('${frame['id']}', {'places': <Object?>[]});
      });
      ctx.app.warning = warning;

      final text = await runCliBinary(binary, ['places'], environment: ctx.env);
      expect(text.exitCode, 0);
      expect(text.stderr, 'airclone: $warning\n');
      expect(text.stdout, isNot(contains(warning)));

      final json = await runCliBinary(binary, [
        'places',
        '--json',
      ], environment: ctx.env);
      expect(json.exitCode, 0);
      expect(json.stderr, 'airclone: $warning\n');
      expect(json.stdout, isNot(contains(warning)));
      final decoded = jsonDecode('${json.stdout}') as Map<String, Object?>;
      expect(decoded['ok'], isTrue);
    },
  );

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
          });
        case 'copy':
          if (args['dryRun'] == true) {
            await session.sendResult(id, {
              'planned': {
                'path': args['srcPath'],
                'newPath': args['dstPath'],
                'isDir': false,
                'bytes': 4200000,
                'replaces': false,
                'asks': false,
              },
            });
          } else {
            await session.sendResult(id, {'jobId': 12, 'status': 'queued'});
          }
        case 'move':
          if (args['dryRun'] == true) {
            await session.sendResult(id, {
              'planned': {
                'path': args['srcPath'],
                'newPath': args['dstPath'],
                'isDir': true,
                'replaces': false,
                'asks': false,
              },
            });
          } else {
            await session.sendResult(id, {'jobId': 13, 'status': 'queued'});
          }
        case 'rename':
          await session.sendResult(id, {'ok': true});
        case 'delete':
          if (args['dryRun'] == true) {
            await session.sendResult(id, {
              'planned': {
                'items': 1,
                'files': 1,
                'bytes': 12,
                'complete': true,
                'toTrash': true,
                'asks': true,
              },
              'report': {
                'deleted': 1,
                'binned': 1,
                'failed': 0,
                'refused': 0,
                'stopped': false,
              },
            });
          } else {
            await session.sendResult(id, {
              'report': {
                'deleted': 2,
                'binned': 2,
                'failed': 0,
                'refused': 0,
                'stopped': false,
              },
              'approval': 'allowed',
            });
          }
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
            await session.sendResult(id, {'jobId': 16, 'status': 'queued'});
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
      '--no-wait',
    ]);
    expect(copy.exitCode, 0);
    expect(
      copy.stdout,
      'Started copy Photos → Backup/Photos (job 12): queued\n',
    );
    final copyDry = await run([
      'copy',
      'Google Drive:Photos',
      'NAS:Backup/Photos',
      '--dry-run',
    ]);
    expect(copyDry.exitCode, 0);
    expect(
      copyDry.stdout,
      'Would copy Photos → Backup/Photos\n'
      '  file, 4.2 MB; replaces: no; asks: no\n',
    );
    final move = await run([
      'move',
      'Google Drive:Photos',
      'NAS:Backup/Photos',
      '--dry-run',
    ]);
    expect(move.exitCode, 0);
    expect(
      move.stdout,
      'Would move Photos → Backup/Photos\n'
      '  folder; replaces: no; asks: no\n',
    );
    final moveQueued = await run([
      'move',
      'Google Drive:Photos',
      'NAS:Backup/Photos',
      '--no-wait',
    ]);
    expect(moveQueued.exitCode, 0);
    expect(
      moveQueued.stdout,
      'Started move Photos → Backup/Photos (job 13): queued\n',
    );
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
    final deleteDryData = (jsonDecode(deleteDry.stdout) as Map)['data'] as Map;
    expect(deleteDryData, {
      'planned': {
        'items': 1,
        'files': 1,
        'bytes': 12,
        'complete': true,
        'toTrash': true,
        'asks': true,
      },
      'report': {
        'deleted': 1,
        'binned': 1,
        'failed': 0,
        'refused': 0,
        'stopped': false,
      },
    });
    final taskList = await run(['task', 'list']);
    expect(taskList.exitCode, 0);
    expect(
      taskList.stdout,
      contains('t_ab12  Nightly backup  copy  daily  last 2026-12-25 03:00'),
    );
    final taskRun = await run(['task', 'run', 't_ab12', '--no-wait', '--json']);
    expect(taskRun.exitCode, 0);
    expect((jsonDecode(taskRun.stdout) as Map)['data'], {
      'jobId': 16,
      'status': 'queued',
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

  test(
    'queued copy, move and task run say started with their job number',
    () async {
      final ctx = await startApp((session, frame) async {
        final id = '${frame['id']}';
        final command = frame['command'] as String;
        final args = (frame['args'] as Map).cast<String, Object?>();
        switch (command) {
          case 'copy':
            await session.sendResult(id, {'jobId': 12, 'status': 'queued'});
          case 'move':
            await session.sendResult(id, {'jobId': 13, 'status': 'queued'});
          case 'tasks':
            await session.sendResult(id, {'jobId': 16, 'status': 'queued'});
          default:
            fail('unexpected $command $args');
        }
      });
      Future<ProcessResult> cli(List<String> args) =>
          runCliBinary(binary, args, environment: ctx.env);

      final copy = await cli([
        'copy',
        'Google Drive:Photos',
        'NAS:Backup/Photos',
        '--no-wait',
      ]);
      expect(copy.exitCode, 0);
      expect(
        copy.stdout,
        'Started copy Photos → Backup/Photos (job 12): queued\n',
      );
      expect(copy.stdout, isNot(contains('Copied')));

      final move = await cli([
        'move',
        'Google Drive:Photos',
        'NAS:Backup/Photos',
        '--no-wait',
      ]);
      expect(move.exitCode, 0);
      expect(
        move.stdout,
        'Started move Photos → Backup/Photos (job 13): queued\n',
      );
      expect(move.stdout, isNot(contains('Moved')));

      final copyJson = await cli([
        'copy',
        'Google Drive:Photos',
        'NAS:Backup/Photos',
        '--no-wait',
        '--json',
      ]);
      expect(copyJson.exitCode, 0);
      expect(jsonDecode(copyJson.stdout), {
        'ok': true,
        'data': {'jobId': 12, 'status': 'queued'},
      });

      final moveJson = await cli([
        'move',
        'Google Drive:Photos',
        'NAS:Backup/Photos',
        '--no-wait',
        '--json',
      ]);
      expect(moveJson.exitCode, 0);
      expect(jsonDecode(moveJson.stdout), {
        'ok': true,
        'data': {'jobId': 13, 'status': 'queued'},
      });

      final task = await cli(['task', 'run', 't_ab12', '--no-wait']);
      expect(task.exitCode, 0);
      expect(task.stdout, 'Started task t_ab12 (job 16): queued\n');
      expect(task.stdout, isNot(contains('Finished')));

      final taskJson = await cli([
        'task',
        'run',
        't_ab12',
        '--no-wait',
        '--json',
      ]);
      expect(taskJson.exitCode, 0);
      expect(jsonDecode(taskJson.stdout), {
        'ok': true,
        'data': {'jobId': 16, 'status': 'queued'},
      });
    },
  );

  test('a dry run shows every planned field in words and in JSON', () async {
    final ctx = await startApp((session, frame) async {
      final id = '${frame['id']}';
      final command = frame['command'] as String;
      final args = (frame['args'] as Map).cast<String, Object?>();
      switch (command) {
        case 'copy':
          await session.sendResult(id, {
            'planned': {
              'path': 'Photos/2026',
              'newPath': 'Backup/Photos/2026',
              'isDir': false,
              'bytes': 4200000,
              'replaces': true,
              'asks': true,
            },
          });
        case 'move':
          await session.sendResult(id, {
            'planned': {
              'path': 'sub',
              'newPath': 'new',
              'isDir': true,
              'replaces': false,
              'asks': false,
            },
          });
        case 'rename':
          if (args['newName'] == 'taken.pdf') {
            await session.sendResult(id, {
              'planned': {
                'path': 'Docs/report.pdf',
                'newPath': 'Docs/taken.pdf',
                'isDir': false,
                'bytes': 2100000,
                'replaces': true,
                'asks': true,
              },
            });
          } else {
            await session.sendResult(id, {
              'planned': {
                'path': 'Docs/report.pdf',
                'newPath': 'Docs/report-2026.pdf',
                'isDir': false,
                'bytes': 2100000,
              },
            });
          }
        case 'delete':
          if ((args['paths'] as List).contains('Temp/a.txt')) {
            await session.sendResult(id, {
              'planned': {
                'items': 2,
                'files': 3,
                'bytes': 8,
                'complete': false,
                'toTrash': true,
                'asks': true,
              },
              'report': {
                'deleted': 2,
                'binned': 2,
                'failed': 0,
                'refused': 0,
                'stopped': false,
              },
            });
          } else {
            await session.sendResult(id, {
              'planned': {
                'items': 1,
                'files': 1,
                'bytes': 5,
                'complete': true,
                'toTrash': false,
                'asks': true,
              },
              'report': {
                'deleted': 1,
                'binned': 0,
                'failed': 0,
                'refused': 0,
                'stopped': false,
              },
            });
          }
      }
    });
    Future<ProcessResult> cli(List<String> args) =>
        runCliBinary(binary, args, environment: ctx.env);

    final copy = await cli([
      'copy',
      'Google Drive:Photos/2026',
      'NAS:Backup/Photos/2026',
      '--dry-run',
    ]);
    expect(copy.exitCode, 0);
    expect(
      copy.stdout,
      'Would copy Photos/2026 → Backup/Photos/2026\n'
      '  file, 4.2 MB; replaces: yes; asks: yes\n',
    );
    final copyJson = await cli([
      'copy',
      'Google Drive:Photos/2026',
      'NAS:Backup/Photos/2026',
      '--dry-run',
      '--json',
    ]);
    expect(copyJson.exitCode, 0);
    expect(jsonDecode(copyJson.stdout), {
      'ok': true,
      'data': {
        'planned': {
          'path': 'Photos/2026',
          'newPath': 'Backup/Photos/2026',
          'isDir': false,
          'bytes': 4200000,
          'replaces': true,
          'asks': true,
        },
      },
    });

    final move = await cli([
      'move',
      'Google Drive:sub',
      'NAS:new',
      '--dry-run',
    ]);
    expect(move.exitCode, 0);
    expect(
      move.stdout,
      'Would move sub → new\n'
      '  folder; replaces: no; asks: no\n',
    );

    final rename = await cli([
      'rename',
      'Google Drive:Docs/report.pdf',
      'report-2026.pdf',
      '--dry-run',
    ]);
    expect(rename.exitCode, 0);
    expect(
      rename.stdout,
      'Would rename Docs/report.pdf → Docs/report-2026.pdf\n'
      '  file, 2.1 MB\n',
    );
    final renameJson = await cli([
      'rename',
      'Google Drive:Docs/report.pdf',
      'report-2026.pdf',
      '--dry-run',
      '--json',
    ]);
    expect(renameJson.exitCode, 0);
    expect(jsonDecode(renameJson.stdout), {
      'ok': true,
      'data': {
        'planned': {
          'path': 'Docs/report.pdf',
          'newPath': 'Docs/report-2026.pdf',
          'isDir': false,
          'bytes': 2100000,
        },
      },
    });

    final taken = await cli([
      'rename',
      'Google Drive:Docs/report.pdf',
      'taken.pdf',
      '--dry-run',
    ]);
    expect(taken.exitCode, 0);
    expect(
      taken.stdout,
      'Would rename Docs/report.pdf → Docs/taken.pdf\n'
      '  file, 2.1 MB; replaces: yes; asks: yes\n',
    );

    final delete = await cli([
      'delete',
      'Google Drive:Temp/a.txt',
      '--dry-run',
    ]);
    expect(delete.exitCode, 0);
    expect(
      delete.stdout,
      'Would move 2 items to Trash: 3 files, 8 B\n'
      '  to Trash: yes; complete: no; asks: yes; '
      'some folders were not counted to the end\n',
    );
    final deleteJson = await cli([
      'delete',
      'Google Drive:Temp/a.txt',
      '--dry-run',
      '--json',
    ]);
    expect(deleteJson.exitCode, 0);
    expect(jsonDecode(deleteJson.stdout), {
      'ok': true,
      'data': {
        'planned': {
          'items': 2,
          'files': 3,
          'bytes': 8,
          'complete': false,
          'toTrash': true,
          'asks': true,
        },
        'report': {
          'deleted': 2,
          'binned': 2,
          'failed': 0,
          'refused': 0,
          'stopped': false,
        },
      },
    });

    final permanent = await cli([
      'delete',
      'Google Drive:Temp/only.txt',
      '--dry-run',
    ]);
    expect(permanent.exitCode, 0);
    expect(
      permanent.stdout,
      'Would delete 1 item for good: 1 file, 5 B\n'
      '  to Trash: no; complete: yes; asks: yes\n',
    );
  });

  test('new folder, rename and saved task answers match the app', () async {
    final ctx = await startApp((session, frame) async {
      final id = '${frame['id']}';
      final command = frame['command'] as String;
      final args = (frame['args'] as Map).cast<String, Object?>();
      switch (command) {
        case 'new_folder':
          await session.sendResult(id, {
            'path': 'Backups/New',
            'created': true,
          });
        case 'rename':
          if (args['newName'] == 'taken.txt') {
            await session.sendResult(id, {'jobId': 5, 'ok': true});
          } else {
            await session.sendResult(id, {'ok': true});
          }
        case 'tasks':
          await session.sendResult(id, {
            'tasks': [
              {
                'id': 't_ab12',
                'name': 'Nightly backup',
                'src': 'Drive:Photos',
                'dst': 'NAS:Backup',
                'mode': 'copy',
                'schedule': '',
                'lastRun': null,
              },
            ],
          });
      }
    });
    Future<ProcessResult> cli(List<String> args) =>
        runCliBinary(binary, args, environment: ctx.env);

    final mkdir = await cli(['mkdir', 'Google Drive:Backups/New']);
    expect(mkdir.exitCode, 0);
    expect(mkdir.stdout, 'Created Backups/New\n');
    final mkdirJson = await cli([
      'mkdir',
      'Google Drive:Backups/New',
      '--json',
    ]);
    expect(mkdirJson.exitCode, 0);
    expect(jsonDecode(mkdirJson.stdout), {
      'ok': true,
      'data': {'path': 'Backups/New', 'created': true},
    });

    final rename = await cli([
      'rename',
      'Google Drive:Docs/report.pdf',
      'report-2026.pdf',
    ]);
    expect(rename.exitCode, 0);
    expect(rename.stdout, 'Renamed report.pdf → report-2026.pdf\n');
    final renameJson = await cli([
      'rename',
      'Google Drive:Docs/report.pdf',
      'report-2026.pdf',
      '--json',
    ]);
    expect(renameJson.exitCode, 0);
    expect(jsonDecode(renameJson.stdout), {
      'ok': true,
      'data': {'ok': true},
    });

    // A rename over a taken name waits for the move inside the app, and its
    // answer has both the job number and ok.
    final taken = await cli([
      'rename',
      'Google Drive:Docs/report.pdf',
      'taken.txt',
    ]);
    expect(taken.exitCode, 0);
    expect(taken.stdout, 'Renamed report.pdf → taken.txt\n');
    final takenJson = await cli([
      'rename',
      'Google Drive:Docs/report.pdf',
      'taken.txt',
      '--json',
    ]);
    expect(takenJson.exitCode, 0);
    expect(jsonDecode(takenJson.stdout), {
      'ok': true,
      'data': {'jobId': 5, 'ok': true},
    });

    final tasks = await cli(['task', 'list']);
    expect(tasks.exitCode, 0);
    expect(tasks.stdout, 't_ab12  Nightly backup  copy    never\n');
    final tasksJson = await cli(['task', 'list', '--json']);
    expect(tasksJson.exitCode, 0);
    expect(jsonDecode(tasksJson.stdout), {
      'ok': true,
      'data': {
        'tasks': [
          {
            'id': 't_ab12',
            'name': 'Nightly backup',
            'src': 'Drive:Photos',
            'dst': 'NAS:Backup',
            'mode': 'copy',
            'schedule': '',
            'lastRun': null,
          },
        ],
      },
    });
  });

  test('a partly done delete says what is left and exits non-zero', () async {
    final ctx = await startApp((session, frame) async {
      final id = '${frame['id']}';
      final args = (frame['args'] as Map).cast<String, Object?>();
      final paths = (args['paths'] as List).cast<String>();
      switch (paths.first) {
        case 'dir':
          await session.sendResult(id, {
            'report': {
              'deleted': 0,
              'binned': 0,
              'failed': 1,
              'refused': 0,
              'stopped': false,
            },
            'left': ['dir'],
            'maybeInPart': true,
            'approval': 'allowed',
          });
        case 'many':
          await session.sendResult(id, {
            'report': {
              'deleted': 97,
              'binned': 0,
              'failed': 3,
              'refused': 0,
              'stopped': false,
            },
            'left': ['locked/0.txt', 'locked/1.txt'],
            'approval': 'allowed',
          });
        case 'leftOnly':
          await session.sendResult(id, {
            'report': {
              'deleted': 1,
              'binned': 0,
              'failed': 0,
              'refused': 0,
              'stopped': false,
            },
            'left': ['kept'],
            'approval': 'allowed',
          });
        case 'maybeOnly':
          await session.sendResult(id, {
            'report': {
              'deleted': 1,
              'binned': 0,
              'failed': 0,
              'refused': 0,
              'stopped': false,
            },
            'maybeInPart': true,
            'approval': 'allowed',
          });
        default:
          await session.sendResult(id, {
            'report': {
              'deleted': 2,
              'binned': 0,
              'failed': 0,
              'refused': 0,
              'stopped': false,
            },
            'approval': 'allowed',
          });
      }
    });
    Future<ProcessResult> cli(List<String> args) =>
        runCliBinary(binary, args, environment: ctx.env);

    final linkInFolder = await cli(['delete', 'Google Drive:dir']);
    expect(linkInFolder.exitCode, 1);
    expect(
      linkInFolder.stdout,
      'Nothing was deleted (1 failed)\n'
      'Partly done.\n'
      'Left: dir\n'
      'Some of what is in a folder may be gone.\n',
    );

    final many = await cli(['delete', 'Google Drive:many']);
    expect(many.exitCode, 1);
    expect(
      many.stdout,
      'Deleted 97 items (3 failed)\n'
      'Partly done.\n'
      'Left: locked/0.txt, locked/1.txt\n',
    );

    final leftOnly = await cli(['delete', 'Google Drive:leftOnly']);
    expect(leftOnly.exitCode, 1);
    expect(
      leftOnly.stdout,
      'Deleted 1 item\n'
      'Partly done.\n'
      'Left: kept\n',
    );

    final maybeOnly = await cli(['delete', 'Google Drive:maybeOnly']);
    expect(maybeOnly.exitCode, 1);
    expect(
      maybeOnly.stdout,
      'Deleted 1 item\n'
      'Partly done.\n'
      'Some of what is in a folder may be gone.\n',
    );

    final ok = await cli(['delete', 'Google Drive:gone', '--json']);
    expect(ok.exitCode, 0);
    expect(jsonDecode(ok.stdout), {
      'ok': true,
      'data': {
        'report': {
          'deleted': 2,
          'binned': 0,
          'failed': 0,
          'refused': 0,
          'stopped': false,
        },
        'approval': 'allowed',
      },
    });
  });

  test(
    'copy, move and task run wait by default and report how they ended',
    () async {
      final ctx = await startApp((session, frame) async {
        final id = '${frame['id']}';
        final command = frame['command'] as String;
        final args = (frame['args'] as Map).cast<String, Object?>();
        Map<String, Object?> row(
          int jobId,
          String type,
          String state, {
          String? error,
        }) => {
          'jobId': jobId,
          'type': type,
          'state': state,
          'bytes': 10,
          'total': 10,
          'speed': 0,
          'error': error,
        };
        switch (command) {
          case 'copy':
            await session.sendResult(id, {'jobId': 12, 'status': 'queued'});
          case 'move':
            await session.sendResult(id, {'jobId': 13, 'status': 'queued'});
          case 'tasks':
            await session.sendResult(id, {
              'jobId': args['taskId'] == 't_bad' ? 17 : 16,
              'status': 'queued',
            });
          case 'transfers':
            expect(args['action'], 'list');
            await session.sendResult(id, {
              'transfers': [
                row(12, 'copy', 'success'),
                row(13, 'move', 'failed', error: 'the engine stopped'),
                row(16, 'sync', 'success'),
                row(17, 'sync', 'failed', error: 'task failed'),
              ],
            });
        }
      });
      Future<ProcessResult> cli(List<String> args) =>
          runCliBinary(binary, args, environment: ctx.env);

      final copy = await cli([
        'copy',
        'Google Drive:Photos',
        'NAS:Backup/Photos',
      ]);
      expect(copy.exitCode, 0);
      expect(copy.stdout, 'Copied Photos → Backup/Photos (job 12): success\n');

      final copyJson = await cli([
        'copy',
        'Google Drive:Photos',
        'NAS:Backup/Photos',
        '--json',
      ]);
      expect(copyJson.exitCode, 0);
      expect(jsonDecode(copyJson.stdout), {
        'ok': true,
        'data': {'jobId': 12, 'status': 'success'},
      });

      // --wait is the default, not a different mode.
      final wait = await cli([
        'copy',
        'Google Drive:Photos',
        'NAS:Backup/Photos',
        '--wait',
      ]);
      expect(wait.exitCode, 0);
      expect(wait.stdout, copy.stdout);

      final move = await cli([
        'move',
        'Google Drive:Photos',
        'NAS:Backup/Photos',
      ]);
      expect(move.exitCode, 1);
      expect(
        move.stdout,
        'Move failed: Photos → Backup/Photos (job 13): failed: '
        'the engine stopped\n',
      );

      final task = await cli(['task', 'run', 't_ok']);
      expect(task.exitCode, 0);
      expect(task.stdout, 'Finished task t_ok (job 16): success\n');
      final taskJson = await cli(['task', 'run', 't_ok', '--json']);
      expect(taskJson.exitCode, 0);
      expect(jsonDecode(taskJson.stdout), {
        'ok': true,
        'data': {'jobId': 16, 'status': 'success'},
      });

      final taskFailed = await cli(['task', 'run', 't_bad']);
      expect(taskFailed.exitCode, 1);
      expect(
        taskFailed.stdout,
        'Task t_bad failed (job 17): failed: task failed\n',
      );
    },
  );

  test('waiting polls transfers at most once a second', () async {
    var polls = 0;
    final ctx = await startApp((session, frame) async {
      final id = '${frame['id']}';
      if (frame['command'] == 'copy') {
        await session.sendResult(id, {'jobId': 12, 'status': 'queued'});
        return;
      }
      if (frame['command'] == 'transfers') {
        polls++;
        await session.sendResult(id, {
          'transfers': [
            {
              'jobId': 12,
              'type': 'copy',
              'state': polls < 2 ? 'running' : 'success',
              'bytes': polls < 2 ? 1 : 10,
              'total': 10,
              'speed': 0,
              'error': null,
            },
          ],
        });
        return;
      }
      fail('unexpected ${frame['command']}');
    });
    final clock = Stopwatch()..start();
    final result = await runCliBinary(binary, [
      'copy',
      'Google Drive:Photos',
      'NAS:Backup/Photos',
    ], environment: ctx.env);
    clock.stop();
    expect(result.exitCode, 0);
    expect(polls, 2);
    expect(clock.elapsedMilliseconds, greaterThanOrEqualTo(1800));
    expect(result.stdout, 'Copied Photos → Backup/Photos (job 12): success\n');
  });

  test(
    'Ctrl-C while waiting leaves the job running and says how to stop it',
    () async {
      final ctx = await startApp((session, frame) async {
        final id = '${frame['id']}';
        final command = frame['command'] as String;
        if (command == 'copy') {
          await session.sendResult(id, {'jobId': 12, 'status': 'queued'});
        } else if (command == 'transfers') {
          await session.sendResult(id, {
            'transfers': [
              {
                'jobId': 12,
                'type': 'copy',
                'state': 'running',
                'bytes': 1,
                'total': 10,
                'speed': 0,
                'error': null,
              },
            ],
          });
        }
      });
      final process = await Process.start(
        binary,
        ['copy', 'Google Drive:Photos', 'NAS:Backup/Photos'],
        environment: ctx.env,
        includeParentEnvironment: false,
      );
      final stdoutFuture = process.stdout.transform(utf8.decoder).join();
      final stderrFuture = process.stderr.transform(utf8.decoder).join();
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      while (DateTime.now().isBefore(deadline)) {
        final polled = ctx.app.sessions.any(
          (s) => s.received.any(
            (f) => f['op'] == 'call' && f['command'] == 'transfers',
          ),
        );
        if (polled) break;
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      process.kill(ProcessSignal.sigint);
      final code = await process.exitCode.timeout(const Duration(seconds: 5));
      expect(code, 130);
      expect(
        await stderrFuture,
        contains('job 12 is still running. Stop it with: airclone-cli stop 12'),
      );
      expect(await stdoutFuture, isEmpty);
      final stops = [
        for (final session in ctx.app.sessions)
          for (final frame in session.received)
            if (frame['op'] == 'call' &&
                frame['command'] == 'transfers' &&
                (frame['args'] as Map)['action'] == 'stop')
              frame,
      ];
      expect(stops, isEmpty);
    },
    skip: Platform.isWindows ? 'SIGINT on POSIX' : false,
  );

  test(
    'ls and find fetch every page; --limit stops early; JSON combines pages',
    () async {
      const items = ['a.txt', 'b.txt', 'c.txt', 'd.txt', 'e.txt', 'f.txt'];
      const hits = ['2026/a.txt', '2026/b.txt', '2026/c.txt'];
      final ctx = await startApp((session, frame) async {
        final id = '${frame['id']}';
        final command = frame['command'] as String;
        final args = (frame['args'] as Map).cast<String, Object?>();
        final cursor =
            int.tryParse(
              args['cursor'] is String ? args['cursor'] as String : '',
            ) ??
            0;
        final asked = args['limit'];
        switch (command) {
          case 'list':
            final pageSize = asked is int ? asked : 2;
            final slice = items.skip(cursor).take(pageSize).toList();
            final next = cursor + slice.length;
            final more = next < items.length;
            await session.sendResult(
              id,
              {
                'place': 'p_1',
                'path': '',
                'entries': [
                  for (final name in slice)
                    {
                      'name': name,
                      'isDir': false,
                      'size': 1,
                      'modTime': '2026-12-20T12:00:00Z',
                      'mime': 'text/plain',
                    },
                ],
              },
              cursor: more ? '$next' : null,
              truncated: more,
            );
          case 'search':
            final pageSize = asked is int ? asked : 2;
            final slice = hits.skip(cursor).take(pageSize).toList();
            final next = cursor + slice.length;
            final more = next < hits.length;
            await session.sendResult(
              id,
              {
                'hits': [
                  for (final path in slice)
                    {
                      'name': path.split('/').last,
                      'path': path,
                      'isDir': false,
                    },
                ],
                'scanned': 3,
              },
              cursor: more ? '$next' : null,
              truncated: more,
            );
        }
      });
      Future<ProcessResult> cli(List<String> args) =>
          runCliBinary(binary, args, environment: ctx.env);
      List<Map<String, Object?>> callsFor(String command) => [
        for (final session in ctx.app.sessions)
          for (final frame in session.received)
            if (frame['op'] == 'call' && frame['command'] == command)
              (frame['args'] as Map).cast<String, Object?>(),
      ];

      final text = await cli(['ls', 'p:']);
      expect(text.exitCode, 0);
      expect(
        text.stdout,
        [for (final n in items) '-  2026-12-20 12:00  1  $n\n'].join(),
      );
      expect(callsFor('list'), hasLength(3));
      expect(callsFor('list')[0].containsKey('cursor'), isFalse);
      expect(callsFor('list')[0].containsKey('limit'), isFalse);
      expect(callsFor('list')[1]['cursor'], '2');
      expect(callsFor('list')[2]['cursor'], '4');

      final json = await cli(['ls', 'p:', '--json']);
      expect(json.exitCode, 0);
      final data =
          (jsonDecode(json.stdout) as Map)['data'] as Map<String, Object?>;
      expect(data['place'], 'p_1');
      expect(data['path'], '');
      expect(data['truncated'], false);
      expect(data.containsKey('nextCursor'), isFalse);
      expect((data['entries'] as List).map((e) => (e as Map)['name']), items);
      expect(callsFor('list'), hasLength(6));

      final limited = await cli(['ls', 'p:', '--limit', '3']);
      expect(limited.exitCode, 0);
      expect(
        limited.stdout,
        [for (final n in items.take(3)) '-  2026-12-20 12:00  1  $n\n'].join(),
      );
      expect(callsFor('list'), hasLength(7));
      expect(callsFor('list').last['limit'], 3);
      expect(callsFor('list').last.containsKey('cursor'), isFalse);

      final limitedJson = await cli(['ls', 'p:', '--limit', '3', '--json']);
      expect(limitedJson.exitCode, 0);
      final limitedData =
          (jsonDecode(limitedJson.stdout) as Map)['data']
              as Map<String, Object?>;
      expect((limitedData['entries'] as List), hasLength(3));
      expect(limitedData['truncated'], true);

      final find = await cli(['find', 'p:', 'a']);
      expect(find.exitCode, 0);
      expect(find.stdout, '${hits.join('\n')}\n');
      expect(callsFor('search'), hasLength(2));
      expect(callsFor('search')[0].containsKey('cursor'), isFalse);
      expect(callsFor('search')[1]['cursor'], '2');

      final findLimited = await cli([
        'find',
        'p:',
        'a',
        '--limit',
        '1',
        '--json',
      ]);
      expect(findLimited.exitCode, 0);
      final findData =
          (jsonDecode(findLimited.stdout) as Map)['data']
              as Map<String, Object?>;
      expect(findData['hits'], hasLength(1));
      expect(findData['truncated'], true);
      expect(findData['scanned'], 3);
    },
  );

  test(
    'Ctrl-C while listing stops fetching more pages after what was printed',
    () async {
      var held = Completer<void>();
      final ctx = await startApp((session, frame) async {
        final id = '${frame['id']}';
        final args = (frame['args'] as Map).cast<String, Object?>();
        if (args['cursor'] == '2') {
          await held.future;
          return;
        }
        await session.sendResult(
          id,
          {
            'place': 'p_1',
            'path': '',
            'entries': [
              for (final name in ['a.txt', 'b.txt'])
                {
                  'name': name,
                  'isDir': false,
                  'size': 1,
                  'modTime': '2026-12-20T12:00:00Z',
                  'mime': 'text/plain',
                },
            ],
          },
          cursor: '2',
          truncated: true,
        );
      });
      final process = await Process.start(
        binary,
        ['ls', 'p:'],
        environment: ctx.env,
        includeParentEnvironment: false,
      );
      final lines = StreamIterator(
        process.stdout
            .cast<List<int>>()
            .transform(utf8.decoder)
            .transform(const LineSplitter()),
      );
      final stderrFuture = process.stderr.transform(utf8.decoder).join();
      expect(await lines.moveNext().timeout(const Duration(seconds: 5)), true);
      expect(lines.current, contains('a.txt'));
      expect(await lines.moveNext().timeout(const Duration(seconds: 5)), true);
      expect(lines.current, contains('b.txt'));
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      while (DateTime.now().isBefore(deadline)) {
        final second = ctx.app.sessions.any(
          (s) => s.received.any(
            (f) =>
                f['op'] == 'call' &&
                f['command'] == 'list' &&
                (f['args'] as Map)['cursor'] == '2',
          ),
        );
        if (second) break;
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      process.kill(ProcessSignal.sigint);
      final code = await process.exitCode.timeout(const Duration(seconds: 5));
      expect(code, 130);
      expect(await lines.moveNext().timeout(const Duration(seconds: 2)), false);
      await lines.cancel();
      expect(await stderrFuture, isEmpty);
      final later = [
        for (final session in ctx.app.sessions)
          for (final frame in session.received)
            if (frame['op'] == 'call' &&
                frame['command'] == 'list' &&
                (frame['args'] as Map)['cursor'] == '4')
              frame,
      ];
      expect(later, isEmpty);
      if (!held.isCompleted) held.complete();
    },
    skip: Platform.isWindows ? 'SIGINT on POSIX' : false,
  );

  test(
    'ls and find --timeout covers the whole command, not each page',
    () async {
      final ctx = await startApp((session, frame) async {
        final id = '${frame['id']}';
        final args = (frame['args'] as Map).cast<String, Object?>();
        final cursor = args['cursor'];
        if (frame['command'] == 'list') {
          if (cursor == null) {
            await Future<void>.delayed(const Duration(milliseconds: 600));
            await session.sendResult(
              id,
              {
                'place': 'p_1',
                'path': '',
                'entries': [
                  {
                    'name': 'a.txt',
                    'isDir': false,
                    'size': 1,
                    'modTime': '2026-12-20T12:00:00Z',
                    'mime': 'text/plain',
                  },
                ],
              },
              cursor: '1',
              truncated: true,
            );
          } else {
            await Future<void>.delayed(const Duration(milliseconds: 900));
            await session.sendResult(id, {
              'place': 'p_1',
              'path': '',
              'entries': <Object?>[],
            });
          }
        } else {
          if (cursor == null) {
            await Future<void>.delayed(const Duration(milliseconds: 600));
            await session.sendResult(
              id,
              {
                'hits': [
                  {'name': 'a.txt', 'path': 'a.txt', 'isDir': false},
                ],
                'scanned': 2,
              },
              cursor: '1',
              truncated: true,
            );
          } else {
            await Future<void>.delayed(const Duration(milliseconds: 900));
            await session.sendResult(id, {'hits': <Object?>[], 'scanned': 2});
          }
        }
      });
      for (final args in [
        ['ls', 'p:', '--timeout', '1'],
        ['find', 'p:', 'a', '--timeout', '1'],
      ]) {
        final clock = Stopwatch()..start();
        final result = await runCliBinary(binary, args, environment: ctx.env);
        clock.stop();
        expect(result.exitCode, 1, reason: '$args');
        expect(
          result.stderr,
          contains('Timed out after 1 seconds.'),
          reason: '$args',
        );
        expect(result.stdout, isNotEmpty, reason: '$args');
        expect(
          clock.elapsedMilliseconds,
          inInclusiveRange(900, 1900),
          reason: '$args',
        );
      }
      // Neither command asks for the page after the deadline.
      final calls = [
        for (final session in ctx.app.sessions)
          for (final frame in session.received)
            if (frame['op'] == 'call') frame,
      ];
      expect(calls.where((f) => f['command'] == 'list'), hasLength(2));
      expect(calls.where((f) => f['command'] == 'search'), hasLength(2));
    },
  );

  test('a job missing from three poll answers stops with exit 1', () async {
    var polls = 0;
    final ctx = await startApp((session, frame) async {
      final id = '${frame['id']}';
      if (frame['command'] == 'copy') {
        await session.sendResult(id, {'jobId': 12, 'status': 'queued'});
      } else if (frame['command'] == 'transfers') {
        polls++;
        await session.sendResult(id, {'transfers': <Object?>[]});
      }
    });
    final result = await runCliBinary(binary, [
      'copy',
      'Google Drive:Photos',
      'NAS:Backup/Photos',
    ], environment: ctx.env);
    expect(result.exitCode, 1);
    expect(result.stderr, contains('Job 12 is no longer in the list.'));
    expect(polls, 3);
  });

  test('one failed poll is tried again; the next answer decides', () async {
    var polls = 0;
    final ctx = await startApp((session, frame) async {
      final id = '${frame['id']}';
      if (frame['command'] == 'copy') {
        await session.sendResult(id, {'jobId': 12, 'status': 'queued'});
      } else if (frame['command'] == 'transfers') {
        polls++;
        if (polls == 1) {
          await session.sendError(id, 'engine', 'Temporary poll failure.');
          return;
        }
        await session.sendResult(id, {
          'transfers': [
            {
              'jobId': 12,
              'type': 'copy',
              'state': 'success',
              'bytes': 10,
              'total': 10,
              'speed': 0,
              'error': null,
            },
          ],
        });
      }
    });
    final result = await runCliBinary(binary, [
      'copy',
      'Google Drive:Photos',
      'NAS:Backup/Photos',
    ], environment: ctx.env);
    expect(result.exitCode, 0);
    expect(polls, 2);
    expect(result.stdout, 'Copied Photos → Backup/Photos (job 12): success\n');
  });

  test('when Airclone is gone during a wait, say so', () async {
    final ctx = await startApp((session, frame) async {
      final id = '${frame['id']}';
      if (frame['command'] == 'copy') {
        await session.sendResult(id, {'jobId': 12, 'status': 'queued'});
        await Future<void>.delayed(const Duration(milliseconds: 100));
        await session.close();
      }
    });
    final result = await runCliBinary(binary, [
      'copy',
      'Google Drive:Photos',
      'NAS:Backup/Photos',
    ], environment: ctx.env);
    expect(result.exitCode, 4);
    expect(result.stderr, contains('Airclone was closed'));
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

    final renamed =
        '${temp.path}/${Platform.isWindows ? 'airclone.exe' : 'airclone'}';
    File(binary).copySync(renamed);
    if (!Platform.isWindows) {
      await Process.run('chmod', ['+x', renamed]);
    }
    final asAirclone = await runCliBinary(renamed, [
      '--help',
    ], environment: env);
    expect(asAirclone.exitCode, 0);
    expect(asAirclone.stdout, contains('Usage: airclone <command> [options]'));
    expect(asAirclone.stdout, contains('Run airclone <command> --help'));
    expect(asAirclone.stdout, isNot(contains('airclone-cli')));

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
    expect(text.stderr, contains('use its id from airclone-cli places'));

    final json = await runCliBinary(binary, [
      'stat',
      'Data (D:):Backups',
      '--json',
    ], environment: ctx.env);
    expect(json.exitCode, 1);
    final error = (jsonDecode(json.stdout) as Map)['error'] as Map;
    expect(error['code'], 'not_found');
    expect(error['message'], contains('use its id from airclone-cli places'));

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

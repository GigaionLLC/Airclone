/// Dry run only places with the real engine: set AIRCLONE_RCLONE to an
/// rclone executable. It has a config of its own.
library;

import 'dart:convert';
import 'dart:io';

import 'package:airclone/src/assistant/activity_log.dart';
import 'package:airclone/src/assistant/errors.dart';
import 'package:airclone/src/assistant/settings.dart';
import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/state/task_kind.dart';
import 'package:airclone/src/state/task_run_gate.dart';
import 'package:airclone/src/state/tasks_controller.dart';
import 'package:airclone/src/state/transfer_options.dart';
import 'package:airclone/src/state/transfer_service.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'assistant_rig.dart';

final _exe = Platform.environment['AIRCLONE_RCLONE'] ?? '';

const _note =
    'Nothing was changed: this place is set to dry run only. '
    'Tell the user what would happen.';

const _all = {...Permission.values};

String _obscure(String text) =>
    '${Process.runSync(_exe, ['obscure', text]).stdout}'.trim();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the real engine', skip: _exe.isEmpty ? 'AIRCLONE_RCLONE' : false, () {
    late Directory disk;
    late Directory cache;
    late HttpRcloneClient engine;
    late AssistantRig rig;
    late String a;
    late String b;

    File file(String path) => File('${disk.path}/$path');
    String? text(String path) =>
        file(path).existsSync() ? file(path).readAsStringSync() : null;
    void put(String path, [String text = 'x']) => file(path)
      ..createSync(recursive: true)
      ..writeAsStringSync(text);

    /// Names, kinds, sizes, times and contents of every place folder.
    String snapshot() {
      final out = <String>[];
      for (final root in const ['a', 'b', 'c', 'private']) {
        final dir = Directory('${disk.path}/$root');
        if (!dir.existsSync()) {
          out.add('$root|gone');
          continue;
        }
        final stat = dir.statSync();
        out.add('$root|dir|${stat.modified.microsecondsSinceEpoch}');
        for (final e in dir.listSync(recursive: true, followLinks: false)) {
          final rel = e.path.substring(disk.path.length + 1);
          final s = e.statSync();
          final kind = e is Link
              ? 'link=${e.targetSync()}'
              : e is Directory
              ? 'dir'
              : 'file';
          final content = e is File ? base64.encode(e.readAsBytesSync()) : '';
          out.add(
            '$rel|$kind|${s.size}|${s.modified.microsecondsSinceEpoch}|$content',
          );
        }
      }
      out.sort();
      return out.join('\n');
    }

    Future<void> start() async {
      engine = HttpRcloneClient(
        instanceTag: 'assistantdryrun',
        rclonePath: _exe,
        configPath: '${disk.path}/r.conf',
        extraArgs: ['--cache-dir', cache.path],
      );
      await engine.start();
      addTearDown(engine.quit);
      rig = AssistantRig(
        engine,
        local: [
          folderAt('${disk.path}/a', 'A'),
          folderAt('${disk.path}/b', 'B'),
          folderAt('${disk.path}/c', 'C'),
        ],
      );
      a = await rig.allow('A', _all);
      b = await rig.allow('B', _all);
    }

    Future<void> setDry(String id, bool on) => rig.settings.change(
      (now) async => now.copyWith(
        places: [
          for (final g in now.places)
            if (g.id != id)
              g
            else
              PlaceGrant(
                label: g.label,
                remote: g.remote,
                disk: g.disk,
                root: g.root,
                binding: g.binding,
                allow: g.allow,
                shared: g.shared,
                dryRunOnly: on,
              ),
        ],
      ),
    );

    Map<String, Object?> fromTo(
      String src,
      String dst, {
      String? from,
      String? to,
      bool? dryRun,
    }) => {
      'srcPlace': from ?? a,
      'srcPath': src,
      'dstPlace': to ?? b,
      'dstPath': dst,
      'dryRun': ?dryRun,
    };

    Future<Job> ended(Map<String, Object?> answer) async {
      for (var i = 0; i < 400; i++) {
        final jobs = rig.app.read(jobsControllerProvider);
        final row = jobs.where((j) => j.id == (answer['jobId'] as int) - 1);
        if (row.isNotEmpty && row.single.isFinished) return row.single;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      throw StateError('it does not end');
    }

    String full(String p) =>
        p.contains(':') || p.startsWith('/') ? p : '${disk.path}/$p';

    TransferTask save(
      String id, {
      String from = 'a',
      String to = 'b',
      TransferOptions options = const TransferOptions(),
      TaskKind kind = TaskKind.transfer,
    }) {
      final task = TransferTask(
        id: id,
        name: 'Task $id',
        srcFs: full(from),
        srcLabel: 'from',
        dstFs: full(to),
        dstLabel: 'to',
        options: options,
        kind: kind,
      );
      rig.app.read(tasksProvider.notifier).add(task);
      return task;
    }

    Future<Map<String, Object?>> runTask(String id) =>
        rig.ask('tasks', {'action': 'run', 'taskId': id});

    Future<Job> taskEnded(Map<String, Object?> answer) async {
      final wantedId = (answer['jobId'] as int) - 1;
      for (var i = 0; i < 2000; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        final jobs = rig.app.read(jobsControllerProvider);
        final row = jobs.where((j) => j.id == wantedId);
        final runs = [
          for (final t in rig.app.read(tasksProvider)) ...t.history,
        ].length;
        if (row.isNotEmpty && row.single.isFinished && runs >= jobs.length) {
          return row.single;
        }
      }
      throw StateError('the task does not end');
    }

    setUp(() async {
      HttpOverrides.global = null;
      SharedPreferences.setMockInitialValues({});
      disk = Directory(
        Directory.systemTemp
            .createTempSync('airclone-dryrun')
            .resolveSymbolicLinksSync(),
      );
      cache = Directory.systemTemp.createTempSync('airclone-drycache');
      addTearDown(() {
        disk.deleteSync(recursive: true);
        cache.deleteSync(recursive: true);
      });
      put(
        'r.conf',
        '[real]\ntype = local\n'
            '[seen]\ntype = alias\nremote = real:${disk.path}/a\n'
            '[crypta]\ntype = crypt\nremote = seen:\n'
            'password = ${_obscure('p1')}\n'
            'filename_encryption = off\ndirectory_name_encryption = false\n'
            '[uniona]\ntype = union\n'
            'upstreams = real:${disk.path}/a real:${disk.path}/b\n'
            '[unionb]\ntype = union\n'
            'upstreams = real:${disk.path}/b real:${disk.path}/private\n'
            '[combinea]\ntype = combine\n'
            'upstreams = x=real:${disk.path}/a y=real:${disk.path}/b\n'
            '[chunkera]\ntype = chunker\nremote = real:${disk.path}/a\n'
            'chunk_size = 1M\n'
            '[compresseda]\ntype = compress\nremote = real:${disk.path}/a\n'
            '[hashera]\ntype = hasher\nremote = real:${disk.path}/a\n'
            'hashes = md5\n'
            '[unionlocal]\ntype = union\n'
            'upstreams = :local:${disk.path}/a :local:${disk.path}/b\n',
      );
      put('a/one.txt', 'one');
      put('a/sub/two.txt', 'two');
      put('b/other.txt', 'other');
      put('b/extra.txt', 'extra');
      put('private/secret.txt', 'secret');
      await start();
    });

    test(
      'every changing command plans and leaves the disk as it was',
      () async {
        await setDry(a, true);
        await setDry(b, true);
        final before = snapshot();

        final mk = await rig.ask('new_folder', {
          'place': a,
          'parent': 'sub',
          'name': 'new',
        });
        expect(mk, {
          'planned': {'path': 'sub/new', 'isDir': true},
          'dryRun': true,
          'note': _note,
        });
        expect(Directory('${disk.path}/a/sub/new').existsSync(), false);
        // The same checks as the real one.
        await expectLater(
          rig.ask('new_folder', {'place': a, 'parent': '', 'name': 'one.txt'}),
          throwsA(
            isA<AssistantError>().having(
              (e) => e.code,
              'code',
              AssistantCode.exists,
            ),
          ),
        );
        await expectLater(
          rig.ask('new_folder', {'place': a, 'parent': '..', 'name': 'x'}),
          throwsA(
            isA<AssistantError>().having(
              (e) => e.code,
              'code',
              AssistantCode.pathOutside,
            ),
          ),
        );

        for (final dry in [null, false]) {
          final rename = await rig.ask('rename', {
            'place': a,
            'path': 'sub/two.txt',
            'newName': 'three.txt',
            'dryRun': ?dry,
          });
          expect(rename, {
            'planned': {
              'path': 'sub/two.txt',
              'newPath': 'sub/three.txt',
              'isDir': false,
              'bytes': 3,
            },
            'dryRun': true,
            'note': _note,
          });
        }

        final copy = await rig.ask(
          'copy',
          fromTo('one.txt', 'new.txt', dryRun: false),
        );
        expect(copy, {
          'planned': {
            'path': 'one.txt',
            'newPath': 'new.txt',
            'isDir': false,
            'bytes': 3,
            'replaces': false,
            'asks': false,
          },
          'dryRun': true,
          'note': _note,
        });

        final move = await rig.ask('move', fromTo('one.txt', 'moved.txt'));
        expect(move['dryRun'], true);
        expect(move['note'], _note);
        expect((move['planned']! as Map)['newPath'], 'moved.txt');

        final del = await rig.ask('delete', {
          'place': a,
          'paths': ['sub/two.txt'],
        });
        expect(del['dryRun'], true);
        expect(del['note'], _note);
        expect((del['planned']! as Map)['items'], 1);
        expect(del['report'], isA<Map>());

        expect(snapshot(), before);
        expect(rig.app.read(jobsControllerProvider), isEmpty);
        expect(rig.window.outOfDate, isEmpty);
        expect(rig.approvals.open, isNull);

        // Every one is marked dry run in the list of what was done.
        final looks = await rig.log.looks();
        expect(
          looks.where((e) => e.dryRun).map((e) => e.action).toSet(),
          containsAll(['new_folder', 'rename', 'copy', 'move', 'delete']),
        );
        expect(
          (await rig.log.changes()).where((e) => e.outcome == Outcome.done),
          isEmpty,
        );
      },
    );

    test('copy counts the destination; move counts both places', () async {
      await setDry(b, true);
      final before = snapshot();
      final copy = await rig.ask('copy', fromTo('one.txt', 'new.txt'));
      expect(copy['dryRun'], true);
      expect(copy['note'], _note);
      final move = await rig.ask('move', fromTo('one.txt', 'moved.txt'));
      expect(move['dryRun'], true);
      expect(snapshot(), before);

      // A dry source does not stop a copy, which only reads there.
      await setDry(b, false);
      await setDry(a, true);
      final real = await rig.ask('copy', fromTo('one.txt', 'new.txt'));
      expect(real.containsKey('jobId'), true);
      expect(real.containsKey('dryRun'), false);
      expect((await ended(real)).status, JobStatus.success);
      expect(text('b/new.txt'), 'one');

      // A move changes its source too.
      final before2 = snapshot();
      final moved = await rig.ask('move', fromTo('one.txt', 'm.txt'));
      expect(moved['dryRun'], true);
      expect(moved['note'], _note);
      expect(snapshot(), before2);
    });

    test('nested and overlapping grants make the call dry', () async {
      final whole = a;
      final inside = await rig.allow('A', _all, root: 'sub');
      await setDry(whole, true);
      final before = snapshot();
      // It names the folder grant, which is not dry; the whole place is.
      final one = await rig.ask(
        'copy',
        fromTo('one.txt', 'in.txt', to: inside),
      );
      expect(one['dryRun'], true);
      expect(snapshot(), before);

      // And the other way: it names the whole place, the folder is dry.
      await setDry(whole, false);
      await setDry(inside, true);
      final two = await rig.ask(
        'copy',
        fromTo('one.txt', 'sub/in2.txt', to: whole),
      );
      expect(two['dryRun'], true);
      expect(snapshot(), before);

      // Overlapping places on the same disk folder, as a drive and a folder.
      rig.local = [
        ...rig.local,
        Remote(
          name: 'Inner',
          type: 'local',
          fs: '${disk.path}/a/sub/',
          isLocal: true,
        ),
      ];
      final catalog = await rig.catalogOf(engine);
      expect(catalog.all.any((p) => p.label == 'Inner'), true);
      final inner = await rig.allow('Inner', _all);
      await setDry(inside, false);
      await setDry(inner, true);
      final three = await rig.ask(
        'copy',
        fromTo('one.txt', 'sub/in3.txt', to: whole),
      );
      expect(three['dryRun'], true);
      expect(snapshot(), before);
    });

    test('a missing right stays refused', () async {
      await setDry(a, true);
      // The dry tick never gives a right that is not allowed.
      await rig.settings.change(
        (now) async => now.copyWith(
          places: [
            for (final g in now.places)
              if (g.id != a) g else g.allowing({Permission.look}),
          ],
        ),
      );
      await expectLater(
        rig.ask('new_folder', {'place': a, 'parent': '', 'name': 'n'}),
        throwsA(
          isA<AssistantError>().having(
            (e) => e.code,
            'code',
            AssistantCode.notAllowedPermission,
          ),
        ),
      );
      await rig.settings.change(
        (now) async => now.copyWith(
          places: [
            for (final g in now.places)
              if (g.id != a)
                g
              else
                g.allowing({Permission.look, Permission.add}),
          ],
        ),
      );
      final mk = await rig.ask('new_folder', {
        'place': a,
        'parent': '',
        'name': 'n',
      });
      expect(mk['dryRun'], true);
      await expectLater(
        rig.ask('rename', {'place': a, 'path': 'one.txt', 'newName': 'x.txt'}),
        throwsA(
          isA<AssistantError>().having(
            (e) => e.code,
            'code',
            AssistantCode.notAllowedPermission,
          ),
        ),
      );
    });

    test('the terminal is not limited by the tick', () async {
      await setDry(a, true);
      await rig.cliOn();
      final before = snapshot();
      final renamed = await rig.ask('rename', {
        'place': a,
        'path': 'one.txt',
        'newName': 'uno.txt',
      }, by: terminal);
      expect(renamed, {'ok': true});
      expect(snapshot(), isNot(before));
      expect(text('a/uno.txt'), 'one');
      final opened = await rig.ask('new_folder', {
        'place': a,
        'parent': '',
        'name': 'bycli',
      }, by: terminal);
      expect(opened, {'path': 'bycli', 'created': true});
      expect(Directory('${disk.path}/a/bycli').existsSync(), true);
    });

    test(
      'the places tool lists dryRunOnly and the row note is exact',
      () async {
        await setDry(a, true);
        final places = (await rig.ask('places', {}))['places']! as List;
        final rowA = places.cast<Map>().singleWhere((p) => p['name'] == 'A');
        final rowB = places.cast<Map>().singleWhere((p) => p['name'] == 'B');
        expect(rowA['dryRunOnly'], true);
        expect(rowB.containsKey('dryRunOnly'), false);
      },
    );

    test('a question answered after ticking it does not start', () async {
      put('b/taken.txt', 'old');
      final before = snapshot();
      await expectLater(
        rig.askAllowed(
          'copy',
          fromTo('one.txt', 'taken.txt'),
          meanwhile: (q) => setDry(b, true),
        ),
        throwsA(
          isA<AssistantError>()
              .having((e) => e.code, 'code', AssistantCode.dryRunOnly)
              .having((e) => e.message, 'message', contains('dry run only')),
        ),
      );
      expect(snapshot(), before);
      expect(text('b/taken.txt'), 'old');
      expect(rig.app.read(jobsControllerProvider), isEmpty);
      // A call that was dry from the start stays dry when unticked, and a real
      // waiting transfer stops with a clear reason.
      await setDry(b, false);
      final before2 = snapshot();
      final waits = rig.app.read(queuePausedProvider.notifier);
      waits.toggle();
      final answer = await rig.ask('copy', fromTo('one.txt', 'wait.txt'));
      await setDry(b, true);
      waits.toggle();
      final job = await ended(answer);
      expect(job.status, JobStatus.failed);
      expect(job.error, contains('dry run only'));
      expect(snapshot(), before2);
    });

    test('saved tasks run with rclone dry run forced on', () async {
      await setDry(b, true);
      final before = snapshot();
      save('copy', options: const TransferOptions(dryRun: false));
      final answer = await runTask('copy');
      expect(answer, {
        'jobId': 1,
        'status': 'queued',
        'dryRun': true,
        'note': _note,
      });
      final job = await taskEnded(answer);
      expect(job.status, JobStatus.success);
      expect(snapshot(), before);
      // When it has ended, transfers still says dry run and has the note.
      rig.window.transfers = rig.app.read(jobsControllerProvider);
      final listed = await rig.ask('transfers', {'action': 'list'});
      final row = (listed['transfers']! as List).cast<Map>().single;
      expect(row['jobId'], 1);
      expect(row['state'], 'success');
      expect(row['dryRun'], true);
      expect(row['note'], _note);
      final look = (await rig.log.looks()).firstWhere(
        (e) => e.action == 'tasks',
      );
      expect((look.dryRun, look.note), (true, _note));
      expect(rig.approvals.open, isNull);
    });

    test('tasks that change their source or the destination are dry', () async {
      final before = snapshot();

      // A sync would delete b/extra.txt and replace b/other.txt.
      await setDry(b, true);
      save('sync', options: const TransferOptions(mode: TransferMode.sync));
      final syncAnswer = await runTask('sync');
      expect(syncAnswer['dryRun'], true);
      expect((await taskEnded(syncAnswer)).status, JobStatus.success);
      expect(snapshot(), before);

      // A move changes the source too.
      await setDry(b, false);
      await setDry(a, true);
      save('move', options: const TransferOptions(mode: TransferMode.move));
      final moveAnswer = await runTask('move');
      expect(moveAnswer['dryRun'], true);
      expect((await taskEnded(moveAnswer)).status, JobStatus.success);
      expect(snapshot(), before);

      // A backup is copy only with versions kept, and still has a safe dry run.
      await setDry(b, true);
      save(
        'backup',
        kind: TaskKind.backup,
        options: const TransferOptions(mode: TransferMode.sync),
      );
      final backupAnswer = await runTask('backup');
      expect(backupAnswer['dryRun'], true);
      expect((await taskEnded(backupAnswer)).status, JobStatus.success);
      expect(snapshot(), before);

      save('photos', kind: TaskKind.photos);
      final photosAnswer = await runTask('photos');
      expect(photosAnswer['dryRun'], true);
      expect((await taskEnded(photosAnswer)).status, JobStatus.success);
      expect(snapshot(), before);
    });

    test('tasks in the terminal are not limited by the tick', () async {
      await setDry(b, true);
      await rig.cliOn();
      save('cli');
      final answer = await rig.ask('tasks', {
        'action': 'run',
        'taskId': 'cli',
      }, by: terminal);
      expect(answer.containsKey('dryRun'), false);
      expect((await taskEnded(answer)).status, JobStatus.success);
      expect(text('b/one.txt'), 'one');
    });

    test('two-way sync dry run changes nothing', () async {
      // Make a baseline list once, as a user would in Airclone.
      await engine.rpc('sync/bisync', {
        'path1': '${disk.path}/a',
        'path2': '${disk.path}/b',
        'resync': true,
      });
      await Future<void>.delayed(const Duration(milliseconds: 800));
      put('a/three.txt', 'three');
      put('b/four.txt', 'four');
      await setDry(b, true);
      final before = snapshot();
      save(
        'two',
        options: const TransferOptions(
          mode: TransferMode.bisync,
          baselineEstablished: true,
        ),
      );
      final answer = await runTask('two');
      expect(answer['dryRun'], true);
      expect((await taskEnded(answer)).status, JobStatus.success);
      expect(snapshot(), before);

      // The source side counts too for a two-way sync.
      await setDry(b, false);
      await setDry(a, true);
      final second = await runTask('two');
      expect(second['dryRun'], true);
      expect((await taskEnded(second)).status, JobStatus.success);
      expect(snapshot(), before);
    });

    test('a waiting dry task stays dry when unticked', () async {
      await setDry(b, true);
      final before = snapshot();
      save('copy');
      final waits = rig.app.read(queuePausedProvider.notifier);
      waits.toggle();
      final answer = await runTask('copy');
      expect(answer['dryRun'], true);
      await setDry(b, false);
      waits.toggle();
      final job = await taskEnded(answer);
      expect(job.status, JobStatus.success);
      expect(snapshot(), before);
      rig.window.transfers = rig.app.read(jobsControllerProvider);
      final listed = await rig.ask('transfers', {'action': 'list'});
      final row = (listed['transfers']! as List).cast<Map>().single;
      expect((row['dryRun'], row['note']), (true, _note));
    });

    test(
      'a waiting task ticked in the meantime stops with a clear reason',
      () async {
        final before = snapshot();
        save('late');
        final waits = rig.app.read(queuePausedProvider.notifier);
        waits.toggle();
        final answer = await runTask('late');
        expect(answer.containsKey('dryRun'), false);
        await setDry(b, true);
        waits.toggle();
        final job = await taskEnded(answer);
        expect(job.status, JobStatus.failed);
        expect(job.error, contains('dry run only'));
        expect(snapshot(), before);
        // The task claim was given back and the outcome recorded.
        expect(
          rig.app.read(taskRunGateProvider.notifier).isRunning('late'),
          false,
        );
        final record = rig.app
            .read(tasksProvider)
            .singleWhere((t) => t.id == 'late')
            .history
            .first;
        expect(record.ok, false);
        expect(record.error, contains('dry run only'));
        // And the ended callback got the failed job.
        var noted = false;
        for (var i = 0; i < 40 && !noted; i++) {
          noted = (await rig.log.changes()).any(
            (e) => e.action == 'tasks' && e.outcome == Outcome.failed,
          );
          if (!noted) {
            await Future<void>.delayed(const Duration(milliseconds: 25));
          }
        }
        expect(noted, true);
      },
    );

    test(
      'a user job beside a waiting assistant copy stays untouched',
      () async {
        final waits = rig.app.read(queuePausedProvider.notifier);
        waits.toggle();
        final answer = await rig.ask('copy', fromTo('one.txt', 'wait.txt'));
        final catalog = await rig.catalogOf(engine);
        final placeA = catalog.all.singleWhere((p) => p.label == 'A');
        final placeB = catalog.all.singleWhere((p) => p.label == 'B');
        final userJob = await rig.app
            .read(transferServiceProvider)
            .transfer(
              srcRemote: placeA.remote,
              srcPath: 'one.txt',
              dstRemote: placeB.remote,
              dstPath: 'user.txt',
              type: JobType.copy,
            );
        await setDry(b, true);
        waits.toggle();
        final assistant = await ended(answer);
        expect(assistant.status, JobStatus.failed);
        expect(assistant.error, contains('dry run only'));
        Job? user;
        for (var i = 0; i < 600; i++) {
          final rows = rig.app.read(jobsControllerProvider);
          final row = rows.where((j) => j.id == userJob);
          if (row.isNotEmpty && row.single.isFinished) {
            user = row.single;
            break;
          }
          await Future<void>.delayed(const Duration(milliseconds: 25));
        }
        expect(user, isNotNull);
        expect(user!.status, JobStatus.success);
        expect(user.error, isNull);
        expect(text('b/user.txt'), 'one');
        expect(text('b/wait.txt'), null);
      },
    );

    test(
      'an alias and its disk folder count as the same place, both ways',
      () async {
        rig.local = [...rig.local, folderAt(disk.path, 'Root')];
        final root = await rig.allow('Root', _all);
        final alias = await rig.allow('seen', _all);
        void expectDry(Map<String, Object?> answer) {
          expect(answer['dryRun'], true, reason: '$answer');
          expect(answer['note'], _note, reason: '$answer');
        }

        // The disk folder /x/Docs is dry; commands through alias al: are dry.
        await setDry(a, true);
        final before = snapshot();
        expectDry(
          await rig.ask(
            'copy',
            fromTo('other.txt', 'copied.txt', from: b, to: alias),
          ),
        );
        expect(snapshot(), before);
        expectDry(
          await rig.ask(
            'move',
            fromTo('one.txt', 'moved.txt', from: alias, to: b),
          ),
        );
        expect(snapshot(), before);
        expectDry(
          await rig.ask('new_folder', {
            'place': alias,
            'parent': 'sub',
            'name': 'newdoc',
          }),
        );
        expect(snapshot(), before);
        expectDry(
          await rig.ask('rename', {
            'place': alias,
            'path': 'one.txt',
            'newName': 'uno.txt',
          }),
        );
        expect(snapshot(), before);
        expectDry(
          await rig.ask('delete', {
            'place': alias,
            'paths': ['sub/two.txt'],
          }),
        );
        expect(snapshot(), before);
        save('aliasTask', from: 'seen:sub', to: 'seen:sub2');
        final aliasAnswer = await runTask('aliasTask');
        expectDry(aliasAnswer);
        expect((await taskEnded(aliasAnswer)).status, JobStatus.success);
        expect(snapshot(), before);

        // The alias is dry; commands through the disk folder /x are dry.
        await setDry(a, false);
        await setDry(root, false);
        await setDry(alias, true);
        final before2 = snapshot();
        expectDry(
          await rig.ask(
            'copy',
            fromTo('other.txt', 'a/copied2.txt', from: b, to: root),
          ),
        );
        expect(snapshot(), before2);
        expectDry(
          await rig.ask(
            'move',
            fromTo('a/one.txt', 'moved2.txt', from: root, to: b),
          ),
        );
        expect(snapshot(), before2);
        expectDry(
          await rig.ask('new_folder', {
            'place': root,
            'parent': 'a/sub',
            'name': 'new2',
          }),
        );
        expect(snapshot(), before2);
        expectDry(
          await rig.ask('rename', {
            'place': root,
            'path': 'a/one.txt',
            'newName': 'uno2.txt',
          }),
        );
        expect(snapshot(), before2);
        expectDry(
          await rig.ask('delete', {
            'place': root,
            'paths': ['a/sub/two.txt'],
          }),
        );
        expect(snapshot(), before2);
        save('rootTask', from: '${disk.path}/a/sub', to: '${disk.path}/a/sub2');
        final rootAnswer = await runTask('rootTask');
        expectDry(rootAnswer);
        expect((await taskEnded(rootAnswer)).status, JobStatus.success);
        expect(snapshot(), before2);
      },
    );

    test('a change behind a wrapper to a dry folder is dry', () async {
      Future<String> wrapper(String label) => rig.allow(label, _all);

      await setDry(a, true);
      final before = snapshot();
      final ids = <String, String>{};
      for (final (label, parent, name) in [
        ('crypta', '', 'drycrypt'),
        ('uniona', '', 'dryunion'),
        ('unionlocal', '', 'drylocal'),
        ('chunkera', '', 'drychunk'),
        ('compresseda', '', 'drycompress'),
        ('hashera', '', 'dryhash'),
        ('combinea', 'x', 'drycombine'),
      ]) {
        final place = ids[label] = await wrapper(label);
        final Map<String, Object?> answer;
        try {
          answer = await rig.ask('new_folder', {
            'place': place,
            'parent': parent,
            'name': name,
          });
        } catch (e) {
          throw StateError('$label: $e');
        }
        expect(answer['dryRun'], true, reason: '$label: $answer');
        expect(answer['note'], _note, reason: '$label: $answer');
        expect(snapshot(), before, reason: label);
      }

      // The combine upstream that is not dry is not affected.
      final answer = await rig.ask('new_folder', {
        'place': ids['combinea']!,
        'parent': 'y',
        'name': 'realone',
      });
      expect(answer['dryRun'], isNull, reason: '$answer');
      expect(Directory('${disk.path}/b/realone').existsSync(), true);
    });

    test('a remote that does not lead to the dry folder is not dry', () async {
      await setDry(a, true);
      final before = snapshot();
      final answer = await rig.ask('new_folder', {
        'place': b,
        'parent': '',
        'name': 'fine',
      });
      expect(answer['dryRun'], isNull, reason: '$answer');
      expect(Directory('${disk.path}/b/fine').existsSync(), true);
      expect(answer['created'], true);

      final plain = await rig.allow('unionb', _all);
      final other = await rig.ask('new_folder', {
        'place': plain,
        'parent': '',
        'name': 'fine2',
      });
      expect(other['dryRun'], isNull, reason: '$other');
      expect(Directory('${disk.path}/b/fine2').existsSync(), true);
      expect(snapshot(), isNot(before));
    });
  });
}

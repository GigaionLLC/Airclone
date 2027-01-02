/// Saved tasks with the real engine: set AIRCLONE_RCLONE to an rclone
/// executable. It has a config and a cache of its own.
library;

import 'dart:io';

import 'package:airclone/src/assistant/approval.dart';
import 'package:airclone/src/assistant/errors.dart';
import 'package:airclone/src/assistant/settings.dart';
import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/state/bucket_folders.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/state/task_kind.dart';
import 'package:airclone/src/state/tasks_controller.dart';
import 'package:airclone/src/state/transfer_options.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'assistant_rig.dart';

final _exe = Platform.environment['AIRCLONE_RCLONE'] ?? '';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the real engine', skip: _exe.isEmpty ? 'AIRCLONE_RCLONE' : false, () {
    late Directory disk;
    late HttpRcloneClient engine;
    late AssistantRig rig;

    void put(String path, [String text = 'x']) => File('${disk.path}/$path')
      ..createSync(recursive: true)
      ..writeAsStringSync(text);
    bool there(String path) => File('${disk.path}/$path').existsSync();
    String text(String path) => File('${disk.path}/$path').readAsStringSync();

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
        srcFs: from.contains(':') ? from : '${disk.path}/$from',
        srcLabel: 'from',
        dstFs: '${disk.path}/$to',
        dstLabel: 'to',
        options: options,
        kind: kind,
      );
      rig.app.read(tasksProvider.notifier).add(task);
      return task;
    }

    Map<String, Object?> run(String id) => {'action': 'run', 'taskId': id};
    int runs() =>
        [for (final t in rig.app.read(tasksProvider)) ...t.history].length;

    /// Once it is in the history of the task too.
    Future<Job> ended(Map<String, Object?> answer) async {
      final jobs = rig.app.read(jobsControllerProvider);
      for (var i = 0; i < 1000; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        if (runs() < jobs.length) continue;
        return rig.app
            .read(jobsControllerProvider)
            .singleWhere((j) => j.id + 1 == answer['jobId']);
      }
      throw StateError('it does not end');
    }

    setUp(() async {
      HttpOverrides.global = null;
      SharedPreferences.setMockInitialValues({});
      disk = Directory(
        Directory.systemTemp
            .createTempSync('airclone-tasks')
            .resolveSymbolicLinksSync(),
      );
      addTearDown(() => disk.deleteSync(recursive: true));
      // Nobody listens there.
      put('r.conf', '[dead]\ntype = http\nurl = http://127.0.0.1:1/\n');
      put('a/new.txt', 'new');
      put('a/both.txt', 'longer now');
      put('b/both.txt', 'old');
      put('b/sub/only.txt', 'only');
      put('c/c.txt');
      engine = HttpRcloneClient(
        instanceTag: 'assistanttasks',
        rclonePath: _exe,
        configPath: '${disk.path}/r.conf',
        extraArgs: ['--cache-dir', '${disk.path}/cache'],
      );
      await engine.start();
      addTearDown(engine.quit);
      rig = AssistantRig(
        engine,
        local: [
          for (final n in ['a', 'b', 'c'])
            folderAt('${disk.path}/$n', n.toUpperCase()),
        ],
      );
      for (final n in ['A', 'B']) {
        await rig.allow(n, {Permission.tasks});
      }
      await rig.allow('C', {
        for (final p in Permission.values)
          if (p != Permission.tasks) p,
      });
      await rig.app.read(tasksProvider.notifier).ready;
    });

    test('only what has both ends where it may run tasks', () async {
      save('open', to: 'b/deep/er');
      save('toC', to: 'c');
      save('fromC', from: 'c');
      save('outside', from: 'a/../c');
      save('options', from: ':local,copy_links=true:${disk.path}/a');
      save('beside', from: 'ab');
      final list = await rig.ask('tasks', {'action': 'list'});
      expect(list, {
        'tasks': [
          {
            'id': 'open',
            'name': 'Task open',
            'src': 'A',
            'dst': 'B: deep/er',
            'mode': 'copy',
            'schedule': '',
            'lastRun': null,
          },
        ],
      });
      expect((await rig.log.changes()), isEmpty);
      final said = <String>{};
      for (final id in ['toC', 'fromC', 'outside', 'options', 'beside', 'no']) {
        try {
          await rig.ask('tasks', run(id));
          fail('$id was run');
        } on AssistantError catch (e) {
          said.add('${e.code} ${e.message}');
        }
      }
      expect(said, hasLength(1));
      expect(rig.log.file.readAsStringSync(), isNot(contains('Task')));
      expect(rig.app.read(jobsControllerProvider), isEmpty);
    });

    test('a backup runs without a question, whatever is saved in it', () async {
      save(
        'keep',
        kind: TaskKind.backup,
        options: const TransferOptions(mode: TransferMode.sync),
      );
      final answer = await rig.ask('tasks', run('keep'));
      expect(answer, {'jobId': 1, 'status': 'queued'});
      expect((await ended(answer)).status, JobStatus.success);
      expect((text('b/both.txt'), text('b/new.txt')), ('longer now', 'new'));
      // Each replaced version is kept under the time it was replaced.
      final kept = Directory('${disk.path}/b')
          .listSync()
          .whereType<File>()
          .where(
            (f) => RegExp(
              r'^both\.replaced-\d{8}-\d{9}\.txt$',
            ).hasMatch(f.uri.pathSegments.last),
          );
      expect(kept.map((f) => f.readAsStringSync()), ['old']);
      expect(there('b/sub/only.txt'), true);
      expect(rig.core.startedByAssistants, {0});
      final row = (await rig.log.changes()).single;
      expect(
        (row.place, row.toPlace, row.note, row.allowed),
        ('A', 'B', 'task “Task keep”, job 1', false),
      );
      expect(rig.app.read(tasksProvider).single.history.single.ok, true);
    });

    test('a sync says what it deletes and replaces', () async {
      save('sync', options: const TransferOptions(mode: TransferMode.sync));
      late Question asked;
      await expectLater(
        rig.askAllowed(
          'tasks',
          run('sync'),
          allow: false,
          meanwhile: (q) => asked = q,
        ),
        refused(AssistantCode.approvalDeclined),
      );
      expect(there('b/new.txt'), false);
      expect(asked.title, 'Run the task “Task sync” (sync, one way)?');
      expect((asked.from, asked.place), ('A', 'B'));
      expect(asked.paths, ['sub/only.txt', 'both.txt']);
      expect(asked.about, ['Is deleted.', 'Is replaced.']);
      expect(
        asked.total,
        'Tried out: deletes 1 file in the target, replaces 1 file, copies 1 '
        'file.',
      );
      expect(asked.warning, contains('does not go to a trash'));

      final answer = await rig.askAllowed('tasks', run('sync'));
      expect((await ended(answer)).status, JobStatus.success);
      expect(there('b/sub/only.txt'), false);
      expect(text('b/both.txt'), 'longer now');
      expect((await rig.log.changes()).first.allowed, true);
    });

    test('what it would do is looked at again after the question', () async {
      save('sync', options: const TransferOptions(mode: TransferMode.sync));
      for (final change in [
        // As many as before, but another one.
        () => File(
          '${disk.path}/b/sub/only.txt',
        ).renameSync('${disk.path}/b/sub/else.txt'),
        () => rig.app
            .read(tasksProvider.notifier)
            .update(save('x').copyWith(name: 'x')),
        () {
          final now = rig.app.read(tasksProvider).first;
          rig.app
              .read(tasksProvider.notifier)
              .update(now.copyWith(dstFs: '${disk.path}/b/sub'));
        },
      ].indexed) {
        final (i, does) = change;
        final done = rig.askAllowed(
          'tasks',
          run('sync'),
          meanwhile: (_) => does(),
        );
        if (i == 1) {
          // Another task is no reason.
          await ended(await done);
          put('b/again.txt');
        } else {
          await expectLater(done, refused(AssistantCode.approvalStale));
        }
      }
      expect(there('b/again.txt'), true);
    });

    test('no sync from nothing, and none over its limit', () async {
      for (final n in ['1', '2']) {
        put('b/$n');
      }
      // Only keeps the folder, and does not count.
      put('a/none/$kFolderKeeper', '');
      await rig.allow('dead', {Permission.tasks});
      Directory('${disk.path}/a/hollow/deep').createSync(recursive: true);
      const sync = TransferOptions(mode: TransferMode.sync);
      save('none', from: 'a/none', options: sync);
      save('hollow', from: 'a/hollow', options: sync);
      save('gone', from: 'a/gone', options: sync);
      save('dead', from: 'dead:', kind: TaskKind.backup);
      save('much', options: sync.copyWith(maxDeleteFiles: 2));
      for (final (id, code, says) in [
        ('none', AssistantCode.badRequest, 'no files'),
        ('hollow', AssistantCode.badRequest, 'no files'),
        ('gone', AssistantCode.notFound, ''),
        ('dead', AssistantCode.notFound, ''),
        ('much', AssistantCode.badRequest, 'delete 3 files'),
      ]) {
        await expectLater(
          rig.ask('tasks', run(id)),
          throwsA(
            isA<AssistantError>()
                .having((e) => e.code, 'code', code)
                .having((e) => e.message, 'message', contains(says)),
          ),
          reason: id,
        );
      }
      expect(there('b/sub/only.txt'), true);
      expect(rig.app.read(jobsControllerProvider), isEmpty);
    });

    test('a copy asks when it replaces something', () async {
      save('copy');
      late Question asked;
      await rig
          .askAllowed('tasks', run('copy'), meanwhile: (q) => asked = q)
          .then(ended);
      expect(asked.paths, ['both.txt']);
      expect(text('b/both.txt'), 'longer now');

      // Nothing is in the way, so it does not; and what comes later stays.
      put('a/late.txt', 'from a');
      rig.app.read(queuePausedProvider.notifier).toggle();
      final answer = await rig.ask('tasks', run('copy'));
      // It is not asked about what cannot be done anyway.
      put('a/both.txt', 'changed again');
      await expectLater(
        rig.ask('tasks', run('copy')),
        refused(AssistantCode.busy),
      );
      put('a/both.txt', 'longer now');
      put('b/late.txt', 'was here first');
      rig.app.read(queuePausedProvider.notifier).toggle();
      expect((await ended(answer)).status, JobStatus.success);
      expect(text('b/late.txt'), 'was here first');
    });

    test('a move, and a target that others see, ask', () async {
      const kept = TransferOptions(keepReplaced: true);
      save('move', options: kept.copyWith(mode: TransferMode.move));
      save('up', options: kept);
      save('beside', to: 'b/own', options: kept);
      late Question asked;
      void see(Question q) => asked = q;
      final done = rig.askAllowed(
        'tasks',
        run('move'),
        allow: false,
        meanwhile: see,
      );
      await expectLater(done, refused(AssistantCode.approvalDeclined));
      expect(asked.total, endsWith('replaces 1 file, moves 1 file.'));
      expect(asked.warning, contains('no longer in the source'));
      expect(asked.warning, contains('kept under another name'));

      // Only a folder in the target of the second one.
      await rig.allow('B', {Permission.look}, root: 'sub', shared: true);
      await expectLater(
        rig.askAllowed('tasks', run('up'), allow: false, meanwhile: see),
        refused(AssistantCode.approvalDeclined),
      );
      expect(asked.warning, contains('others can see'));
      expect(there('b/new.txt'), false);
      await ended(await rig.ask('tasks', run('beside')));
      expect(there('b/own/new.txt'), true);
    });

    test('both ways: tried out by the engine', () async {
      const two = TransferOptions(mode: TransferMode.bisync);
      save('first', options: two);
      save('two', options: two.copyWith(baselineEstablished: true));
      await expectLater(
        rig.ask('tasks', run('first')),
        refused(AssistantCode.badRequest),
      );
      await engine.rpc('sync/bisync', {
        'path1': '${disk.path}/a',
        'path2': '${disk.path}/b',
        'resync': true,
      });
      File('${disk.path}/a/new.txt').deleteSync();
      put('b/more.txt', 'more');
      late Question asked;
      final answer = await rig.askAllowed(
        'tasks',
        run('two'),
        meanwhile: (q) {
          asked = q;
          expect(there('b/new.txt'), true);
          expect(there('a/more.txt'), false);
        },
      );
      expect(
        asked.total,
        'Tried out: deletes 1 file and copies 1 file, both sides together.',
      );
      expect((await ended(answer)).status, JobStatus.success);
      expect(there('b/new.txt'), false);
      expect(text('a/more.txt'), 'more');
    });

    test('a link that leads out of the place ends it', () async {
      Link('${disk.path}/b/out').createSync('../c');
      save('out', to: 'b/out');
      save('below', to: 'b/out/new');
      for (final id in ['out', 'below']) {
        await expectLater(
          rig.ask('tasks', run(id)),
          refused(AssistantCode.linkOutside),
          reason: id,
        );
      }
    });

    test('one that waits is looked at again when its turn comes', () async {
      final waits = rig.app.read(queuePausedProvider.notifier);
      put('b/in/x.txt');
      save('one', to: 'b/in');
      Future<JobStatus> after(Future<void> Function() meanwhile) async {
        waits.toggle();
        final answer = await rig.ask('tasks', run('one'));
        await meanwhile();
        waits.toggle();
        return (await ended(answer)).status;
      }

      expect(
        await after(
          () =>
              rig.settings.change((now) async => now.copyWith(enabled: false)),
        ),
        JobStatus.failed,
      );
      await rig.settings.change((now) async => now.copyWith(enabled: true));
      expect(
        await after(() async {
          Directory('${disk.path}/b/in').renameSync('${disk.path}/was');
          Link('${disk.path}/b/in').createSync('../c');
        }),
        JobStatus.failed,
      );
      expect(there('c/new.txt'), false);
      Link('${disk.path}/b/in').deleteSync();
      Directory('${disk.path}/was').renameSync('${disk.path}/b/in');
      expect(await after(() async {}), JobStatus.success);
      expect(there('b/in/new.txt'), true);
    });

    test('only these words', () async {
      for (final args in [
        {'action': 'run'},
        {'action': 'list', 'taskId': 'x'},
        {'action': 'stop'},
        {'action': 'run', 'taskId': ''},
      ]) {
        await expectLater(
          rig.ask('tasks', args),
          refused(AssistantCode.badRequest),
        );
      }
    });
  });
}

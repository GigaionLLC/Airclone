/// New folders, renames, copies and moves with the real engine: set
/// AIRCLONE_RCLONE to an rclone executable. It has a config of its own.
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:airclone/src/assistant/activity_log.dart';
import 'package:airclone/src/assistant/errors.dart';
import 'package:airclone/src/assistant/settings.dart';
import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/file_ops.dart';
import 'package:airclone/src/state/file_undo.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/state/transfer_service.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'assistant_rig.dart';

final _exe = Platform.environment['AIRCLONE_RCLONE'] ?? '';

const _organize = {
  Permission.look,
  Permission.read,
  Permission.add,
  Permission.move,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the real engine', skip: _exe.isEmpty ? 'AIRCLONE_RCLONE' : false, () {
    late Directory disk;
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
    void link(String path, String to) =>
        Link('${disk.path}/$path').createSync(to, recursive: true);

    /// Everything there is, without what links lead to.
    List<String> all() => [
      for (final e in disk.listSync(recursive: true, followLinks: false))
        if (!e.path.endsWith('r.conf'))
          [
            e.path.substring(disk.path.length + 1),
            if (e is File) e.readAsStringSync(),
          ].join('='),
    ]..sort();

    Future<void> start([List<String> flags = const []]) async {
      engine = HttpRcloneClient(
        instanceTag: 'assistantchange',
        rclonePath: _exe,
        configPath: '${disk.path}/r.conf',
        extraArgs: flags,
      );
      await engine.start();
      rig = AssistantRig(
        engine,
        local: [
          folderAt('${disk.path}/a', 'A'),
          folderAt('${disk.path}/b', 'B'),
        ],
        followsLinks: flags.isNotEmpty,
      );
      // After the rig's folder is made, so this stops the engine before that
      // folder is removed when a test times out.
      addTearDown(engine.quit);
      a = await rig.allow('A', _organize);
      b = await rig.allow('B', _organize);
    }

    Future<void> mayReplace() => rig.settings.change(
      (now) async => now.copyWith(set: AssistantSet.everything),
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

    /// How the transfer ended that [answer] tells of.
    Future<Job> ended(Map<String, Object?> answer) async {
      for (var i = 0; i < 400; i++) {
        final job = rig.app
            .read(jobsControllerProvider)
            .singleWhere((j) => j.id == (answer['jobId']! as int) - 1);
        if (job.isFinished) return job;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      throw StateError('it does not end');
    }

    Future<ActivityEntry> last() async => (await rig.log.changes()).first;

    setUp(() async {
      HttpOverrides.global = null;
      SharedPreferences.setMockInitialValues({});
      disk = Directory(
        Directory.systemTemp
            .createTempSync('airclone-change')
            .resolveSymbolicLinksSync(),
      );
      addTearDown(() => disk.deleteSync(recursive: true));
      put(
        'r.conf',
        '[real]\ntype = local\ncopy_links = true\n'
            '[seen]\ntype = alias\nremote = real:${disk.path}/a\n',
      );
      put('a/one.txt', 'one');
      put('a/sub/two.txt', 'two');
      put('b/other.txt', 'other');
      put('private/secret.txt', 'secret');
      await start();
    });

    test('a new folder', () async {
      expect(
        await rig.ask('new_folder', {
          'place': a,
          'parent': 'sub',
          'name': 'new',
        }),
        {'path': 'sub/new', 'created': true},
      );
      expect(Directory('${disk.path}/a/sub/new').existsSync(), true);
      expect(rig.window.outOfDate, ['A']);
      final row = await last();
      expect((row.action, row.place, row.path), ('new_folder', 'A', 'sub/new'));
      expect((row.outcome, row.allowed), (Outcome.done, false));

      link('a/out', '../private');
      final before = all();
      for (final (parent, name, code) in [
        ('', 'sub', AssistantCode.exists),
        ('', 'one.txt', AssistantCode.exists),
        ('none', 'x', AssistantCode.notFound),
        ('one.txt', 'x', AssistantCode.notFound),
        ('out', 'x', AssistantCode.linkOutside),
        ('..', 'x', AssistantCode.pathOutside),
        ('', '..', AssistantCode.badRequest),
        ('', 'x/y', AssistantCode.badRequest),
        ('', 'x\x00', AssistantCode.badRequest),
      ]) {
        await expectLater(
          rig.ask('new_folder', {'place': a, 'parent': parent, 'name': name}),
          refused(code),
          reason: '$parent/$name',
        );
      }
      expect(all(), before);
    });

    test('a rename, which the user can take back', () async {
      Future<Object?> rename(String path, String name, {bool? dryRun}) =>
          rig.ask('rename', {
            'place': a,
            'path': path,
            'newName': name,
            'dryRun': ?dryRun,
          });
      final before = all();
      expect(await rename('sub/two.txt', 'three.txt', dryRun: true), {
        'planned': {
          'path': 'sub/two.txt',
          'newPath': 'sub/three.txt',
          'isDir': false,
          'bytes': 3,
        },
      });
      expect(all(), before);
      expect(await rig.log.changes(), isEmpty);

      expect(await rename('sub/two.txt', 'three.txt'), {'ok': true});
      expect(await rename('sub', 'Sub'), {'ok': true});
      expect(text('a/Sub/three.txt'), 'two');
      final row = await last();
      expect((row.path, row.toPath, row.toPlace), ('sub', 'Sub', ''));

      final history = rig.app.read(undoHistoryProvider);
      expect(history, hasLength(2));
      for (final action in history) {
        expect(
          await rig.app
              .read(fileOpsProvider)
              .undoRename(action.items.single, valid: () => true),
          null,
        );
      }
      expect(all(), before);

      put('a/taken.txt', 'taken');
      link('a/broken', 'gone');
      for (final (path, name, code) in [
        ('one.txt', 'taken.txt', AssistantCode.exists),
        ('one.txt', 'sub', AssistantCode.exists),
        ('one.txt', 'broken', AssistantCode.exists),
        ('one.txt', 'one.txt', AssistantCode.badRequest),
        ('one.txt', 'sub/x', AssistantCode.badRequest),
        ('', 'x', AssistantCode.badRequest),
        ('none', 'x', AssistantCode.notFound),
      ]) {
        await expectLater(
          rename(path, name),
          refused(code),
          reason: '$path $name',
        );
      }
      expect(text('a/taken.txt'), 'taken');
      expect(text('a/one.txt'), 'one');
    });

    test('a copy goes on by itself and is in the list', () async {
      final before = all();
      final plan = await rig.ask('copy', fromTo('sub', 'new', dryRun: true));
      expect(plan['planned'], {
        'path': 'sub',
        'newPath': 'new',
        'isDir': true,
        'replaces': false,
        'asks': false,
      });
      expect(all(), before);
      expect(rig.app.read(jobsControllerProvider), isEmpty);

      final answer = await rig.ask('copy', fromTo('sub', 'new'));
      expect(answer, {'jobId': 1, 'status': 'queued'});
      expect((await ended(answer)).status, JobStatus.success);
      expect(text('b/new/two.txt'), 'two');
      expect(text('a/sub/two.txt'), 'two');
      expect(rig.core.startedByAssistants, {0});
      expect(rig.app.read(undoHistoryProvider), isEmpty);
      final row = await last();
      expect(
        (row.place, row.path, row.toPlace, row.toPath, row.note),
        ('A', 'sub', 'B', 'new', 'job 1'),
      );
    });

    test('a move can be taken back', () async {
      final answer = await rig.ask('move', fromTo('one.txt', 'uno.txt'));
      expect((await ended(answer)).status, JobStatus.success);
      expect((text('a/one.txt'), text('b/uno.txt')), (null, 'one'));
      final action = rig.app.read(undoHistoryProvider).single;
      expect(
        await rig.app
            .read(transferServiceProvider)
            .undoMove(action.items.single, valid: () => true),
        null,
      );
      expect((text('a/one.txt'), text('b/uno.txt')), ('one', null));
    });

    test('what is there stays, or is replaced once the user agrees', () async {
      put('b/one.txt', 'old');
      final copy = fromTo('one.txt', 'one.txt');
      await expectLater(
        rig.ask('copy', copy),
        throwsA(
          isA<AssistantError>()
              .having((e) => e.code, 'code', AssistantCode.exists)
              .having((e) => e.message, 'names it', contains('"one.txt"'))
              .having((e) => e.message, 'why', contains('not allowed to')),
        ),
      );
      await mayReplace();
      final plan = await rig.ask('copy', {...copy, 'dryRun': true});
      expect(plan['planned'], containsPair('replaces', true));
      expect(plan['planned'], containsPair('asks', true));

      await expectLater(
        rig.askAllowed('copy', copy, allow: false),
        refused(AssistantCode.approvalDeclined),
      );
      // Changed, or gone, between the question and the answer.
      await expectLater(
        rig.askAllowed(
          'copy',
          copy,
          meanwhile: (_) => put('b/one.txt', 'newer'),
        ),
        refused(AssistantCode.approvalStale),
      );
      await expectLater(
        rig.askAllowed('copy', copy, meanwhile: (_) => put('a/one.txt', 'ONE')),
        refused(AssistantCode.approvalStale),
      );
      expect(rig.app.read(jobsControllerProvider), isEmpty);
      expect(text('b/one.txt'), 'newer');
      expect((await last()).allowed, true);

      final answer = await rig.askAllowed(
        'move',
        copy,
        meanwhile: (q) {
          expect(q.title, 'Replace the file “one.txt”?');
          expect((q.place, q.from), ('B', 'A: one.txt'));
          expect(q.paths, ['one.txt']);
        },
      );
      expect((await ended(answer)).status, JobStatus.success);
      expect((text('a/one.txt'), text('b/one.txt')), (null, 'ONE'));
      final row = await last();
      expect((row.outcome, row.allowed), (Outcome.done, true));

      // A rename to a name that is taken is the same.
      put('a/one.txt', 'again');
      put('a/two.txt', 'two');
      final args = {'place': a, 'path': 'one.txt', 'newName': 'two.txt'};
      final renamed = await rig.askAllowed('rename', args);
      expect(renamed['ok'], true);
      expect((text('a/one.txt'), text('a/two.txt')), (null, 'again'));
    });

    test('folders and links are not replaced', () async {
      await mayReplace();
      put('b/dir/keep.txt', 'keep');
      put('b/file', 'file');
      link('b/link', 'file');
      link('b/away', '../private/secret.txt');
      link('b/broken', 'gone');
      final before = all();
      for (final (src, dst) in [
        ('one.txt', 'dir'),
        ('sub', 'dir'),
        ('sub', 'file'),
        ('one.txt', 'link'),
        ('one.txt', 'away'),
        ('one.txt', 'broken'),
      ]) {
        for (final command in ['copy', 'move']) {
          await expectLater(
            rig.ask(command, fromTo(src, dst)),
            refused(AssistantCode.exists),
            reason: '$command $src $dst',
          );
        }
      }
      expect(all(), before);
    });

    test('nothing goes into itself or over itself', () async {
      await mayReplace();
      put('a/sub/deep/sub/x.txt', 'x');
      link('a/way', 'sub');
      final before = all();
      for (final (src, dst, code) in [
        ('one.txt', 'one.txt', AssistantCode.badRequest),
        ('sub', 'sub', AssistantCode.badRequest),
        ('sub', 'sub/new', AssistantCode.badRequest),
        ('sub', 'way/new', AssistantCode.badRequest),
        ('sub/deep/sub/x.txt', 'sub', AssistantCode.exists),
        ('one.txt', '', AssistantCode.badRequest),
        ('one.txt', 'sub/', AssistantCode.badRequest),
        ('', 'x', AssistantCode.badRequest),
      ]) {
        for (final command in ['copy', 'move']) {
          await expectLater(
            rig.ask(command, fromTo(src, dst, to: a)),
            refused(code),
            reason: '$command $src $dst',
          );
        }
      }
      expect(all(), before);
      expect(rig.app.read(jobsControllerProvider), isEmpty);
    });

    for (final flags in [
      const <String>[],
      const ['--copy-links'],
    ]) {
      test('no link carries anything out of its place $flags', () async {
        if (flags.isNotEmpty) await start(flags);
        link('a/sub/out', '../../private');
        link('a/sub/outfile', '../../private/secret.txt');
        link('a/way', 'sub');
        link('a/door', '../private');
        for (final path in ['door', 'door/secret.txt', 'sub/outfile']) {
          for (final command in ['copy', 'move']) {
            await expectLater(
              rig.ask(command, fromTo(path, 'x')),
              refused(AssistantCode.linkOutside),
              reason: '$command $path',
            );
          }
        }
        await expectLater(
          rig.ask('copy', fromTo('one.txt', 'door/x', to: a)),
          refused(AssistantCode.linkOutside),
        );
        for (final (from, to) in [('sub', 'c1'), ('way', 'c2')]) {
          final job = await ended(await rig.ask('copy', fromTo(from, to)));
          expect(job.status, JobStatus.success, reason: '$from ${job.error}');
          expect(text('b/$to/two.txt'), 'two');
          expect(
            Directory('${disk.path}/b/$to').listSync(followLinks: false),
            hasLength(1),
          );
        }
        if (flags.isNotEmpty) {
          await expectLater(
            rig.ask('move', fromTo('sub', 'm')),
            refused(AssistantCode.linkOutside),
          );
        } else {
          final job = await ended(await rig.ask('move', fromTo('sub', 'm')));
          expect(job.status, JobStatus.success, reason: job.error);
        }
        expect(text('private/secret.txt'), 'secret');
        expect(all().where((e) => e.contains('=secret')), [
          'private/secret.txt=secret',
        ]);
      });
    }

    test('nor does a move, where the settings of a remote say so', () async {
      final seen = await rig.allow('seen', _organize);
      link('a/sub/out', '../../private');
      link('a/way', 'sub');
      final before = all();
      for (final path in ['sub', 'way']) {
        await expectLater(
          rig.ask('move', fromTo(path, 'm', from: seen)),
          refused(AssistantCode.linkOutside),
          reason: path,
        );
      }
      expect(all(), before);
      // Where it is not so, the link itself is moved.
      final job = await ended(await rig.ask('move', fromTo('way', 'm')));
      expect(job.status, JobStatus.success, reason: job.error);
      expect(all(), containsAll(before.where((e) => e != 'a/way')));
      expect(FileSystemEntity.isLinkSync('${disk.path}/b/m'), true);
    });

    test('what comes while a transfer waits is left alone', () async {
      rig.app.read(queuePausedProvider.notifier).toggle();
      final answer = await rig.ask('move', fromTo('one.txt', 'late.txt'));
      put('b/late.txt', 'late');
      // Its name is taken as soon as it waits.
      await expectLater(
        rig.ask('copy', fromTo('sub', 'late.txt')),
        refused(AssistantCode.exists),
      );
      rig.app.read(queuePausedProvider.notifier).toggle();
      expect((await ended(answer)).status, JobStatus.failed);
      expect((text('a/one.txt'), text('b/late.txt')), ('one', 'late'));
      expect(rig.app.read(undoHistoryProvider), isEmpty);
      // The list says how it ended.
      final row = await last();
      expect(
        (row.outcome, row.error, row.note),
        (Outcome.failed, 'engine', 'job 1'),
      );
    });

    test('what waits is looked at again when its turn comes', () async {
      final waits = rig.app.read(queuePausedProvider.notifier);
      put('secret.txt', 'secret');
      put('a/two.txt', 'two');
      put('a/deep/three.txt', 'three');
      put('deeper/three.txt', 'secret too');

      /// Starts [command], and what [meanwhile] does comes before its turn.
      Future<JobStatus> after(
        String command,
        Map<String, Object?> args,
        Future<void> Function() meanwhile,
      ) async {
        waits.toggle();
        final answer = await rig.ask(command, args);
        await meanwhile();
        waits.toggle();
        return (await ended(answer)).status;
      }

      Future<void> change(
        AssistantSettings Function(AssistantSettings now) how,
      ) => rig.settings.change((now) async => how(now));

      // A link that comes later leads out of the place as well.
      expect(
        await after('copy', fromTo('one.txt', 'x1.txt'), () async {
          file('a/one.txt').deleteSync();
          link('a/one.txt', '../secret.txt');
        }),
        JobStatus.failed,
      );
      expect(
        await after('copy', fromTo('deep/three.txt', 'x2.txt'), () async {
          Directory('${disk.path}/a/deep').deleteSync(recursive: true);
          link('a/deep', '../deeper');
        }),
        JobStatus.failed,
      );
      final before = await rig.settings.load();
      for (final (name, how)
          in <(String, AssistantSettings Function(AssistantSettings))>[
            ('off', (now) => now.copyWith(enabled: false)),
            (
              'the place is gone',
              (now) => now.copyWith(
                places: [
                  for (final g in now.places)
                    if (g.id != b) g,
                ],
              ),
            ),
            (
              'no reading',
              (now) => now.copyWith(
                places: [
                  for (final g in now.places)
                    g.allowing(g.allow.difference({Permission.read})),
                ],
              ),
            ),
          ]) {
        expect(
          await after('move', fromTo('two.txt', 'x3.txt'), () => change(how)),
          JobStatus.failed,
          reason: name,
        );
        await change((_) => before);
      }
      expect([
        for (final l in all())
          if (l.startsWith('b/')) l,
      ], isNot(anyElement(startsWith('b/x'))));
      expect(text('a/two.txt'), 'two');
      // And with nothing changed it goes on.
      expect(
        await after('move', fromTo('two.txt', 'x4.txt'), () async {}),
        JobStatus.success,
      );
    });

    test('a name is one name, however a remote writes it', () async {
      file('r.conf').writeAsStringSync('''

[odd]
type = local
encoding = None

[raw]
type = alias
remote = odd:${disk.path}/a
''', mode: FileMode.append);
      final raw = await rig.allow('raw', _organize);
      final before = all();
      for (final name in ['..／new', '．．／new', '..／b／new']) {
        for (final (command, args) in <(String, Map<String, Object?>)>[
          ('copy', fromTo('one.txt', name, to: raw)),
          ('new_folder', {'place': raw, 'parent': '', 'name': name}),
          ('rename', {'place': raw, 'path': 'one.txt', 'newName': name}),
        ]) {
          await expectLater(
            () async {
              final answer = await rig.ask(command, args);
              if (answer.containsKey('jobId')) await ended(answer);
            }(),
            throwsA(isA<AssistantError>()),
            reason: '$command $name',
          );
        }
      }
      expect(all(), before);
    });

    test('what goes wrong names nothing of this computer', () async {
      await mayReplace();
      put('a/dir/x.txt');
      put('b/shut/x.txt');
      put('a/shut.txt');
      Process.runSync('chmod', ['000', '${disk.path}/a/shut.txt']);
      Process.runSync('chmod', ['500', '${disk.path}/b/shut']);
      addTearDown(
        () => Process.runSync('chmod', ['700', '${disk.path}/b/shut']),
      );
      final said = <String>[];
      for (final (command, args) in <(String, Map<String, Object?>)>[
        ('copy', fromTo('shut.txt', 'new.txt')),
        ('copy', fromTo('one.txt', 'shut/new.txt')),
        ('move', fromTo('dir', 'shut/dir')),
        ('new_folder', {'place': b, 'parent': 'shut', 'name': 'n'}),
        ('rename', {'place': b, 'path': 'shut/x.txt', 'newName': 'y.txt'}),
        ('read_file', {'place': a, 'path': 'shut.txt'}),
        ('list', {'place': a, 'path': 'one.txt'}),
      ]) {
        try {
          final answer = await rig.ask(command, args);
          said.add('$answer');
          if (answer.containsKey('jobId')) {
            expect((await ended(answer)).status, JobStatus.failed);
          }
        } on AssistantError catch (e) {
          said.add('$e ${e.message}');
        }
      }
      try {
        said.add(
          '${await rig.askAllowed('delete', {
            'place': b,
            'paths': ['shut/x.txt'],
          })}',
        );
      } on AssistantError catch (e) {
        said.add('$e ${e.message}');
      }
      said
        ..add('${await rig.ask('transfers', {'action': 'list'})}')
        ..add(rig.log.file.readAsStringSync());
      expect(text('b/shut/x.txt'), 'x');
      for (final hidden in [disk.path, 'permission denied', 'Exception']) {
        expect(said.join('\n'), isNot(contains(hidden)), reason: hidden);
      }
    }, skip: Platform.isWindows ? 'chmod' : null);

    test('without its engine nothing is begun', () async {
      await mayReplace();
      put('b/one.txt', 'old');
      final gone = rig.app.read(engineControllerProvider.notifier) as RigEngine;
      await expectLater(
        rig.askAllowed(
          'copy',
          fromTo('one.txt', 'one.txt'),
          meanwhile: (_) => gone.goes(),
        ),
        throwsA(
          isA<AssistantError>().having((e) => e.code.wire, 'wire', 'engine'),
        ),
      );
      // Nor by a new one, which can have another config.
      final other = HttpRcloneClient(
        instanceTag: 'assistantchgnew',
        rclonePath: _exe,
        configPath: '${disk.path}/r.conf',
      );
      await other.start();
      addTearDown(other.quit);
      gone.isNow(engine);
      await expectLater(
        rig.askAllowed(
          'copy',
          fromTo('one.txt', 'one.txt'),
          meanwhile: (_) => gone.isNow(other),
        ),
        throwsA(isA<AssistantError>()),
      );
      expect(text('b/one.txt'), 'old');
      expect(rig.app.read(jobsControllerProvider), isEmpty);
    });
  });
}

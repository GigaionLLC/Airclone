/// A two-way task saved before Android compared times: its first sync again,
/// against the real engine. Opt-in: set AIRCLONE_RCLONE to an rclone 1.76.1
/// executable.
@Timeout(Duration(minutes: 3))
library;

import 'dart:io';

import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/file_times.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/state/scheduler_controller.dart';
import 'package:airclone/src/state/task_run_gate.dart';
import 'package:airclone/src/state/task_schedule.dart';
import 'package:airclone/src/state/task_runner.dart';
import 'package:airclone/src/state/tasks_controller.dart';
import 'package:airclone/src/state/transfer_options.dart';
import 'package:airclone/src/state/transfer_service.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

/// The engine as it is now: the old one until [swap].
final _engine = StateProvider<RcloneClient?>((ref) => null);

class _Ready extends EngineController {
  @override
  EngineUi build() =>
      EngineUi(phase: EnginePhase.ready, client: ref.watch(_engine));
}

void main() {
  final exe = Platform.environment['AIRCLONE_RCLONE'] ?? '';

  group(
    'the first sync again',
    skip: exe.isEmpty ? 'AIRCLONE_RCLONE' : false,
    () {
      late Directory root;
      late ProviderContainer c;
      late HttpRcloneClient old;
      late HttpRcloneClient now;

      File file(String path) => File('${root.path}/$path');
      void write(String path, String contents, DateTime time) => file(path)
        ..createSync(recursive: true)
        ..writeAsStringSync(contents)
        ..setLastModifiedSync(time);
      String? read(String path) =>
          file(path).existsSync() ? file(path).readAsStringSync() : null;

      /// The one file of [side] that the first sync kept under [name].
      String? kept(String side, String name) {
        final folders = Directory('${root.path}/$side')
            .listSync()
            .whereType<Directory>()
            .where((d) => d.path.split('/').last.startsWith(kKeptFolder));
        for (final d in folders) {
          final f = File('${d.path}/$name');
          if (f.existsSync()) return f.readAsStringSync();
        }
        return null;
      }

      DateTime at(int hour) => DateTime(2026, 3, 1, hour);

      setUp(() async {
        TestWidgetsFlutterBinding.ensureInitialized();
        HttpOverrides.global = null;
        SharedPreferences.setMockInitialValues({});
        root = Directory.systemTemp.createTempSync('airclone-again');
        Directory('${root.path}/phone').createSync();
        Directory('${root.path}/pc').createSync();
        final cfg = file('rclone.conf')
          ..writeAsStringSync('[far]\ntype = local\n');
        HttpRcloneClient make(String tag, Map<String, String> env) =>
            HttpRcloneClient(
              instanceTag: tag,
              rclonePath: exe,
              configPath: cfg.path,
              extraArgs: ['--cache-dir', '${root.path}/cache'],
              extraEnv: env,
            );
        old = make('againold', {'RCLONE_LOCAL_NO_SET_MODTIME': 'true'});
        now = make('againnow', const {});
        addTearDown(() async {
          await old.quit();
          await now.quit();
          root.deleteSync(recursive: true);
        });
        await old.start();
        await now.start();
        c = ProviderContainer(
          overrides: [engineControllerProvider.overrideWith(_Ready.new)],
        );
        addTearDown(c.dispose);
        // The supervisor of a run looks once more after its job has ended.
        addTearDown(() => Future<void>.delayed(const Duration(seconds: 3)));
        c.read(_engine.notifier).state = old;
        c.read(fileTimesProvider.notifier).state = FileTimes.refused;
        await c.read(tasksProvider.notifier).ready;
      });

      TransferTask task() => c.read(tasksProvider).single;

      Future<Job> ended(int id) async {
        final deadline = DateTime.now().add(const Duration(seconds: 30));
        while (DateTime.now().isBefore(deadline)) {
          final job = c.read(jobsControllerProvider.notifier).jobOf(id)!;
          if (job.status == JobStatus.success ||
              job.status == JobStatus.failed) {
            await Future<void>.delayed(const Duration(milliseconds: 300));
            return job;
          }
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
        fail('the job did not end');
      }

      int newest() => c
          .read(jobsControllerProvider)
          .map((j) => j.id)
          .reduce((a, b) => a > b ? a : b);

      Future<Job> first(String resyncMode) async {
        await c.read(taskRunGateProvider.notifier).tryClaim(task().id);
        await startBaselineRun(
          c,
          task(),
          resyncMode: resyncMode,
          dryRun: false,
        );
        return ended(newest());
      }

      Future<Job> run() async => ended(
        await c
            .read(transferServiceProvider)
            .transferAdvancedRaw(
              srcFs: task().srcFs,
              dstFs: task().dstFs,
              srcLabel: 'Phone',
              dstLabel: 'PC',
              options: task().options,
            ),
      );

      void save() => c
          .read(tasksProvider.notifier)
          .add(
            TransferTask(
              id: 't',
              name: 'Both',
              srcFs: '${root.path}/phone',
              srcLabel: 'Phone',
              dstFs: 'far:${root.path}/pc',
              dstLabel: 'PC',
              options: const TransferOptions(mode: TransferMode.bisync),
            ),
          );

      /// The engine of the update.
      void update() {
        c.read(_engine.notifier).state = now;
        c.read(fileTimesProvider.notifier).state = FileTimes.kept;
      }

      bool again() => needsFirstSyncAgain(
        task().options,
        task().srcFs,
        task().dstFs,
        c.read(fileTimesProvider),
      );

      test('a stale copy that looks newer loses nothing', () async {
        write('pc/doc.txt', 'first', at(8));
        write('pc/gone.txt', 'stays on the pc', at(8));
        save();
        final made = await first('path1');
        expect(made.status, JobStatus.success, reason: made.error);
        expect(task().options.baselineHasTimes, isFalse);
        expect(again(), isFalse);

        // Edited on the PC at 10, fetched by the phone at 11, uploaded again
        // at 12 with its own time of 10: the phone's stale copy looks newer.
        write('phone/doc.txt', 'the stale copy', at(11));
        write('pc/doc.txt', 'the edit of the pc', at(10));
        file('phone/gone.txt').deleteSync();
        update();
        expect(again(), isTrue);
        expect(
          dueTasks(
            [task().copyWith(schedule: _hourly)],
            at(20),
            times: FileTimes.kept,
          ),
          isEmpty,
        );

        // Nothing runs it by itself.
        final refused = await run();
        expect(refused.status, JobStatus.failed);
        expect(refused.error, kNeedsFirstSyncAgain);
        expect(read('pc/doc.txt'), 'the edit of the pc');
        expect(read('phone/doc.txt'), 'the stale copy');

        final job = await first('newer');
        expect(job.status, JobStatus.success, reason: job.error);
        expect(read('pc/doc.txt'), 'the stale copy');
        expect(kept('pc', 'doc.txt'), 'the edit of the pc');
        expect(read('phone/gone.txt'), 'stays on the pc');
        expect(task().options.keptFolders, hasLength(1));
        expect(again(), isFalse);

        // Later runs: edits on both sides, a deletion, a conflict, and the
        // kept folders are left where they are.
        write('phone/a.txt', 'from the phone', at(13));
        write('pc/b.txt', 'from the pc', at(13));
        expect((await run()).status, JobStatus.success);
        expect(read('pc/a.txt'), 'from the phone');
        expect(read('phone/b.txt'), 'from the pc');

        write('phone/b.txt', 'edited on the phone', at(14));
        file('pc/a.txt').deleteSync();
        expect((await run()).status, JobStatus.success);
        expect(read('pc/b.txt'), 'edited on the phone');
        expect(read('phone/a.txt'), isNull);

        write('phone/doc.txt', 'conflict, phone', at(15));
        write('pc/doc.txt', 'conflict, of the pc', at(16));
        final last = await run();
        expect(last.status, JobStatus.success, reason: last.error);
        final texts = [
          for (final f in Directory('${root.path}/phone').listSync())
            if (f is File) f.readAsStringSync(),
        ];
        expect(texts, containsAll(['conflict, phone', 'conflict, of the pc']));
        expect(kept('pc', 'doc.txt'), 'the edit of the pc');
        expect(
          Directory('${root.path}/phone')
              .listSync()
              .whereType<Directory>()
              .where((d) => d.path.contains(kKeptFolder))
              .length,
          lessThanOrEqualTo(1),
        );
      });

      Future<Job> oneWay(
        String from,
        String to, {
        TransferMode mode = TransferMode.copy,
      }) async => ended(
        await c
            .read(transferServiceProvider)
            .transferAdvancedRaw(
              srcFs: from,
              dstFs: to,
              srcLabel: 'From',
              dstLabel: 'To',
              options: TransferOptions(mode: mode),
            ),
      );

      test('a changed file of the same size is copied, both ways', () async {
        final phone = '${root.path}/phone', pc = 'far:${root.path}/pc';
        final up = '$phone/up', down = '$pc/down';
        update();
        write('phone/up/up.txt', 'aaaa', at(8));
        write('pc/down/down.txt', 'bbbb', at(8));
        expect((await oneWay(up, '$pc/up')).status, JobStatus.success);
        expect((await oneWay(down, '$phone/down')).status, JobStatus.success);
        expect(file('phone/down/down.txt').lastModifiedSync(), at(8));
        write('phone/up/up.txt', 'AAAA', at(9));
        write('pc/down/down.txt', 'BBBB', at(9));
        expect((await oneWay(up, '$pc/up')).status, JobStatus.success);
        expect((await oneWay(down, '$phone/down')).status, JobStatus.success);
        expect(read('pc/up/up.txt'), 'AAAA');
        expect(read('phone/down/down.txt'), 'BBBB');
      });

      test('where times are refused, checksums find the change', () async {
        final phone = '${root.path}/phone', pc = 'far:${root.path}/pc';
        write('pc/down.txt', 'bbbb', at(8));
        expect((await oneWay(pc, phone)).status, JobStatus.success);
        write('pc/down.txt', 'BBBB', at(9));
        final job = await oneWay(pc, phone);
        expect(job.status, JobStatus.success, reason: job.error);
        expect(read('phone/down.txt'), 'BBBB');
        expect(job.notice, isNull);
      });

      test('the time of a copy is not written over the right one', () async {
        final phone = '${root.path}/phone', pc = 'far:${root.path}/pc';
        write('pc/down.txt', 'bbbb', at(8));
        // Came down with the old engine: the phone's time is that of the copy.
        write('phone/down.txt', 'bbbb', at(20));
        update();
        expect(
          (await oneWay(phone, pc, mode: TransferMode.sync)).status,
          JobStatus.success,
        );
        expect(file('pc/down.txt').lastModifiedSync(), at(8));
      });

      test('two-way where times are refused compares contents', () async {
        for (final side in ['phone', 'pc']) {
          write('$side/a.txt', 'aaaa', at(8));
          write('$side/b.txt', 'unchanged', at(8));
        }
        save();
        final made = await first('path1');
        expect(made.status, JobStatus.success, reason: made.error);
        expect(task().options.comparesContents, isTrue);
        write('pc/a.txt', 'AAAA', at(9));
        final job = await run();
        expect(job.status, JobStatus.success, reason: job.error);
        expect(read('phone/a.txt'), 'AAAA');
        expect(job.notice, isNull);
      });

      test('a saved "Keep file details" is left out, not failed', () async {
        write('pc/a.txt', 'aaaa', at(8));
        final job = await ended(
          await c
              .read(transferServiceProvider)
              .transferAdvancedRaw(
                srcFs: 'far:${root.path}/pc',
                dstFs: '${root.path}/phone',
                srcLabel: 'From',
                dstLabel: 'To',
                options: const TransferOptions(keepFileDetails: true),
              ),
        );
        expect(job.status, JobStatus.success, reason: job.error);
        expect(job.notice, contains(kNoFileDetails));
        expect(job.rcParams.toString(), isNot(contains('Metadata')));
        expect(read('phone/a.txt'), 'aaaa');
      });

      /// The history is written a little after the job has ended.
      Future<void> recorded(int runs) async {
        final deadline = DateTime.now().add(const Duration(seconds: 30));
        while (task().history.length < runs) {
          if (DateTime.now().isAfter(deadline)) fail('no record of the run');
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      }

      /// A folder that cannot be written to makes a run fail half way.
      void lock(String path, {required bool on}) =>
          Process.runSync('chmod', [on ? '500' : '700', '${root.path}/$path']);

      Future<Job> retry(Job job) async {
        await c.read(transferServiceProvider).retry(job.id);
        return ended(job.id);
      }

      /// A task with a baseline of the old engine, then edits on both sides.
      Future<void> oldTask() async {
        write('pc/doc.txt', 'first', at(8));
        write('pc/sub/held.txt', 'first', at(8));
        save();
        final made = await first('path1');
        expect(made.status, JobStatus.success, reason: made.error);
        write('pc/doc.txt', 'pc, first edit', at(10));
        write('phone/doc.txt', 'phone, first edit', at(11));
        write('pc/sub/held.txt', 'pc, held edit', at(10));
        write('phone/sub/held.txt', 'phone, held edit, longer', at(11));
        update();
      }

      /// Every content of every file below [side].
      List<String> everything(String side) => [
        for (final f in Directory(
          '${root.path}/$side',
        ).listSync(recursive: true))
          if (f is File) f.readAsStringSync(),
      ];

      /// Ends when the job is over in any way.
      Future<Job> over(int id) async {
        final deadline = DateTime.now().add(const Duration(seconds: 60));
        while (DateTime.now().isBefore(deadline)) {
          final job = c.read(jobsControllerProvider.notifier).jobOf(id)!;
          if (job.isFinished) return job;
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
        fail('the job did not end');
      }

      /// A task of the old engine with a file that both sides hold, the phone
      /// with the time of its copy.
      Future<void> oldPair() async {
        write('pc/same.txt', 'the same', at(8));
        save();
        expect((await first('path1')).status, JobStatus.success);
        file('phone/same.txt').setLastModifiedSync(at(20));
        update();
      }

      TransferService service() => c.read(transferServiceProvider);

      test('only the time is set, and nothing is kept for it', () async {
        await oldPair();
        final exact = DateTime(2026, 3, 1, 8, 0, 0, 750);
        file('pc/same.txt').setLastModifiedSync(exact);
        final done = await first('newer');
        expect(done.status, JobStatus.success, reason: done.error);
        expect(
          file('pc/same.txt').lastModifiedSync().difference(exact).inSeconds,
          0,
        );
        expect(
          file('phone/same.txt').lastModifiedSync().difference(exact).inSeconds,
          0,
        );
        expect(kept('phone', 'same.txt'), isNull);
        expect(kept('pc', 'same.txt'), isNull);
        expect((await run()).status, JobStatus.success);
      });

      for (final (moment, hook) in [
        ('after it was listed', true),
        ('before the sync', false),
      ]) {
        test('a file changed $moment loses no version', () async {
          await oldPair();
          Future<void> change() async =>
              write('phone/same.txt', 'changed meanwhile', at(21));
          if (hook) {
            service().trueTimesListed = change;
          } else {
            service().trueTimesSet = change;
          }
          final done = await first('newer');
          expect(done.status, JobStatus.success, reason: done.error);
          expect(read('phone/same.txt'), 'changed meanwhile');
          expect(read('pc/same.txt'), 'changed meanwhile');
          expect(kept('pc', 'same.txt'), 'the same');
        });
      }

      test('other bytes of the same size in the same second count as '
          'changed', () async {
        // The engine refuses a run in which every file has changed.
        write('pc/untouched.txt', 'untouched', at(8));
        await oldPair();
        service().trueTimesListed = () async =>
            write('phone/same.txt', 'THE SAME', at(20));
        final done = await first('newer');
        expect(done.status, JobStatus.success, reason: done.error);
        // The unseen change reached the cloud, and what it replaced is kept.
        expect(read('phone/same.txt'), 'THE SAME');
        expect(read('pc/same.txt'), 'THE SAME');
        expect(kept('pc', 'same.txt'), 'the same');
        // So an edit made in the cloud later is one on top of it.
        write('pc/same.txt', 'an edit in the cloud', DateTime.now());
        final later = await run();
        expect(later.status, JobStatus.success, reason: '${later.error}');
        expect(read('phone/same.txt'), 'an edit in the cloud');
        expect(kept('pc', 'same.txt'), 'the same');
      });

      test('times that are set and not checked count as changed', () async {
        await oldPair();
        service().trueTimesUnchecked = () async {
          expect(file('phone/same.txt').lastModifiedSync(), at(8));
          await c.read(jobsControllerProvider.notifier).stop(newest());
        };
        await c.read(taskRunGateProvider.notifier).tryClaim('t');
        await startBaselineRun(c, task(), resyncMode: 'newer', dryRun: false);
        expect((await over(newest())).status, JobStatus.canceled);
        expect(
          DateTime.now().difference(file('phone/same.txt').lastModifiedSync()),
          lessThan(const Duration(minutes: 1)),
        );
      });

      test('a file written just now keeps its time until the sync', () async {
        await oldPair();
        final just = DateTime.now().subtract(const Duration(minutes: 2));
        file('phone/same.txt').setLastModifiedSync(just);
        service().trueTimesSet = () async => expect(
          file('phone/same.txt').lastModifiedSync().difference(just).inSeconds,
          0,
        );
        final done = await first('newer');
        expect(done.status, JobStatus.success, reason: done.error);
        expect(read('phone/same.txt'), 'the same');
        expect(read('pc/same.txt'), 'the same');
        expect((await run()).status, JobStatus.success);
      });

      for (final (what, linked) in [('file', 'same.txt'), ('folder', 'sub')]) {
        test(
          'a $what swapped for a link keeps the time of its target',
          () async {
            write('pc/sub/same.txt', 'the same', at(8));
            await oldPair();
            file('phone/sub/same.txt').setLastModifiedSync(at(20));
            // Outside the task, alike in size and time.
            final target = linked == 'sub'
                ? 'outside/same.txt'
                : 'outside/target.txt';
            write(target, 'the same', at(20));
            service().trueTimesListed = () async {
              if (linked == 'sub') {
                Directory('${root.path}/phone/sub').deleteSync(recursive: true);
                Link(
                  '${root.path}/phone/sub',
                ).createSync('${root.path}/outside');
              } else {
                file('phone/same.txt').deleteSync();
                Link(
                  '${root.path}/phone/same.txt',
                ).createSync('${root.path}/$target');
              }
            };
            await c.read(taskRunGateProvider.notifier).tryClaim('t');
            await startBaselineRun(
              c,
              task(),
              resyncMode: 'newer',
              dryRun: false,
            );
            DateTime? afterStep;
            service().trueTimesSet = () async =>
                afterStep = file(target).lastModifiedSync();
            await over(newest());
            // Right after the step: the sync that follows is the engine's, and
            // it writes into a folder that is a link like into any other.
            expect(afterStep, at(20));
          },
        );
      }

      test('Stop keeps the task taken until the step is over', () async {
        await oldPair();
        var looked = false;
        service().trueTimesListed = () async {
          final id = newest();
          final jobs = c.read(jobsControllerProvider.notifier);
          await jobs.stop(id);
          expect(jobs.jobOf(id)!.isFinished, isFalse);
          expect(c.read(taskRunGateProvider.notifier).isRunning('t'), isTrue);
          await service().retry(id);
          looked = true;
        };
        await c.read(taskRunGateProvider.notifier).tryClaim('t');
        await startBaselineRun(c, task(), resyncMode: 'newer', dryRun: false);
        final stopped = await over(newest());
        expect(looked, isTrue);
        expect(stopped.status, JobStatus.canceled);
        expect(stopped.error, isNot(contains('Nothing was done')));
        expect(file('phone/same.txt').lastModifiedSync(), at(20));
        expect(c.read(taskRunGateProvider.notifier).isRunning('t'), isFalse);
        expect(again(), isTrue);
        service().trueTimesListed = null;
        expect((await first('newer')).status, JobStatus.success);
      });

      test('Stop ends the engine at work on it', () async {
        await oldPair();
        // Large enough to be some seconds in the hashing.
        for (final side in ['phone', 'pc']) {
          file('$side/large.bin').openSync(mode: FileMode.write)
            ..truncateSync(3 << 30)
            ..closeSync();
        }
        var listed = false;
        service().trueTimesListed = () async => listed = true;
        await c.read(taskRunGateProvider.notifier).tryClaim('t');
        await startBaselineRun(c, task(), resyncMode: 'newer', dryRun: false);
        await Future<void>.delayed(const Duration(milliseconds: 800));
        final jobs = c.read(jobsControllerProvider.notifier);
        await jobs.stop(newest());
        final stopped = await over(newest());
        expect(stopped.status, JobStatus.canceled);
        // The listing did not get through, and the engine works on nothing but
        // the call that asks.
        expect(listed, isFalse);
        expect((await now.rpc('job/list'))['runningIds'], hasLength(1));
        expect(file('phone/same.txt').lastModifiedSync(), at(20));
      });

      test('a killed app leaves the kept folder alone after all', () async {
        await oldTask();
        String? onDisk;
        service().trueTimesListed = () async {
          onDisk = (await SharedPreferences.getInstance()).getString(
            'transfer_tasks',
          );
        };
        expect((await first('newer')).status, JobStatus.success);
        final folder = task().options.keptFolders.single;
        // On the disk before anything was replaced.
        expect(onDisk, contains(folder));
        final replaced = kept('pc', 'doc.txt');
        expect(replaced, isNotNull);

        // Killed there: the next start knows only what was written by then.
        SharedPreferences.setMockInitialValues({'transfer_tasks': onDisk!});
        final restarted = ProviderContainer(
          overrides: [engineControllerProvider.overrideWith(_Ready.new)],
        );
        addTearDown(restarted.dispose);
        addTearDown(() => Future<void>.delayed(const Duration(seconds: 3)));
        c = restarted;
        c.read(_engine.notifier).state = now;
        c.read(fileTimesProvider.notifier).state = FileTimes.kept;
        await c.read(tasksProvider.notifier).ready;
        expect(task().options.keptFolders, [folder]);
        expect(again(), isTrue);
        expect((await first('newer')).status, JobStatus.success);
        expect(read('pc/$folder/doc.txt'), replaced);
        expect(read('phone/$folder/doc.txt'), isNot(replaced));
      });

      test('a folder whose name cannot be saved is not used', () async {
        await oldTask();
        SharedPreferencesStorePlatform.instance = _Full();
        addTearDown(() => SharedPreferences.setMockInitialValues({}));
        final refused = await first('newer');
        expect(refused.status, JobStatus.failed);
        expect(refused.error, contains('could not be saved'));
        expect(read('pc/doc.txt'), 'pc, first edit');
        expect(read('phone/doc.txt'), 'phone, first edit');
      });

      test('an old size-only task is made anew keeping what it '
          'replaces', () async {
        write('pc/doc.txt', 'first', at(8));
        save();
        expect((await first('path1')).status, JobStatus.success);
        expect(comparesSizeOnly(task(), FileTimes.refused), isFalse);
        final old = task();
        c
            .read(tasksProvider.notifier)
            .update(
              old.copyWith(
                options: old.options.copyWith(comparesContents: false),
              ),
            );
        expect(comparesSizeOnly(task(), FileTimes.refused), isTrue);
        expect(comparesSizeOnly(task(), FileTimes.kept), isFalse);
        write('pc/doc.txt', 'of the pc', at(9));
        write('phone/doc.txt', 'of the phone', at(10));
        expect((await first('newer')).status, JobStatus.success);
        expect(kept('pc', 'doc.txt'), 'of the pc');
        expect(comparesSizeOnly(task(), FileTimes.refused), isFalse);
      });

      test('a Retry of a broken first sync keeps every version', () async {
        await oldTask();
        lock('pc/sub', on: true);
        addTearDown(() => lock('pc/sub', on: false));
        final broken = await first('newer');
        expect(broken.status, JobStatus.failed);
        expect(again(), isTrue);
        final one = task().options.keptFolders;
        expect(one, hasLength(1));
        await recorded(2);
        // The row and the history say where the old files are, on both sides.
        for (final side in ['Phone', 'PC']) {
          expect(broken.error, contains('$side/${one.single}'));
          expect(task().history.first.error, contains('$side/${one.single}'));
        }
        expect(kept('pc', 'doc.txt'), 'pc, first edit');

        lock('pc/sub', on: false);
        write('pc/doc.txt', 'pc, second edit', at(12));
        write('phone/doc.txt', 'phone, second edit', at(13));
        final done = await retry(broken);
        expect(done.status, JobStatus.success, reason: done.error);

        await recorded(3);
        final folders = task().options.keptFolders;
        expect(folders, hasLength(2));
        expect(folders.toSet(), hasLength(2));
        expect(done.notice, contains('PC/${folders.last}'));
        expect(task().history.first.ok, isTrue);
        expect(task().history.first.notice, contains(folders.last));
        final pc = everything('pc');
        for (final version in [
          'pc, first edit',
          'pc, second edit',
          'pc, held edit',
        ]) {
          expect(pc, contains(version));
        }
        // The good Retry is the baseline: the task runs, also by schedule.
        expect(task().options.baselineEstablished, isTrue);
        expect(again(), isFalse);
        expect(
          dueTasks(
            [task().copyWith(schedule: _hourly)],
            DateTime(2030),
            times: FileTimes.kept,
          ),
          hasLength(1),
        );
        write('phone/new.txt', 'after', at(14));
        expect((await run()).status, JobStatus.success);
        expect(read('pc/new.txt'), 'after');
      });

      test('a Retry of an ordinary first run records the baseline', () async {
        update();
        write('phone/sub/a.txt', 'aaaa', at(8));
        Directory('${root.path}/pc/sub').createSync();
        save();
        lock('pc/sub', on: true);
        addTearDown(() => lock('pc/sub', on: false));
        final broken = await first('path1');
        expect(broken.status, JobStatus.failed);
        expect(task().options.baselineEstablished, isFalse);
        lock('pc/sub', on: false);
        expect((await retry(broken)).status, JobStatus.success);
        expect(task().options.baselineEstablished, isTrue);
        expect(task().options.baselineHasTimes, isTrue);
      });

      test('a folder of the user with such a name is synced', () async {
        await oldTask();
        write('phone/$kKeptFolder photos/mine.txt', 'mine', at(8));
        expect((await first('newer')).status, JobStatus.success);
        expect(read('pc/$kKeptFolder photos/mine.txt'), 'mine');
        write('pc/$kKeptFolder 2001/other.txt', 'other', at(9));
        expect((await run()).status, JobStatus.success);
        expect(read('phone/$kKeptFolder 2001/other.txt'), 'other');
        // Those of the task stay where they are.
        final name = task().options.keptFolders.single;
        // The phone's copies were newer, so only the PC had something replaced.
        expect(Directory('${root.path}/pc/$name').existsSync(), isTrue);
        expect(Directory('${root.path}/phone/$name').existsSync(), isFalse);
      });

      // Seen on a phone: an unchanged file that had once been copied there.
      test(
        'files that are the same but for their time are left right',
        () async {
          write('pc/same.txt', 'the same', at(8));
          write('pc/sub/same [1] *?.txt', 'the same too', at(8));
          write('pc/doc.txt', 'first', at(8));
          save();
          expect((await first('path1')).status, JobStatus.success);
          // What an older engine left: the time of the copy.
          for (final name in ['same.txt', 'sub/same [1] *?.txt']) {
            file('phone/$name').setLastModifiedSync(at(20));
          }
          write('phone/doc.txt', 'changed on the phone', at(11));
          update();
          final job = await first('newer');
          expect(job.status, JobStatus.success, reason: job.error);
          for (final name in ['same.txt', 'sub/same [1] *?.txt']) {
            expect(file('pc/$name').lastModifiedSync(), at(8), reason: name);
            expect(file('phone/$name').lastModifiedSync(), at(8), reason: name);
          }
          expect(read('pc/doc.txt'), 'changed on the phone');
          expect(kept('pc', 'doc.txt'), 'first');
          expect((await run()).status, JobStatus.success);
        },
      );

      test('a task made after the update is not asked again', () async {
        update();
        write('pc/doc.txt', 'first', at(8));
        save();
        final made = await first('path1');
        expect(made.status, JobStatus.success, reason: made.error);
        expect(task().options.baselineHasTimes, isTrue);
        expect(task().options.keptFolders, isEmpty);
        expect(again(), isFalse);
      });
    },
  );
}

const _hourly = TaskSchedule(kind: ScheduleKind.interval, intervalMinutes: 60);

/// A device with no room to save anything.
class _Full extends InMemorySharedPreferencesStore {
  _Full() : super.empty();

  @override
  Future<bool> setValue(String type, String key, Object value) async => false;
}

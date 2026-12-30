/// A two-way task saved before Android compared times: its first sync again,
/// against the real engine. Opt-in: set AIRCLONE_RCLONE to an rclone 1.76.1
/// executable.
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
        expect(task().options.leavesOutKept, isTrue);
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

      test('a task made after the update is not asked again', () async {
        update();
        write('pc/doc.txt', 'first', at(8));
        save();
        final made = await first('path1');
        expect(made.status, JobStatus.success, reason: made.error);
        expect(task().options.baselineHasTimes, isTrue);
        expect(task().options.leavesOutKept, isFalse);
        expect(again(), isFalse);
      });
    },
  );
}

const _hourly = TaskSchedule(kind: ScheduleKind.interval, intervalMinutes: 60);

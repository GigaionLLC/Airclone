/// `--run-task` on a two-way task that has not had its first run. That run is a
/// resync, which brings deleted files back and lets one side overwrite the
/// other, so it is left to the user. The tests with real files need
/// AIRCLONE_RCLONE set to an rclone executable; they have a config and a cache
/// of their own.
library;

import 'dart:io';

import 'package:airclone/src/headless/headless_runner.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/task_kind.dart';
import 'package:airclone/src/state/task_run_gate.dart';
import 'package:airclone/src/state/tasks_controller.dart';
import 'package:airclone/src/state/transfer_options.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

final _exe = Platform.environment['AIRCLONE_RCLONE'] ?? '';

/// Notes what it is asked, and takes no transfer.
class _Asked implements RcloneClient {
  final methods = <String>[];

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    methods.add(method);
    if (method.startsWith('sync/')) throw RcloneException(method, 'reached');
    return const {};
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Engine extends EngineController {
  _Engine(this._client);
  final RcloneClient _client;
  @override
  EngineUi build() => EngineUi(phase: EnginePhase.ready, client: _client);
  @override
  Future<void> bootstrap() async {}
}

const _twoWay = TransferOptions(mode: TransferMode.bisync);
const _made = TransferOptions(
  mode: TransferMode.bisync,
  baselineEstablished: true,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() => EngineController.unattended = false);

  late Directory disk;
  setUp(() {
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({});
    disk = Directory.systemTemp.createTempSync('airclone-first-run-');
    addTearDown(() => disk.deleteSync(recursive: true));
  });

  TransferTask task(
    TransferOptions options, {
    TaskKind kind = TaskKind.transfer,
  }) => TransferTask(
    id: 't',
    name: 'photos',
    srcFs: '${disk.path}/a',
    srcLabel: 'a',
    dstFs: '${disk.path}/b',
    dstLabel: 'b',
    options: options,
    kind: kind,
  );

  Future<void> save(TransferTask t) async {
    final c = ProviderContainer();
    final tasks = c.read(tasksProvider.notifier);
    await tasks.ready;
    tasks.add(t);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    c.dispose();
  }

  /// The task as the next launch of Airclone reads it.
  Future<TransferTask> saved() async {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    await c.read(tasksProvider.notifier).ready;
    return c.read(tasksProvider).single;
  }

  ProviderContainer app(RcloneClient engine) => ProviderContainer(
    overrides: [
      engineControllerProvider.overrideWith(() => _Engine(engine)),
      taskRunLocksProvider.overrideWithValue(
        TaskRunLocks(baseDir: () async => disk),
      ),
    ],
  );

  Future<HeadlessOutcome> runTask(RcloneClient engine) =>
      runHeadlessInProcess(['--run-task', 't'], testContainer: app(engine));

  group('without an engine', () {
    for (final (what, options) in [
      ('a two-way task', _twoWay),
      ('its dry run', _twoWay.copyWith(dryRun: true)),
    ]) {
      test('$what without a first run is refused and says why', () async {
        await save(task(options));
        final engine = _Asked();
        final out = await runTask(engine);
        expect(out.code, kExitFailed, reason: '${out.diagnostics}');
        expect(engine.methods, isEmpty);
        expect(out.summary, ['[FAIL] photos [t] — $kNeedsFirstRunRefusal']);
        final after = await saved();
        expect(after.history.single.ok, false);
        expect(after.history.single.error, kNeedsFirstRunRefusal);
        expect(after.lastRun, isNull);
        expect(after.options.baselineEstablished, false);
      });
    }

    test(
      'refused again and again, it takes one place in the history',
      () async {
        final old = [
          for (var i = 10; i > 0; i--)
            TaskRunRecord(at: DateTime(2026, 1, i), ok: true, bytes: i),
        ];
        await save(task(_twoWay).copyWith(history: old));
        final times = <DateTime>[];
        for (var i = 0; i < 3; i++) {
          await runTask(_Asked());
          times.add((await saved()).history.first.at);
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
        final history = (await saved()).history;
        expect(history.first.error, kNeedsFirstRunRefusal);
        expect(history.skip(1), old.take(9));
        // The latest time.
        expect(times[2].isAfter(times[0]), true);
      },
    );

    // A task that goes on to be run reaches the engine.
    for (final (what, t) in [
      ('a two-way task with its first run', () => task(_made)),
      ('a one-way task', () => task(const TransferOptions())),
      (
        'a backup, whatever is saved in it,',
        () => task(_twoWay, kind: TaskKind.backup),
      ),
    ]) {
      test('$what is run as before', () async {
        await save(t());
        final engine = _Asked();
        final out = await runTask(engine);
        expect(engine.methods.where((m) => m.startsWith('sync/')), isNotEmpty);
        expect(out.summary.single, contains('reached'));
      });
    }
  });

  group('the real engine', skip: _exe.isEmpty ? 'AIRCLONE_RCLONE' : false, () {
    void put(String path, String text) => File('${disk.path}/$path')
      ..createSync(recursive: true)
      ..writeAsStringSync(text);

    Map<String, String> files(String side) => {
      for (final f in Directory(
        '${disk.path}/$side',
      ).listSync().whereType<File>())
        f.uri.pathSegments.last: f.readAsStringSync(),
    };

    Future<HttpRcloneClient> engine() async {
      final engine = HttpRcloneClient(
        instanceTag: 'firstrun',
        rclonePath: _exe,
        configPath: '${disk.path}/rclone.conf',
        extraArgs: ['--cache-dir', '${disk.path}/cache'],
      );
      await engine.start();
      addTearDown(engine.quit);
      return engine;
    }

    setUp(() {
      put('rclone.conf', '');
      for (final side in ['a', 'b']) {
        put('$side/gone-a', 'kept');
        put('$side/gone-b', 'kept');
        put('$side/edit', 'old');
      }
    });

    /// A file deleted on each side, and one edited in the second.
    void change() {
      File('${disk.path}/a/gone-a').deleteSync();
      File('${disk.path}/b/gone-b').deleteSync();
      put('b/edit', 'newer, from b');
    }

    test('nothing comes back and nothing is overwritten', () async {
      await save(task(_twoWay));
      expect((await runTask(await engine())).code, kExitFailed);
      change();
      final before = (files('a'), files('b'));
      expect((await runTask(await engine())).code, kExitFailed);
      expect(files('a'), before.$1);
      expect(files('b'), before.$2);
      expect((await saved()).history, hasLength(1));
    });

    test('after its first run it works both ways', () async {
      final first = await engine();
      await first.rpc('sync/bisync', {
        'path1': '${disk.path}/a',
        'path2': '${disk.path}/b',
        'resync': true,
      });
      await save(task(_made));
      change();
      final out = await runTask(first);
      expect(out.code, kExitOk, reason: '${out.summary} ${out.diagnostics}');
      expect(files('a'), {'edit': 'newer, from b'});
      expect(files('b'), {'edit': 'newer, from b'});
    });
  });
}

/// The first run of a two-way task makes its baseline. Only that run's own
/// success may mark it made.
library;

import 'dart:async';

import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/state/task_runner.dart';
import 'package:airclone/src/state/tasks_controller.dart';
import 'package:airclone/src/state/transfer_options.dart';
import 'package:airclone/src/state/transfer_service.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// flutter_test's binding also defines `EnginePhase`; hide it so ours wins.
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

class _Rclone implements RcloneClient {
  /// What `job/status` says; null while the job runs.
  bool? success;

  /// What it says once it has been asked to stop.
  bool stoppedAs = false;

  /// The numbers never come while this is set, so the row stays as it is.
  bool holding = false;
  final held = Completer<void>();

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    if (method == 'job/status') {
      return success == null
          ? const {'finished': false}
          : {'finished': true, 'success': success};
    }
    if (method == 'job/stop') success = stoppedAs;
    if (method == 'core/stats') {
      if (holding) await held.future;
      return const {};
    }
    return const {'jobid': 7};
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Engine extends EngineController {
  _Engine(this._client);
  final RcloneClient _client;
  @override
  EngineUi build() => EngineUi(phase: EnginePhase.ready, client: _client);
}

const _task = TransferTask(
  id: 't',
  name: 't',
  srcFs: 'a:',
  srcLabel: 'a',
  dstFs: 'b:',
  dstLabel: 'b',
  options: TransferOptions(mode: TransferMode.bisync),
);

class _Tasks extends TasksController {
  @override
  List<TransferTask> build() => const [_task];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  late _Rclone engine;
  late ProviderContainer app;

  Job row() => app.read(jobsControllerProvider).single;
  bool made() => app.read(tasksProvider).single.options.baselineEstablished;

  Future<void> until(bool Function() so) async {
    while (!so()) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }

  /// Until the row has ended, nothing is left that could correct it, and the
  /// run is in the history: its recorder reads the container until then.
  Future<void> ended() async {
    await until(() => row().isFinished);
    await until(() => app.read(tasksProvider).single.history.isNotEmpty);
    await app.read(jobsControllerProvider.notifier).lookedInto(0);
    await Future<void>.delayed(Duration.zero);
  }

  Future<void> start({bool dryRun = false}) async {
    await startBaselineRun(app, _task, resyncMode: 'path1', dryRun: dryRun);
    await until(() => row().jobid != null);
  }

  Future<void> stop() => app.read(jobsControllerProvider.notifier).stop(0);

  setUp(() {
    engine = _Rclone();
    app = ProviderContainer(
      overrides: [
        engineControllerProvider.overrideWith(() => _Engine(engine)),
        tasksProvider.overrideWith(_Tasks.new),
      ],
    );
    addTearDown(app.dispose);
  });

  test('a run that worked makes it', () async {
    await start();
    expect(made(), false);
    engine.success = true;
    await ended();
    expect((row().status, made()), (JobStatus.success, true));
  });

  test('a Stop that came too late still makes it', () async {
    engine.holding = true;
    await start();
    engine.success = true;
    await stop();
    await ended();
    expect((row().status, made()), (JobStatus.success, true));
  });

  test('a run that failed does not', () async {
    await start();
    engine.success = false;
    await ended();
    expect((row().status, made()), (JobStatus.failed, false));
  });

  test('a dry run does not', () async {
    await start(dryRun: true);
    engine.success = true;
    await ended();
    expect((row().status, made()), (JobStatus.success, false));
  });

  for (final says in [false, true]) {
    test('a run that was stopped does not (the engine then says '
        'success: $says)', () async {
      engine.stoppedAs = says;
      await start();
      await stop();
      await ended();
      expect((row().status, made()), (JobStatus.canceled, false));
      // Nobody watches the row any more.
      await app.read(jobsControllerProvider.notifier).wasDone(0, 1);
      expect((row().status, made()), (JobStatus.success, false));
    });
  }

  test('a Retry that works makes it, also after a Stop', () async {
    await start();
    await stop();
    await ended();
    engine.success = true;
    await app.read(transferServiceProvider).retry(0);
    await ended();
    expect(
      (row().attempts, row().status, made()),
      (2, JobStatus.success, true),
    );
  });

  test('a task with other folders by then is not marked', () async {
    await start();
    app
        .read(tasksProvider.notifier)
        .update(
          const TransferTask(
            id: 't',
            name: 't',
            srcFs: 'c:',
            srcLabel: 'c',
            dstFs: 'b:',
            dstLabel: 'b',
            options: TransferOptions(mode: TransferMode.bisync),
          ),
        );
    engine.success = true;
    await ended();
    expect((row().status, made()), (JobStatus.success, false));
  });
}

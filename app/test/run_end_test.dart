/// A saved task's run is over when its job row is, not when the engine is done:
/// the row follows, and whoever hears of the end reads the row.
library;

import 'dart:async';

import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/state/task_runner.dart';
import 'package:airclone/src/state/tasks_controller.dart';
import 'package:airclone/src/state/transfer_options.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// flutter_test's binding also defines `EnginePhase`; hide it so ours wins.
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

/// Has done the job at once. What it says about the numbers waits for [numbers],
/// and the row ends only after that, so the test says when.
class _Done implements RcloneClient {
  bool success = true;
  final asked = Completer<void>();
  final numbers = Completer<void>();

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    if (method == 'job/status') {
      return {
        'finished': true,
        'success': success,
        if (!success) 'error': 'boom',
      };
    }
    if (method == 'core/stats') {
      if (!asked.isCompleted) asked.complete();
      await numbers.future;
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
  void lose() => state = const EngineUi(phase: EnginePhase.ready);
}

const _task = TransferTask(
  id: 't',
  name: 't',
  srcFs: 'a:',
  srcLabel: 'a',
  dstFs: 'b:',
  dstLabel: 'b',
  options: TransferOptions(),
);

class _Tasks extends TasksController {
  @override
  List<TransferTask> build() => const [_task];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  const twoWay = TransferOptions(
    mode: TransferMode.bisync,
    baselineEstablished: true,
  );
  const dry = TransferOptions(dryRun: true);

  /// Runs the task until the engine is done and the row is not, sees that
  /// nobody has heard of an end, then does [then]. The row must end as [row].
  Future<void> run(
    TransferOptions options,
    JobStatus row, {
    bool success = true,
    FutureOr<void> Function(ProviderContainer c, _Done engine)? then,
    String? error,
  }) async {
    final engine = _Done()..success = success;
    final c = ProviderContainer(
      overrides: [
        engineControllerProvider.overrideWith(() => _Engine(engine)),
        tasksProvider.overrideWith(_Tasks.new),
      ],
    );
    addTearDown(c.dispose);
    var looks = 0;
    T read<T>(ProviderListenable<T> from) {
      if (identical(from, jobsControllerProvider)) looks++;
      return c.read(from);
    }

    List<TaskRunRecord> history() => c.read(tasksProvider).single.history;
    final heard = <JobStatus>[];
    final over = Completer<void>();
    await startClaimedTask(
      read,
      _task,
      options,
      ended: (id) {
        heard.add(c.read(jobsControllerProvider).single.status);
        over.complete();
      },
    );
    await engine.asked.future;
    // Whoever watches the run has looked at it a few times since.
    final seen = looks;
    while (looks < seen + 3 && !over.isCompleted) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(c.read(jobsControllerProvider).single.status, JobStatus.running);
    expect(history(), isEmpty);
    expect(heard, isEmpty);

    if (then == null) {
      engine.numbers.complete();
    } else {
      await then(c, engine);
    }
    await over.future;
    expect(heard, [row]);
    expect(history(), hasLength(1));
    expect(history().single.ok, row == JobStatus.success);
    expect(history().single.error, error);
    if (!engine.numbers.isCompleted) engine.numbers.complete();
  }

  test('two-way: the end is told when the row has it', () async {
    await run(twoWay, JobStatus.success);
  });

  test('dry run: the same', () async {
    await run(dry, JobStatus.success);
  });

  test('a failed run is told as failed', () async {
    await run(twoWay, JobStatus.failed, success: false, error: 'boom');
  });

  test('a stopped run is not told as done', () async {
    await run(
      twoWay,
      JobStatus.canceled,
      success: false,
      then: (c, _) => c.read(jobsControllerProvider.notifier).stop(0),
    );
  });

  test('a run that lost its engine is not told as done', () async {
    await run(
      twoWay,
      JobStatus.failed,
      then: (c, _) =>
          (c.read(engineControllerProvider.notifier) as _Engine).lose(),
      error: 'The engine stopped before this was finished.',
    );
  });
}

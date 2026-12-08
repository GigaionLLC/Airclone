import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/state/transfer_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// flutter_test's binding also defines `EnginePhase`; hide it so ours wins.
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

/// Records dispatched RC calls; stat says "file", the copy returns a jobid.
class _FakeClient implements RcloneClient {
  final calls = <({String method, Map<String, dynamic>? params})>[];

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    calls.add((method: method, params: params));
    if (method == 'operations/stat') {
      return const {
        'item': {'IsDir': false},
      };
    }
    if (method == 'operations/copyfile') return const {'jobid': 42};
    return const {};
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeEngine extends EngineController {
  _FakeEngine(this._client);
  final RcloneClient _client;
  @override
  EngineUi build() => EngineUi(phase: EnginePhase.ready, client: _client);
}

Future<void> _settle() =>
    Future<void>.delayed(const Duration(milliseconds: 10));

const _a = Remote(name: 'a', type: 'local', fs: 'a:');
const _b = Remote(name: 'b', type: 's3', fs: 'b:');

Future<({ProviderContainer c, _FakeClient client, Job job})>
_failedCopy() async {
  final client = _FakeClient();
  final c = ProviderContainer(
    overrides: [
      engineControllerProvider.overrideWith(() => _FakeEngine(client)),
    ],
  );
  await c
      .read(transferServiceProvider)
      .transfer(
        srcRemote: _a,
        srcPath: 'f.txt',
        dstRemote: _b,
        dstPath: 'f.txt',
        type: JobType.copy,
      );
  await _settle();
  final job = c.read(jobsControllerProvider).single;
  // Force it to a failed terminal state (as the poller would on RC failure).
  c
      .read(jobsControllerProvider.notifier)
      .markDone(job.id, JobStatus.failed, error: 'HTTP 403 rate limited');
  return (c: c, client: client, job: job);
}

int _copyCalls(_FakeClient client) =>
    client.calls.where((x) => x.method == 'operations/copyfile').length;

void main() {
  test(
    'retry replays the exact RC call in the SAME row, not a new one',
    () async {
      final (:c, :client, :job) = await _failedCopy();
      addTearDown(c.dispose);
      expect(c.read(jobsControllerProvider).single.canRetry, isTrue);
      final before = _copyCalls(client);

      await c.read(transferServiceProvider).retry(job.id);
      await _settle();

      // Still one row: the failed line was turned back on, not duplicated.
      final after = c.read(jobsControllerProvider);
      expect(after.length, 1);
      final row = after.single;
      expect(row.id, job.id);
      expect(row.status, JobStatus.running);
      expect(row.attempts, 2);
      expect(row.error, isNull);
      expect(row.previousError, 'HTTP 403 rate limited');
      expect(row.jobid, 42);

      // The retry re-dispatched the SAME copyfile call (one more than before).
      expect(_copyCalls(client), before + 1);
      final last = client.calls
          .lastWhere((x) => x.method == 'operations/copyfile')
          .params!;
      expect(last['srcFs'], 'a:');
      expect(last['srcRemote'], 'f.txt');
      expect(last['dstFs'], 'b:');
      expect(last['dstRemote'], 'f.txt');
      // A fresh per-attempt group: rclone accumulates stats per group name, so
      // reusing `airclone/<id>` would start the retry at the old byte count.
      expect(last['_group'], 'airclone/${job.id}/2');
      expect(row.statsGroup, 'airclone/${job.id}/2');
    },
  );

  test('a retry that succeeds leaves no failed row behind', () async {
    final (:c, client: _, :job) = await _failedCopy();
    addTearDown(c.dispose);
    await c.read(transferServiceProvider).retry(job.id);
    await _settle();
    c.read(jobsControllerProvider.notifier).markDone(job.id, JobStatus.success);

    final rows = c.read(jobsControllerProvider);
    expect(rows.where((j) => j.status == JobStatus.failed), isEmpty);
    expect(rows.single.status, JobStatus.success);
    expect(rows.single.wasRetried, isTrue);
  });

  test('a second Retry click while re-running is a no-op', () async {
    final (:c, :client, :job) = await _failedCopy();
    addTearDown(c.dispose);
    final svc = c.read(transferServiceProvider);
    final before = _copyCalls(client);

    await svc.retry(job.id);
    await svc.retry(job.id);
    await _settle();

    expect(_copyCalls(client), before + 1);
    expect(c.read(jobsControllerProvider).single.attempts, 2);
  });

  test('a retry that fails again counts its attempts', () async {
    final (:c, client: _, :job) = await _failedCopy();
    addTearDown(c.dispose);
    final svc = c.read(transferServiceProvider);
    final jobs = c.read(jobsControllerProvider.notifier);

    await svc.retry(job.id);
    await _settle();
    jobs.markDone(job.id, JobStatus.failed, error: 'HTTP 500');
    await svc.retry(job.id);
    await _settle();
    jobs.markDone(job.id, JobStatus.failed, error: 'HTTP 502');

    final row = c.read(jobsControllerProvider).single;
    expect(row.attempts, 3);
    expect(row.error, 'HTTP 502');
    expect(row.previousError, 'HTTP 500');
    expect(row.statsGroup, 'airclone/${job.id}/3');
  });

  test(
    'retry is a no-op for a job that never dispatched (no rcMethod)',
    () async {
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final jobs = c.read(jobsControllerProvider.notifier);
      final j = jobs.add(type: JobType.copy, source: 'x', dest: 'y');
      jobs.markDone(j.id, JobStatus.failed, error: 'Engine not ready');
      expect(c.read(jobsControllerProvider).first.canRetry, isFalse);

      await c.read(transferServiceProvider).retry(j.id);
      await _settle();
      expect(c.read(jobsControllerProvider).length, 1); // no new job created
    },
  );
}

/// A waiting transfer that may not start says why on its own job, never on
/// another job that started at the same moment.
library;

import 'dart:async';

import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/state/transfer_options.dart';
import 'package:airclone/src/state/transfer_service.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// flutter_test's binding also defines `EnginePhase`; hide it so ours wins.
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

const _reason =
    'This place is set to dry run only now, so nothing was started.';

class _FakeClient implements RcloneClient {
  final calls = <String>[];
  final holdUser = Completer<void>();

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    calls.add(method);
    if (method == 'operations/stat') {
      if (params?['remote'] == 'user.txt') await holdUser.future;
      return const {
        'item': {'IsDir': false},
      };
    }
    if (method == 'operations/copyfile') return const {'jobid': 42};
    if (method == 'operations/fsinfo') return const {'Features': {}};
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
    Future<void>.delayed(const Duration(milliseconds: 20));

const _a = Remote(name: 'a', type: 'local', fs: 'a:');
const _b = Remote(name: 'b', type: 's3', fs: 'b:');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'transfer leaves a user job started during its check untouched',
    () async {
      final client = _FakeClient();
      final c = ProviderContainer(
        overrides: [
          engineControllerProvider.overrideWith(() => _FakeEngine(client)),
        ],
      );
      addTearDown(c.dispose);
      final svc = c.read(transferServiceProvider);
      final assistantDone = Completer<Job>();
      final userDone = Completer<Job>();
      int? userJob;

      final assistantJob = await svc.transfer(
        srcRemote: _a,
        srcPath: 'assistant.txt',
        dstRemote: _b,
        dstPath: 'assistant.txt',
        type: JobType.copy,
        finished: assistantDone.complete,
        mayStart: () async {
          // The user starts a transfer while the assistant's one is checked.
          userJob = await svc.transfer(
            srcRemote: _a,
            srcPath: 'user.txt',
            dstRemote: _b,
            dstPath: 'user.txt',
            type: JobType.copy,
            finished: userDone.complete,
          );
          throw const MayNotStart(_reason);
        },
      );
      final assistant = await assistantDone.future.timeout(
        const Duration(seconds: 5),
      );
      expect(assistant.id, assistantJob);
      expect(assistant.status, JobStatus.failed);
      expect(assistant.error, _reason);
      expect(userJob, isNotNull);

      await _settle();
      final jobs = c.read(jobsControllerProvider);
      final user = jobs.firstWhere((j) => j.id == userJob);
      expect(user.status, isNot(JobStatus.failed));
      expect(user.error, isNull);
      expect(userDone.isCompleted, isFalse);
      expect(jobs.where((j) => j.status == JobStatus.failed).map((j) => j.id), [
        assistantJob,
      ]);

      client.holdUser.complete();
      await _settle();
      final after = c
          .read(jobsControllerProvider)
          .firstWhere((j) => j.id == userJob);
      expect(after.status, isNot(JobStatus.failed));
      expect(after.error, isNull);
    },
  );

  test('transferAdvancedRaw uses the reason for its own job too', () async {
    final client = _FakeClient();
    final c = ProviderContainer(
      overrides: [
        engineControllerProvider.overrideWith(() => _FakeEngine(client)),
      ],
    );
    addTearDown(c.dispose);
    final svc = c.read(transferServiceProvider);
    final job = await svc.transferAdvancedRaw(
      srcFs: 'a:',
      dstFs: 'b:',
      srcLabel: 'a',
      dstLabel: 'b',
      options: const TransferOptions(dryRun: true),
      mayStart: () async => throw const MayNotStart(_reason),
    );
    await _settle();
    final row = c.read(jobsControllerProvider).firstWhere((j) => j.id == job);
    expect(row.status, JobStatus.failed);
    expect(row.error, _reason);
  });
}

/// Thousands of files in one paste: the window goes on answering, and every file
/// still gets its own, right result.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/state/transfer_options.dart';
import 'package:airclone/src/state/transfer_service.dart';
import 'package:airclone/src/ui/home_screen.dart';
import 'package:airclone/src/ui/paste_action.dart';
import 'package:airclone_rc/airclone_rc.dart' show RcloneException;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/shell_harness.dart';

const _many = 5000;

/// An engine that takes a millisecond for every answer once it is [slow].
class _Client extends ShellClient {
  bool slow = false;

  /// The file each engine job copies, and the group it reports under.
  final files = <int, String>{};
  final groups = <String, int>{};
  final asked = <int, int>{};
  final stopped = <int>{};
  int statusCalls = 0;
  int mostAsked = 0;

  /// What becomes of a file. Null is an ordinary success.
  bool Function(String file) finished = (_) => true;
  String? Function(String file) error = (_) => null;
  int Function(String file) sends = (_) => 1;
  bool statsFail = false;

  /// Engine jobs it has dropped: it keeps an ended one for a minute only.
  final dropped = <int>{};
  int Function(String fs, String file) size = (_, _) => 1;

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    final p = params ?? const <String, dynamic>{};
    String name(Object? path) => '$path'.split('/').last;
    if (slow) await Future<void>.delayed(const Duration(milliseconds: 1));
    switch (method) {
      case 'operations/stat':
        final f = name(p['remote']);
        return {
          'item': {
            'Name': f,
            'Path': f,
            'IsDir': false,
            'Size': size('${p['fs']}', f),
          },
        };
      case 'operations/copyfile' || 'operations/movefile':
        final id = files.length + 1;
        files[id] = name(p['srcRemote']);
        groups['${p['_group']}'] = id;
        return {'jobid': id};
      case 'job/stop':
        stopped.add(p['jobid'] as int);
        return {};
      case 'job/status':
        final id = p['jobid'] as int;
        if (dropped.contains(id)) {
          throw RcloneException(method, 'job not found', statusCode: 500);
        }
        statusCalls++;
        final now = asked[id] = (asked[id] ?? 0) + 1;
        mostAsked = math.max(mostAsked, now);
        await Future<void>.delayed(const Duration(milliseconds: 1));
        asked[id] = now - 1;
        final f = files[id]!;
        return {
          'finished': finished(f),
          'success': error(f) == null,
          'error': error(f) ?? '',
        };
      case 'core/stats' when groups[p['group']] != null:
        if (statsFail) throw StateError('no stats');
        final f = files[groups[p['group']]]!;
        return {
          'transfers': finished(f) ? sends(f) : 0,
          'bytes': finished(f) ? sends(f) * 10 : 0,
          'totalBytes': 10,
        };
    }
    return super.rpc(method, params);
  }
}

class _App {
  _App(this.t, this.shell, this.client);
  final WidgetTester t;
  final Shell shell;
  final _Client client;

  List<Job> get list => shell.container.read(jobsControllerProvider);
  JobsController get jobs =>
      shell.container.read(jobsControllerProvider.notifier);
  Job named(String file) =>
      list.singleWhere((j) => j.source.endsWith('/$file'));
  int count(JobStatus s) => list.where((j) => j.status == s).length;

  Future<void> paste(int n, {JobType type = JobType.copy}) async {
    final home = t.element(find.byType(HomeScreen)) as ConsumerStatefulElement;
    client.slow = true;
    unawaited(
      transferNamesIntoFolder(
        home,
        home,
        srcRemote: kDrive,
        srcParentPath: 'src',
        names: [for (var i = 0; i < n; i++) 'f$i.txt'],
        destRemote: kBox,
        destPath: 'in',
        type: type,
      ),
    );
    await t.pump(const Duration(milliseconds: 50));
  }

  /// Lets time pass until [done], at most [most].
  Future<void> until(
    bool Function() done, [
    Duration most = const Duration(minutes: 2),
  ]) async {
    const step = Duration(milliseconds: 50);
    for (var at = Duration.zero; at < most && !done(); at += step) {
      await t.pump(step);
    }
    expect(done(), isTrue, reason: 'after $most');
  }
}

const _explorer = {
  'layout_desktop': 'explorer',
  'show_experimental_layouts': true,
};

void _test(
  String name,
  Future<void> Function(_App) body, {
  Map<String, Object> prefs = const {},
}) => testWidgets(name, (t) async {
  final client = _Client();
  final shell = await pumpShell(t, client: client, prefs: prefs);
  await body(_App(t, shell, client));
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 6));
}, variant: shellPlatform);

void main() {
  test('the listeners of a long list are told now and then, and miss '
      'nothing', () async {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final jobs = c.read(jobsControllerProvider.notifier);
    var told = 0;
    final done = <int>[];
    late List<Job> last;
    c.listen(jobsControllerProvider, (prev, next) {
      told++;
      last = next;
      final was = {for (final j in prev!) j.id: j.status};
      done.addAll([
        for (final j in next)
          if (j.status == JobStatus.success && was[j.id] != j.status) j.id,
      ]);
    });
    for (var i = 0; i < _many; i++) {
      final j = jobs.add(type: JobType.copy, source: 'a:$i', dest: 'b:$i');
      expect(c.read(jobsControllerProvider).last.id, j.id);
    }
    for (var i = 0; i < _many; i++) {
      jobs.update(i, bytes: 5, total: 10);
      jobs.markDone(i, JobStatus.success);
      expect(c.read(jobsControllerProvider)[i].status, JobStatus.success);
    }
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(told, lessThan(500));
    expect(last, hasLength(_many));
    expect(done, hasLength(_many));
    expect(done.toSet(), hasLength(_many));
  });

  test('a short list is told about at once', () {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final jobs = c.read(jobsControllerProvider.notifier);
    final told = <JobStatus>[];
    c.listen(jobsControllerProvider, (_, next) => told.add(next.last.status));
    final j = jobs.add(type: JobType.copy, source: 'a:', dest: 'b:');
    jobs.markDone(j.id, JobStatus.failed);
    expect(told, [JobStatus.running, JobStatus.failed]);
  });

  test('what is cleared is gone at once, for who was reading too', () async {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final jobs = c.read(jobsControllerProvider.notifier);
    for (var i = 0; i < 300; i++) {
      jobs.add(type: JobType.copy, source: 'a:$i', dest: 'b:$i');
      if (i.isEven) jobs.markDone(i, JobStatus.success);
    }
    final reading = c.read(jobsControllerProvider);
    jobs.clearFinished();
    expect(reading, hasLength(300));
    expect(c.read(jobsControllerProvider), hasLength(150));
    jobs.remove(1);
    jobs.update(3, bytes: 7);
    expect(c.read(jobsControllerProvider), hasLength(149));
    expect(c.read(jobsControllerProvider).first.bytes, 7);
  });

  for (final (look, prefs) in [
    ('classic', const <String, Object>{}),
    ('explorer', _explorer),
  ]) {
    _test('$look: 5,000 files, each with its own result', prefs: prefs, (
      app,
    ) async {
      app.client
        ..error = ((f) => f == 'f17.txt' ? 'disk full' : null)
        ..sends = ((f) => f == 'f4321.txt' ? 0 : 1);
      await app.paste(_many);
      expect(app.list, hasLength(_many), reason: 'shown at once');
      await app.until(() => app.list.every((j) => j.isFinished));
      expect(app.count(JobStatus.success), _many - 2);
      expect(app.named('f17.txt').error, 'disk full');
      expect(app.named('f4321.txt').error, contains('It was not replaced'));
      expect(app.client.mostAsked, 1, reason: 'no question twice at a time');
      // One a file, and those that are asked too early.
      expect(app.client.statusCalls, lessThan(_many * 1.2));
    });
  }

  _test('they go to the engine a hundred at a time, and Cancel ends all', (
    app,
  ) async {
    app.client.finished = (f) => f == 'f3.txt';
    await app.paste(_many);
    await app.until(() => app.count(JobStatus.success) == 1);
    await app.t.pump(const Duration(seconds: 2));
    expect(app.client.files, hasLength(101));
    expect(app.count(JobStatus.running), 100);

    // A saved task is not one of many, and does not wait for them.
    unawaited(
      app.shell.container
          .read(transferServiceProvider)
          .transferAdvancedRaw(
            srcFs: 'work:x',
            dstFs: 'box:x',
            srcLabel: 'work:x',
            dstLabel: 'box:x',
            options: const TransferOptions(),
          ),
    );
    await app.t.pump(const Duration(milliseconds: 50));
    expect(app.client.sent('sync/copy'), hasLength(1));

    // As the transfers list does it: what waits first.
    final all = [...app.list];
    for (final j in [
      ...all.where((j) => j.isQueued),
      ...all.where((j) => j.isRunning),
    ]) {
      unawaited(app.jobs.stop(j.id));
    }
    await app.t.pump(const Duration(seconds: 2));
    expect(app.count(JobStatus.canceled), _many);
    expect(app.count(JobStatus.success), 1);
    expect(app.client.files, hasLength(101), reason: 'none was started');
    expect(app.client.stopped, containsAll(app.client.files.keys.skip(4)));
  });

  _test('what the engine has dropped is a failure, and holds nobody up', (
    app,
  ) async {
    app.client.finished = (_) => app.client.dropped.isNotEmpty;
    await app.paste(150);
    await app.t.pump(const Duration(seconds: 2));
    expect(app.client.files, hasLength(100));
    app.client.dropped.addAll(app.client.files.keys);
    await app.until(() => app.list.every((j) => j.isFinished));
    expect(app.count(JobStatus.failed), 100);
    expect(app.count(JobStatus.success), 50);
    expect(app.named('f0.txt').error, contains('no longer knows'));
  });

  // The engine keeps the numbers of its last 1000 jobs and says 0 for others.
  for (final type in [JobType.copy, JobType.move]) {
    _test('${type.name}: a file that was left alone is found out without '
        'the numbers too', (app) async {
      var rest = false;
      app.client
        ..finished = ((f) => f != 'f0.txt' || rest)
        ..sends = ((f) => f == 'f0.txt' ? 0 : 1)
        ..size = ((fs, f) => fs == 'box:' ? 2 : 1);
      await app.paste(900, type: type);
      await app.until(() => app.count(JobStatus.success) == 899);
      rest = true;
      await app.until(() => app.list.every((j) => j.isFinished));
      expect(app.named('f0.txt').status, JobStatus.failed);
      expect(app.named('f0.txt').error, contains('It was not replaced'));
    });
  }

  _test('no failure is made up when the numbers are gone', (app) async {
    var rest = false;
    app.client
      ..finished = ((f) => f != 'f0.txt' || rest)
      ..sends = ((f) => f == 'f0.txt' ? 0 : 1);
    await app.paste(900);
    await app.until(() => app.count(JobStatus.success) == 899);
    rest = true;
    await app.until(() => app.list.every((j) => j.isFinished));
    expect(app.named('f0.txt').status, JobStatus.success);
  });

  _test('without any numbers the files say what was left alone', (app) async {
    app.client
      ..statsFail = true
      ..size = ((fs, f) => fs == 'box:' && f == 'f1.txt' ? 2 : 1);
    await app.paste(2);
    await app.until(() => app.list.every((j) => j.isFinished));
    expect(app.named('f0.txt').status, JobStatus.success);
    expect(app.named('f1.txt').error, contains('It was not replaced'));
  });

  _test('nor when they cannot be read at the end', (app) async {
    app.client.finished = (_) => false;
    await app.paste(1);
    await app.t.pump(const Duration(seconds: 2));
    expect(app.list.single.total, 10, reason: 'the numbers were read');
    app.client
      ..statsFail = true
      ..finished = (_) => true;
    await app.until(() => app.list.single.isFinished);
    expect(app.list.single.status, JobStatus.success);
  });
}

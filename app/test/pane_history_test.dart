import 'dart:async';

import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// flutter_test's binding also defines `EnginePhase`; hide it so ours wins.
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/shell_harness.dart';

const _work = Remote(name: 'work', type: 'drive', fs: 'work:');
const _box = Remote(name: 'box', type: 'dropbox', fs: 'box:');

/// Every folder holds "A" and "a.txt". While [hold] is set, answers wait.
class _Client implements RcloneClient {
  final asked = <String>[];
  Completer<void>? hold;

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    if (method != 'operations/list') return const {};
    asked.add('${params?['fs']}${params?['remote']}');
    await hold?.future;
    return {
      'list': [
        {'Name': 'A', 'Path': 'A', 'IsDir': true, 'Size': -1},
        {'Name': 'a.txt', 'Path': 'a.txt', 'IsDir': false, 'Size': 1},
      ],
    };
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

(ProviderContainer, BrowserController, _Client) _setUp() {
  final client = _Client();
  final c = ProviderContainer(
    overrides: [engineControllerProvider.overrideWith(() => _Engine(client))],
  );
  addTearDown(c.dispose);
  return (c, c.read(browserAProvider.notifier), client);
}

/// Where [pane] is, as `remote:path`, or `-` for Home.
String _at(BrowserController pane) {
  final s = pane.shownTab.view;
  return s.remote == null ? '-' : '${s.remote!.fs}${s.path}';
}

List<String> _steps(BrowserController pane) => [
  for (final p in pane.places) p.isHome ? '-' : '${p.remote!.fs}${p.path}',
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('history', () {
    test('open and clear start a new one, as before', () async {
      final (_, pane, _) = _setUp();
      await pane.open(_work, path: 'A/B');
      expect(_steps(pane), ['work:', 'work:A/B']);
      await pane.back();
      expect((_at(pane), pane.canBack), ('work:', false));
      await pane.open(_box);
      expect(_steps(pane), ['box:']);
      pane.clear();
      expect(_steps(pane), ['-']);
      expect(pane.canBack, isFalse);
    });

    test('Home is a step, and Back returns to the folder', () async {
      final (_, pane, client) = _setUp();
      await pane.goTo(_work, 'A');
      pane.goHome();
      pane.goHome();
      expect((_at(pane), pane.state.entries.length), ('-', 0));
      await pane.goTo(_box, 'x ');
      expect(_steps(pane), ['-', 'work:A', '-', 'box:x ']);
      await pane.back();
      expect(_at(pane), '-');
      client.asked.clear();
      await pane.back();
      expect((_at(pane), pane.state.entries.length), ('work:A', 2));
      expect(client.asked, ['work:A']);
      await pane.forward();
      await pane.forward();
      expect(_at(pane), 'box:x ');
    });

    test('a jump lists once, and a new step drops those ahead', () async {
      final (_, pane, client) = _setUp();
      await pane.goTo(_work, '');
      await pane.goTo(_work, 'A');
      await pane.goTo(_work, 'A/B');
      await pane.goTo(_box, '');
      client.asked.clear();
      await pane.goToPlace(1);
      expect(client.asked, ['work:']);
      expect(_at(pane), 'work:');
      await pane.goToPlace(3);
      expect((client.asked.last, pane.placeIndex), ('work:A/B', 3));
      await pane.goToPlace(-1);
      await pane.goToPlace(9);
      expect(client.asked, hasLength(2));
      await pane.goToPlace(2);
      await pane.goTo(_work, 'C');
      expect(_steps(pane), ['-', 'work:', 'work:A', 'work:C']);
    });

    test('up from the top of a remote goes Home', () async {
      final (_, pane, _) = _setUp();
      await pane.goTo(_work, 'A/B');
      await pane.upOrHome();
      expect((_at(pane), pane.place.focused), ('work:A', 'B'));
      await pane.upOrHome();
      await pane.upOrHome();
      expect(_steps(pane), ['-', 'work:A/B', 'work:A', 'work:', '-']);
      await pane.upOrHome();
      expect(pane.places, hasLength(5));
    });

    test('a step keeps its focus and scroll', () async {
      final (_, pane, _) = _setUp();
      await pane.goTo(_work, 'A');
      final visit = pane.place.visit;
      pane.rememberPlace(visit, focused: 'a.txt');
      pane.rememberPlace(visit, scroll: 120);
      await pane.goTo(_work, '');
      // Late news about the folder that was left is kept with that folder.
      pane.rememberPlace(visit, scroll: 130);
      expect((pane.place.focused, pane.place.scroll), ('A', 0));
      await pane.back();
      expect((pane.place.focused, pane.place.scroll), ('a.txt', 130));
    });

    test('leaving a remote drops its late answer', () async {
      final (_, pane, client) = _setUp();
      client.hold = Completer();
      unawaited(pane.goTo(_work, 'A'));
      pane.goHome();
      client.hold!.complete();
      await pumpEventQueue();
      expect((_at(pane), pane.state.entries.length), ('-', 0));
    });
  });

  group('stop', () {
    test('before any rows says so, and can be tried again', () async {
      final (_, pane, client) = _setUp();
      client.hold = Completer();
      unawaited(pane.goTo(_work, 'A'));
      pane.stop();
      expect(pane.state.loading, isFalse);
      expect(pane.state.error, kListingStopped);
      client.hold!.complete();
      await pumpEventQueue();
      expect(pane.state.entries, isEmpty, reason: 'the answer is dropped');
      await pane.refresh();
      expect((pane.state.error, pane.state.entries.length), (null, 2));
    });

    test('keeps the rows on screen', () async {
      final (_, pane, client) = _setUp();
      await pane.goTo(_work, '');
      client.hold = Completer();
      unawaited(pane.refresh());
      pane.stop();
      expect(pane.state.isListing, isFalse);
      expect((pane.state.error, pane.state.entries.length), (null, 2));
      client.hold!.complete();
    });

    test('reaches the folders open in the tree', () async {
      final (_, pane, client) = _setUp();
      await pane.goTo(_work, '');
      pane.setViewMode(ViewMode.tree);
      client.hold = Completer();
      unawaited(pane.expandNode('A'));
      expect(pane.state.isListing, isTrue);
      pane.stop();
      client.hold!.complete();
      await pumpEventQueue();
      expect(pane.state.isListing, isFalse);
      expect(pane.state.tree.errors, {'A': kListingStopped});
      expect(pane.state.error, isNull);
      await pane.reloadTreeFolder('A');
      expect(pane.state.tree.children['A'], hasLength(2));
    });
  });

  group('transfers finishing', () {
    /// As the window does on every change of the jobs.
    void window(ProviderContainer c) => c.listen(jobsControllerProvider, (
      was,
      now,
    ) {
      final before = {for (final j in was ?? const <Job>[]) j.id: j.status};
      if (now.any(
        (j) =>
            j.status == JobStatus.success && before[j.id] != JobStatus.success,
      )) {
        c.read(browserAProvider.notifier).refresh();
        c.read(browserBProvider.notifier).refresh();
      }
    });

    testWidgets('many at once list each folder once a second', (t) async {
      final (c, a, client) = _setUp();
      window(c);
      final b = c.read(browserBProvider.notifier);
      await a.goTo(_work, '');
      await b.goTo(_box, '');
      client.asked.clear();
      final jobs = c.read(jobsControllerProvider.notifier);
      void finish() => jobs.markDone(
        jobs.add(type: JobType.copy, source: 's', dest: 'd').id,
        JobStatus.success,
      );
      int listed(String folder) =>
          client.asked.where((f) => f == folder).length;

      // 2.5 seconds with a job finishing every 50 ms.
      for (var i = 0; i < 50; i++) {
        finish();
        await t.pump(const Duration(milliseconds: 50));
      }
      expect((listed('work:'), listed('box:')), (3, 3));
      await t.pump(const Duration(seconds: 1));
      expect((listed('work:'), listed('box:')), (4, 4), reason: 'a last one');
      await t.pump(const Duration(seconds: 5));
      expect(client.asked, hasLength(8), reason: 'and then quiet');

      // One by itself is shown at once, and so is a refresh by hand.
      finish();
      await t.pump();
      expect(listed('work:'), 5);
      await a.refresh();
      await a.refresh();
      expect(listed('work:'), 7);
      c.dispose();
    });

    testWidgets('the real window holds back the same way', (t) async {
      final shell = await pumpShell(t, dual: true);
      final jobs = shell.container.read(jobsControllerProvider.notifier);
      int listed() => shell.client.sent('operations/list').length;
      final before = listed();
      for (var i = 0; i < 20; i++) {
        final job = jobs.add(type: JobType.copy, source: 's', dest: 'd');
        jobs.markDone(job.id, JobStatus.success);
        await t.pump(const Duration(milliseconds: 10));
      }
      expect(listed() - before, 2, reason: 'one for each pane');
      await t.pump(const Duration(seconds: 1));
      await t.pump(const Duration(seconds: 3));
      expect(listed() - before, 4, reason: 'and a last one');
    }, variant: shellPlatform);

    testWidgets('one that failed or was stopped is shown as well', (t) async {
      final shell = await pumpShell(t);
      final jobs = shell.container.read(jobsControllerProvider.notifier);
      int listed() => shell.client.sent('operations/list').length;
      for (final end in [JobStatus.failed, JobStatus.canceled]) {
        final before = listed();
        final job = jobs.add(type: JobType.move, source: 's', dest: 'd');
        jobs.markDone(job.id, end);
        await t.pump(const Duration(milliseconds: 10));
        expect(listed(), greaterThan(before), reason: '$end');
        await t.pump(const Duration(seconds: 3));
      }
      // And held back like the others.
      final before = listed();
      for (var i = 0; i < 20; i++) {
        final job = jobs.add(type: JobType.move, source: 's', dest: 'd');
        jobs.markDone(job.id, JobStatus.failed);
        await t.pump(const Duration(milliseconds: 10));
      }
      expect(listed() - before, lessThan(3));
      await t.pump(const Duration(seconds: 3));
    }, variant: shellPlatform);

    testWidgets('a folder opened meanwhile is not listed again', (t) async {
      final (c, pane, client) = _setUp();
      window(c);
      await pane.goTo(_work, '');
      final jobs = c.read(jobsControllerProvider.notifier);
      for (var i = 0; i < 3; i++) {
        final job = jobs.add(type: JobType.copy, source: 's', dest: 'd');
        jobs.markDone(job.id, JobStatus.success);
      }
      await pane.goTo(_work, 'A');
      client.asked.clear();
      await t.pump(const Duration(seconds: 3));
      expect(client.asked, isEmpty);
      c.dispose();
    });
  });
}

/// The number of free bytes is asked again when it may have changed, and a
/// remote is not asked more often than it takes well.
library;

import 'dart:async';

import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/remote_about.dart';
import 'package:airclone/src/state/remotes_provider.dart';
import 'package:airclone/src/state/windows_disks.dart';
import 'package:airclone/src/ui/folder_tools.dart';
import 'package:airclone/src/ui/layout_kit/storage.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// flutter_test's binding also defines `EnginePhase`; hide it so ours wins.
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

const _disk = Remote(
  name: 'Disk (C:)',
  type: 'local',
  fs: 'C:/',
  isLocal: true,
);
const _stick = Remote(
  name: 'Disk (E:)',
  type: 'local',
  fs: 'E:/',
  isLocal: true,
);
const _work = Remote(name: 'work', type: 'drive', fs: 'work:');
const _box = Remote(name: 'box', type: 'dropbox', fs: 'box:');

class _Client implements RcloneClient {
  final asked = <String>[];
  int free = 100;
  Object? failure;
  Completer<void>? hold;
  Duration? takes;

  int count(Remote r) => asked.where((fs) => fs == r.fs).length;

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    if (method == 'operations/list') return const {'list': <Object>[]};
    if (method != 'operations/about') return const {};
    asked.add('${params!['fs']}');
    final answer = {'total': 1000, 'free': free};
    if (hold case final wait?) await wait.future;
    if (takes case final time?) await Future<void>.delayed(time);
    if (failure case final e?) throw e;
    return answer;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Engine extends EngineController {
  _Engine(this._client);
  final RcloneClient _client;
  @override
  EngineUi build() => EngineUi(phase: EnginePhase.ready, client: _client);

  void restart(RcloneClient client) =>
      state = EngineUi(phase: EnginePhase.ready, client: client);

  void starting() => state = const EngineUi(phase: EnginePhase.starting);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  void spaceTest(
    String name,
    Future<void> Function(WidgetTester t, _Client engine, ProviderContainer c)
    body,
  ) => testWidgets(name, (t) async {
    final engine = _Client();
    final start = DateTime(2026, 5);
    final clock = t.binding.clock;
    final from = clock.now();
    final c = ProviderContainer(
      overrides: [
        engineControllerProvider.overrideWith(() => _Engine(engine)),
        storageClockProvider.overrideWithValue(
          () => start.add(clock.now().difference(from)),
        ),
        diskBitsProvider.overrideWithValue(() => null),
        diskStatProvider.overrideWithValue((_) async => false),
      ],
    );
    await body(t, engine, c);
    c.dispose();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pump(const Duration(minutes: 2));
  });

  /// Puts [remote] on screen; every value it had is in the list.
  List<AsyncValue<RemoteAbout?>> show(ProviderContainer c, Remote remote) {
    final seen = <AsyncValue<RemoteAbout?>>[];
    c.listen(
      placeStorageProvider(remote),
      (_, now) => seen.add(now),
      fireImmediately: true,
    );
    return seen;
  }

  int? free(ProviderContainer c, Remote remote) =>
      c.read(placeStorageProvider(remote)).valueOrNull?.free;

  Job job(JobType type, String from, String to) =>
      Job(id: 1, type: type, source: from, dest: to, status: JobStatus.success);

  for (final (remote, age) in [
    (_disk, const Duration(minutes: 1)),
    (_work, const Duration(minutes: 5)),
  ]) {
    spaceTest('an old number is asked again: ${remote.name}', (
      t,
      engine,
      c,
    ) async {
      final seen = show(c, remote);
      await t.pump();
      expect(free(c, remote), 100);
      engine.free = 60;
      await t.pump(age - const Duration(seconds: 1));
      expect(engine.count(remote), 1);
      await t.pump(const Duration(seconds: 1));
      await t.pump();
      expect(free(c, remote), 60);
      expect(
        seen.skip(1).every((v) => v is AsyncData),
        isTrue,
        reason: 'the old number stays until the new one is there',
      );
    });
  }

  spaceTest('a failure is tried again, more and more seldom', (
    t,
    engine,
    c,
  ) async {
    engine.failure = RcloneException('operations/about', 'no such host');
    show(c, _work);
    await t.pump();
    expect(c.read(placeStorageProvider(_work)), isA<AsyncData<RemoteAbout?>>());
    expect(free(c, _work), isNull);
    // In one hour: after ½, 1, 2, 4, 8 minutes, and then every 10.
    for (var i = 0; i < 360; i++) {
      await t.pump(const Duration(seconds: 10));
    }
    expect(engine.count(_work), inInclusiveRange(8, 11));
    engine.failure = null;
    await t.pump(const Duration(minutes: 10));
    await t.pump();
    expect(free(c, _work), 100);
  });

  // Every question is a sign-in, and some servers lock out who fails too often.
  for (final said in [
    'couldn\'t get about: 401 Unauthorized',
    'ssh: unable to authenticate, attempted methods [none password]',
  ]) {
    spaceTest('a refused sign-in is not tried again by itself: $said', (
      t,
      engine,
      c,
    ) async {
      engine.failure = RcloneException('operations/about', said);
      show(c, _work);
      await t.pump();
      for (var i = 0; i < 144; i++) {
        await t.pump(const Duration(minutes: 10));
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      }
      final book = c.read(storageBookProvider.notifier);
      book.jobsEnded([job(JobType.copy, 'box:Trip', 'work:Trip')]);
      await t.pump(const Duration(hours: 1));
      expect(engine.count(_work), 1);

      // The user asks: once.
      book.changed(_work);
      await t.pump(const Duration(hours: 1));
      expect(engine.count(_work), 2);

      // The remote was edited, or signed in to again.
      engine.failure = null;
      c.invalidate(remotesProvider);
      for (var i = 0; i < 5; i++) {
        await t.pump(const Duration(milliseconds: 10));
      }
      expect(free(c, _work), 100);
      expect(engine.count(_work), 3);
    });
  }

  spaceTest('another engine is asked after a refused sign-in', (
    t,
    engine,
    c,
  ) async {
    engine.failure = RcloneException('operations/about', '401 Unauthorized');
    show(c, _work);
    await t.pump();
    final other = _Client()..free = 60;
    (c.read(engineControllerProvider.notifier) as _Engine).restart(other);
    await t.pump();
    await t.pump();
    expect(free(c, _work), 60);
  });

  for (final ms in [1, 5, 10, 30]) {
    spaceTest('all are asked when the engine starts, $ms ms each', (
      t,
      engine,
      c,
    ) async {
      final control = c.read(engineControllerProvider.notifier) as _Engine;
      engine.takes = Duration(milliseconds: ms);
      final places = [
        for (final l in ['C', 'D', 'E', 'F'])
          Remote(name: 'Disk ($l:)', type: 'local', fs: '$l:/', isLocal: true),
      ];
      control.starting();
      await t.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: Consumer(
            builder: (_, ref, _) {
              for (final p in places) {
                ref.watch(placeStorageProvider(p));
              }
              return const SizedBox();
            },
          ),
        ),
      );
      control.restart(engine);
      for (var i = 0; i < 60; i++) {
        await t.pump(const Duration(milliseconds: 16));
      }
      expect([for (final p in places) free(c, p)], everyElement(100));
      control.starting();
      control.restart(engine..free = 60);
      for (var i = 0; i < 60; i++) {
        await t.pump(const Duration(milliseconds: 16));
      }
      expect([for (final p in places) free(c, p)], everyElement(60));
      await t.pumpWidget(const SizedBox());
    });
  }

  spaceTest('a failure does not take the number away', (t, engine, c) async {
    show(c, _work);
    await t.pump();
    engine.failure = RcloneException('operations/about', 'no such host');
    await t.pump(const Duration(minutes: 5));
    await t.pump();
    expect(engine.count(_work), 2);
    expect(free(c, _work), 100);
  });

  spaceTest('who cannot say is asked once', (t, engine, c) async {
    engine.failure = RcloneException(
      'operations/about',
      "box root '' doesn't support about",
    );
    show(c, _box);
    await t.pump();
    c.read(storageBookProvider.notifier).changed();
    await t.pump(const Duration(hours: 1));
    expect(engine.count(_box), 1);
  });

  spaceTest('a transfer counts where it wrote, not where it read', (
    t,
    engine,
    c,
  ) async {
    for (final r in [_disk, _work, _box]) {
      show(c, r);
    }
    await t.pump();
    await t.pump(const Duration(seconds: 40));
    engine.free = 60;
    final book = c.read(storageBookProvider.notifier);
    book.jobsEnded([job(JobType.copy, 'box:Trip', 'work:Trip')]);
    await t.pump();
    await t.pump();
    expect(free(c, _work), 60);
    expect(engine.count(_box), 1);
    book.jobsEnded([job(JobType.move, 'box:Trip', 'work:Trip')]);
    await t.pump();
    await t.pump();
    expect(free(c, _box), 60);
    // Its last answer is a moment old, so the next one waits, but it comes.
    expect(engine.count(_work), 2);
    await t.pump(const Duration(seconds: 30));
    expect(engine.count(_work), 3);
  });

  spaceTest('many changes are few questions to a cloud', (t, engine, c) async {
    show(c, _work);
    await t.pump();
    final book = c.read(storageBookProvider.notifier);
    for (var i = 0; i < 300; i++) {
      book.changed(_work);
      await t.pump(const Duration(seconds: 1));
    }
    expect(engine.count(_work), inInclusiveRange(9, 11));
  });

  spaceTest('a change while the question is out is asked after it', (
    t,
    engine,
    c,
  ) async {
    show(c, _disk);
    await t.pump();
    await t.pump(const Duration(seconds: 5));
    final hold = engine.hold = Completer();
    final book = c.read(storageBookProvider.notifier);
    book.changed(_disk);
    await t.pump();
    expect(engine.count(_disk), 2);
    engine.free = 60;
    book.changed(_disk);
    await t.pump(const Duration(seconds: 5));
    expect(engine.count(_disk), 2, reason: 'one question at a time');
    engine.hold = null;
    hold.complete();
    await t.pump();
    expect(free(c, _disk), 100);
    await t.pump(const Duration(seconds: 2));
    await t.pump();
    expect(free(c, _disk), 60);
  });

  spaceTest('a refresh and a delete in a tab ask again there', (
    t,
    engine,
    c,
  ) async {
    c.listen(browserAProvider, (_, _) {});
    final pane = c.read(browserAProvider.notifier);
    show(c, _disk);
    show(c, _stick);
    show(c, _work);
    await t.pump();
    await pane.open(_disk);
    await t.pump(const Duration(seconds: 5));
    engine.free = 60;
    await pane.refresh();
    await t.pump();
    await t.pump();
    expect(free(c, _disk), 60);
    expect(engine.count(_stick), 1);
    expect(engine.count(_work), 1);
    engine.free = 80;
    await t.pump(const Duration(seconds: 5));
    // What a delete and a rename end with.
    await pane.reloadFolders(['']);
    await t.pump();
    await t.pump();
    expect(free(c, _disk), 80);
  });

  spaceTest('emptying the trash asks again there', (t, engine, c) async {
    show(c, _work);
    show(c, _box);
    await t.pump();
    await t.pump(const Duration(seconds: 40));
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () => confirmEmptyTrash(context, ref, 0, of: _work),
                child: const Text('trash'),
              ),
            ),
          ),
        ),
      ),
    );
    engine.free = 160;
    await t.tap(find.text('trash'));
    await t.pumpAndSettle();
    await t.tap(find.text('Empty'));
    await t.pumpAndSettle();
    expect(find.text('Trash emptied.'), findsOneWidget);
    expect(free(c, _work), 160);
    expect(engine.count(_box), 1);
    await t.pumpWidget(const SizedBox());
  });

  spaceTest('nobody is asked about what is not on screen', (
    t,
    engine,
    c,
  ) async {
    final shown = c.listen(placeStorageProvider(_work), (_, _) {});
    await t.pump();
    shown.close();
    await t.pump(const Duration(hours: 1));
    expect(engine.count(_work), 1);
    // Back on screen: the number it had, at once, and then the new one.
    engine.free = 60;
    final seen = show(c, _work);
    expect(seen.single.valueOrNull?.free, 100);
    await t.pump();
    await t.pump();
    expect(free(c, _work), 60);
    expect(seen.whereType<AsyncLoading<RemoteAbout?>>(), isEmpty);
  });

  spaceTest('a hidden window asks nothing, and catches up', (
    t,
    engine,
    c,
  ) async {
    show(c, _disk);
    await t.pump();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await t.pump(const Duration(hours: 1));
    expect(engine.count(_disk), 1);
    engine.free = 60;
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pump();
    await t.pump();
    expect(free(c, _disk), 60);
  });

  spaceTest('another engine is asked, also when the last one never answered', (
    t,
    engine,
    c,
  ) async {
    engine.hold = Completer();
    show(c, _disk);
    await t.pump();
    final other = _Client()..free = 60;
    (c.read(engineControllerProvider.notifier) as _Engine).restart(other);
    await t.pump(const Duration(minutes: 2));
    await t.pump();
    expect(free(c, _disk), 60);
    engine.hold!.complete();
    await t.pump();
    expect(free(c, _disk), 60, reason: 'that answer is too late');
  });
}

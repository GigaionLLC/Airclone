/// Quitting the whole app while work is going on: what it asks, and that it
/// asks once. Drives the real [AircloneApp] through the same exit request the
/// desktop runners send.
library;

import 'dart:ui' show AppExitResponse;

import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/state/close_to_tray.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/state/remotes_provider.dart';
import 'package:airclone/src/ui/app.dart';
import 'package:airclone/src/update/update_controller.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// flutter_test's binding also defines `EnginePhase`; hide it so ours wins.
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

class _Client implements RcloneClient {
  List<String> mounts = const [];
  int quits = 0;

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    if (method == 'mount/listmounts') return {'mountPoints': mounts};
    return {};
  }

  @override
  Future<void> quit() async => quits++;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeEngine extends EngineController {
  _FakeEngine(this._client);
  final _Client _client;
  @override
  EngineUi build() => EngineUi(phase: EnginePhase.ready, client: _client);
}

class _Jobs extends JobsController {
  _Jobs(this._jobs);
  final List<Job> _jobs;
  @override
  List<Job> build() => _jobs;
}

class _Tray extends TrayAvailable {
  @override
  bool build() => true;
}

class _Updating extends UpdateJobController {
  @override
  UpdateJob build() => const UpdateAwaitingExit();
}

Job _job(int id, JobStatus status) => Job(
  id: id,
  type: JobType.copy,
  source: 'one:a$id',
  dest: 'two:a$id',
  status: status,
);

const _windowChannel = MethodChannel('airclone/window');

void main() {
  late _Client client;

  late bool sessionEnding;
  late List<String> windowCalls;

  setUp(() {
    client = _Client();
    sessionEnding = false;
    windowCalls = [];
  });

  Future<void> start(
    WidgetTester tester, {
    List<Job> jobs = const [],
    bool tray = false,
    Map<String, Object> prefs = const {},
    List<Override> extra = const [],
  }) async {
    SharedPreferences.setMockInitialValues(prefs);
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(_windowChannel, (call) async {
      windowCalls.add(call.method);
      return call.method == 'sessionEnding' ? sessionEnding : null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(_windowChannel, null));
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          engineControllerProvider.overrideWith(() => _FakeEngine(client)),
          remotesProvider.overrideWith((ref) => const []),
          jobsControllerProvider.overrideWith(() => _Jobs(jobs)),
          if (tray) trayAvailableProvider.overrideWith(_Tray.new),
          ...extra,
        ],
        child: const AircloneApp(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
  }

  /// Asks to close, as the runner does. The answer lands in the returned list.
  Future<List<AppExitResponse>> close(WidgetTester tester) async {
    final got = <AppExitResponse>[];
    tester.binding.handleRequestAppExit().then(got.add);
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    return got;
  }

  Future<void> answer(WidgetTester tester, String button) async {
    await tester.tap(find.text(button));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  /// Ends the app inside the test, so its timers do not outlive it.
  Future<void> stop(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 10));
  }

  testWidgets('nothing going on: closes without a question', (tester) async {
    await start(tester, jobs: [_job(1, JobStatus.success)]);
    final got = await close(tester);
    expect(find.byType(AlertDialog), findsNothing);
    expect(got, [AppExitResponse.exit]);
    expect(client.quits, 1);
    await stop(tester);
  });

  testWidgets('running transfers: says how many, and can be kept', (
    tester,
  ) async {
    await start(
      tester,
      jobs: [
        _job(1, JobStatus.running),
        _job(2, JobStatus.running),
        _job(3, JobStatus.queued),
      ],
    );
    final got = await close(tester);
    expect(
      find.textContaining('2 transfers are running and 1 is waiting.'),
      findsOneWidget,
    );
    await answer(tester, 'Keep running');
    expect(got, [AppExitResponse.cancel]);
    expect(client.quits, 0);

    // Changing your mind asks again, and quitting then goes through.
    final second = await close(tester);
    await answer(tester, 'Quit anyway');
    expect(find.byType(AlertDialog), findsNothing);
    expect(second, [AppExitResponse.exit]);
    expect(client.quits, 1);
    await stop(tester);
  });

  testWidgets('Enter is the safe answer', (tester) async {
    await start(tester, jobs: [_job(1, JobStatus.running)]);
    final got = await close(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump(const Duration(milliseconds: 500));
    expect(got, [AppExitResponse.cancel]);
    await stop(tester);
  });

  testWidgets('transfers and a mounted drive are one question', (tester) async {
    client.mounts = ['X:'];
    await start(tester, jobs: [_job(1, JobStatus.running)]);
    final got = await close(tester);
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.textContaining('1 transfer is running.'), findsOneWidget);
    expect(find.textContaining('X: is mounted'), findsOneWidget);
    await answer(tester, 'Quit anyway');
    expect(find.byType(AlertDialog), findsNothing);
    expect(got, [AppExitResponse.exit]);
    await stop(tester);
  });

  testWidgets('only a mounted drive: the mounts question, as before', (
    tester,
  ) async {
    client.mounts = ['X:'];
    await start(tester);
    final got = await close(tester);
    expect(find.text('Disconnect X:?'), findsOneWidget);
    await answer(tester, 'Disconnect and close');
    expect(got, [AppExitResponse.exit]);
    await stop(tester);
  });

  testWidgets('the close-to-tray question is the only one', (tester) async {
    client.mounts = ['X:'];
    await start(tester, tray: true, jobs: [_job(1, JobStatus.running)]);
    final got = await close(tester);
    expect(find.text('Keep Airclone running in the tray?'), findsOneWidget);
    expect(find.textContaining('1 transfer is running.'), findsOneWidget);
    // Quitting from here disconnects the drive, so it is named here.
    expect(find.textContaining('X: is mounted'), findsOneWidget);
    // It can cut off a file as well.
    expect(
      find.textContaining('left at the destination unfinished'),
      findsOneWidget,
    );
    await answer(tester, 'Quit Airclone');
    expect(find.byType(AlertDialog), findsNothing);
    expect(got, [AppExitResponse.exit]);
    await stop(tester);
  });

  testWidgets('close-to-tray hides without asking', (tester) async {
    await start(
      tester,
      tray: true,
      prefs: {CloseToTray.prefsKey: true},
      jobs: [_job(1, JobStatus.running)],
    );
    final got = await close(tester);
    expect(find.byType(AlertDialog), findsNothing);
    expect(got, [AppExitResponse.cancel]);
    expect(windowCalls, contains('hide'));
    expect(client.quits, 0);
    await stop(tester);
  });

  testWidgets('a waiting installer is not held up', (tester) async {
    await start(
      tester,
      jobs: [_job(1, JobStatus.running)],
      extra: [updateJobProvider.overrideWith(_Updating.new)],
    );
    final got = await close(tester);
    expect(find.byType(AlertDialog), findsNothing);
    expect(got, [AppExitResponse.exit]);
    await stop(tester);
  });

  for (final saved in [null, true]) {
    testWidgets('logging off skips the tray (saved choice: $saved)', (
      tester,
    ) async {
      sessionEnding = true;
      await start(
        tester,
        tray: true,
        prefs: {CloseToTray.prefsKey: ?saved},
        jobs: [_job(1, JobStatus.running)],
      );
      final got = await close(tester);
      expect(find.byType(AlertDialog), findsNothing);
      expect(windowCalls, isNot(contains('hide')));
      expect(got, [AppExitResponse.exit]);
      await stop(tester);
    });
  }

  testWidgets('logging off is not held up', (tester) async {
    sessionEnding = true;
    await start(tester, jobs: [_job(1, JobStatus.running)]);
    final got = await close(tester);
    expect(find.byType(AlertDialog), findsNothing);
    expect(got, [AppExitResponse.exit]);
    await stop(tester);
  });
}

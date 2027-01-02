import 'dart:io' show ProcessResult;

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/advanced_mode.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/scheduler_controller.dart';
import 'package:airclone/src/state/sync_source.dart';
import 'package:airclone/src/state/task_run_gate.dart';
import 'package:airclone/src/state/tasks_controller.dart';
import 'package:airclone/src/state/transfer_options.dart';
import 'package:airclone/src/state/windows_task_scheduler.dart';
import 'package:airclone/src/ui/commands/file_actions.dart';
import 'package:airclone/src/ui/sync_here_action.dart';
import 'package:airclone/src/ui/tasks_panel.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// flutter_test's binding also defines `EnginePhase`; hide it so ours wins.
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

/// On an engine before 1.76.1 a two-way run started by hand says so before
/// any first sync is confirmed, and can still be tried dry.
const _old = 'v1.73.5';
const _words =
    'Not run: two-way sync is off with rclone v1.73.5. It runs again by '
    'itself once you are back on rclone 1.76.1.';

class _Client implements RcloneClient {
  _Client(this.version);
  final String version;

  /// Every two-way call that reached the engine.
  final bisyncs = <Map<String, dynamic>>[];

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    if (method == 'sync/bisync') bisyncs.add(params!);
    return switch (method) {
      'core/version' => {'version': version},
      'sync/bisync' => {'jobid': 1},
      'job/status' => {'finished': true, 'success': true, 'error': ''},
      'operations/list' => {
        'list': [
          {'Name': 'a.txt', 'Path': 'a.txt', 'IsDir': false, 'Size': 1},
        ],
      },
      _ => <String, dynamic>{},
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

class _Advanced extends AdvancedMode {
  @override
  bool build() => true;
}

/// The run claim without its lock files: real file work never ends in a test.
class _Locks extends TaskRunLocks {
  @override
  Future<bool> tryAcquire(String taskId) async => true;
  @override
  Future<void> release(String taskId) async {}
}

class _NoTimerScheduler extends SchedulerController {
  @override
  SchedulerStatus build() => const SchedulerStatus();
}

class _Tasks extends TasksController {
  _Tasks(this.established);
  final bool established;
  @override
  List<TransferTask> build() => [
    TransferTask(
      id: '1',
      name: 'Both ways',
      srcFs: 'one:',
      srcLabel: 'one:',
      dstFs: 'two:',
      dstLabel: 'two:',
      options: TransferOptions(
        mode: TransferMode.bisync,
        baselineEstablished: established,
      ),
    ),
  ];
}

const _one = Remote(name: 'one', type: 'drive', fs: 'one:');
const _two = Remote(name: 'two', type: 'drive', fs: 'two:');

/// A button that does [press], over an engine of [version].
Future<(_Client, ProviderContainer)> _app(
  WidgetTester tester,
  void Function(BuildContext, WidgetRef) press, {
  String version = _old,
  bool established = false,
}) async {
  tester.view
    ..physicalSize = const Size(1400, 1200)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final client = _Client(version);
  final box = ProviderContainer(
    overrides: [
      engineControllerProvider.overrideWith(() => _Engine(client)),
      advancedModeProvider.overrideWith(_Advanced.new),
      taskRunLocksProvider.overrideWithValue(_Locks()),
      schedulerProvider.overrideWith(_NoTimerScheduler.new),
      tasksProvider.overrideWith(() => _Tasks(established)),
      windowsTaskSchedulerProvider.overrideWithValue(
        WindowsTaskScheduler(
          runner: (_, _) async => ProcessResult(0, 1, '', ''),
        ),
      ),
    ],
  );
  addTearDown(box.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: box,
      child: MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () => press(context, ref),
              child: const Text('go'),
            ),
          ),
        ),
      ),
    ),
  );
  return (client, box);
}

/// Lets the row in the transfer list finish, and stops the list's clock.
Future<void> _end(WidgetTester tester, ProviderContainer box) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 6));
  box.dispose();
  await tester.pump(const Duration(seconds: 6));
}

Future<void> _tap(WidgetTester tester, Finder what) async {
  await tester.tap(what);
  await tester.pumpAndSettle();
}

void _expectOff() {
  expect(find.text(_words), findsOneWidget);
  expect(find.text('First two-way sync'), findsNothing);
  expect(find.text('First sync again'), findsNothing);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final established in [false, true]) {
    final which = established ? 'a task that has run' : 'a new task';
    testWidgets('Run of $which says it before anything, and Cancel does '
        'nothing', (tester) async {
      final (client, box) = await _app(
        tester,
        (context, _) => showTasksDialog(context),
        established: established,
      );
      await _tap(tester, find.text('go'));
      await _tap(tester, find.text('Run'));
      _expectOff();
      await _tap(tester, find.text('Cancel'));
      expect(client.bisyncs, isEmpty);
      // The task is free again.
      await _tap(tester, find.text('Run'));
      _expectOff();
      await _tap(tester, find.text('Cancel'));
      await _end(tester, box);
    });

    testWidgets('a dry run of $which stays possible', (tester) async {
      final (client, box) = await _app(
        tester,
        (context, _) => showTasksDialog(context),
        established: established,
      );
      await _tap(tester, find.text('go'));
      await _tap(tester, find.text('Run'));
      await _tap(tester, find.text('Dry run'));
      expect(client.bisyncs.single['dryRun'], true);
      await _end(tester, box);
    });
  }

  testWidgets('a current engine shows the first-sync window as before', (
    tester,
  ) async {
    final (_, box) = await _app(
      tester,
      (context, _) => showTasksDialog(context),
      version: 'v1.76.1',
    );
    await _tap(tester, find.text('go'));
    await _tap(tester, find.text('Run'));
    expect(find.text('First two-way sync'), findsOneWidget);
    expect(find.text('Two-way sync is off'), findsNothing);
    await _tap(tester, find.text('Cancel'));
    await _end(tester, box);
  });

  /// Opens the transfer window from "sync here" and picks Two-way.
  Future<(_Client, ProviderContainer)> syncHere(WidgetTester tester) async {
    final (client, box) = await _app(
      tester,
      (context, ref) => runMarkedSyncInto(
        context,
        ref,
        destRemote: _two,
        destPath: 'Backup',
        paneIndex: 0,
      ),
    );
    box.read(syncSourceProvider.notifier).mark(_one, 'Photos');
    await _tap(tester, find.text('go'));
    expect(find.text(_words), findsNothing);
    await _tap(tester, find.text('Two-way sync'));
    return (client, box);
  }

  testWidgets('the transfer window says it as soon as Two-way is chosen', (
    tester,
  ) async {
    await syncHere(tester);
    expect(find.text(_words), findsOneWidget);
  });

  testWidgets('its Run says it before the first-sync window; dry is possible', (
    tester,
  ) async {
    final (client, box) = await syncHere(tester);
    await _tap(tester, find.widgetWithText(FilledButton, 'Run'));
    _expectOff();
    expect(client.bisyncs, isEmpty);
    await _tap(tester, find.widgetWithText(OutlinedButton, 'Dry run').last);
    expect(client.bisyncs.single['dryRun'], true);
    await _end(tester, box);
  });

  testWidgets('Transfer with options from two panes says it too', (
    tester,
  ) async {
    final (client, box) = await _app(
      tester,
      (context, ref) => runAdvancedTransfer(context, ref, 0),
    );
    box.read(paneProvider(0).notifier).goTo(_one, '');
    box.read(paneProvider(1).notifier).goTo(_two, '');
    await tester.pumpAndSettle();
    await _tap(tester, find.text('go'));
    await _tap(tester, find.text('Two-way sync'));
    await _tap(tester, find.widgetWithText(FilledButton, 'Run'));
    _expectOff();
    await _tap(tester, find.text('Cancel'));
    expect(client.bisyncs, isEmpty);
  });
}

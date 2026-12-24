import 'dart:convert';
import 'dart:io' show ProcessResult;

import 'package:airclone/src/state/advanced_mode.dart';
import 'package:airclone/src/state/scheduler_controller.dart';
import 'package:airclone/src/state/scheduler_pause.dart';
import 'package:airclone/src/state/scheduling_policy.dart';
import 'package:airclone/src/state/task_schedule.dart';
import 'package:airclone/src/state/tasks_controller.dart';
import 'package:airclone/src/state/transfer_options.dart';
import 'package:airclone/src/state/windows_task_scheduler.dart';
import 'package:airclone/src/ui/tasks_panel.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The circuit breaker is only as good as the way out of it. These cover the
/// two halves a user actually meets: the banner that says the scheduler has
/// stopped, and the number it stopped at.
class _FixedTasks extends TasksController {
  _FixedTasks(this._initial);
  final List<TransferTask> _initial;
  @override
  List<TransferTask> build() => _initial;
  @override
  void update(TransferTask t) {
    saved = t;
    super.update(t);
  }

  /// The last task written back, so a test can assert what Save persisted.
  TransferTask? saved;
}

/// Easy mode — deprecated, and the state in which scheduling used to be
/// invisible. Everything in the Automation group must render under this.
class _EasyMode extends AdvancedMode {
  @override
  bool build() => false;
}

/// The real controller arms a 30 s periodic timer in `build()`, which the test
/// binding rejects as a pending timer. The banner reads nothing from it.
class _NoTimerScheduler extends SchedulerController {
  @override
  SchedulerStatus build() => const SchedulerStatus();
}

class _AlreadyPaused extends SchedulerPaused {
  @override
  SchedulerPause? build() => SchedulerPause(
    at: DateTime(2026, 9, 9, 3, 15),
    taskId: '1',
    taskName: 'photos: -> backup:',
    reason: 'too many deletes: max-delete limit of 100 reached',
  );
}

/// `schtasks` never actually runs in a test: /Query reports "not registered"
/// (exit 1) and everything else succeeds.
Future<ProcessResult> _fakeSchtasks(String exe, List<String> args) async =>
    ProcessResult(0, args.contains('/Query') ? 1 : 0, '', '');

TransferTask _task({
  TransferMode mode = TransferMode.sync,
  int? cap,
  TaskSchedule? schedule,
}) => TransferTask(
  id: '1',
  name: 'photos to backup',
  srcFs: 'photos:',
  srcLabel: 'photos:',
  dstFs: 'backup:',
  dstLabel: 'backup:',
  options: TransferOptions(mode: mode, maxDeleteFiles: cap),
  schedule: schedule,
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<ProviderContainer> pump(
    WidgetTester tester,
    Widget Function(BuildContext, WidgetRef) body, {
    List<Override> overrides = const [],
  }) async {
    final container = ProviderContainer(
      overrides: [
        windowsTaskSchedulerProvider.overrideWithValue(
          WindowsTaskScheduler(runner: _fakeSchtasks),
        ),
        schedulerProvider.overrideWith(_NoTimerScheduler.new),
        ...overrides,
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Consumer(builder: (ctx, ref, _) => body(ctx, ref)),
          ),
        ),
      ),
    );
    return container;
  }

  group('paused banner', () {
    testWidgets('names the task, quotes the engine, and Resume clears it', (
      tester,
    ) async {
      final tasks = _FixedTasks([
        _task(
          schedule: const TaskSchedule(
            kind: ScheduleKind.interval,
            intervalMinutes: 60,
          ),
        ),
      ]);
      final container = await pump(
        tester,
        (ctx, ref) => TextButton(
          onPressed: () => showTasksDialog(ctx),
          child: const Text('open'),
        ),
        overrides: [
          tasksProvider.overrideWith(() => tasks),
          schedulerPausedProvider.overrideWith(_AlreadyPaused.new),
        ],
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.text('Scheduling is paused'), findsOneWidget);
      // The task that tripped it and the engine's own words: a user deciding
      // whether resuming is safe needs both.
      expect(find.textContaining('photos: -> backup:'), findsOneWidget);
      expect(find.textContaining('max-delete limit of 100'), findsOneWidget);

      await tester.tap(find.text('Resume'));
      await tester.pumpAndSettle();

      expect(container.read(schedulerPausedProvider), isNull);
      expect(find.text('Scheduling is paused'), findsNothing);
    });

    testWidgets('says so when the tasks came back with a copy', (t) async {
      final pause = SchedulerPause.putBack(DateTime(2026, 1, 5, 14, 20));
      SharedPreferences.setMockInitialValues({
        kSchedulerPausedKey: jsonEncode(pause.toJson()),
      });
      final container = await pump(
        t,
        (ctx, ref) => TextButton(
          onPressed: () => showTasksDialog(ctx),
          child: const Text('open'),
        ),
        overrides: [
          tasksProvider.overrideWith(() => _FixedTasks([_task()])),
        ],
      );
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      expect(find.textContaining('copy of 2026-01-05 14:20'), findsOneWidget);
      expect(find.textContaining('more than its cap'), findsNothing);
      await t.tap(find.text('Resume'));
      await t.pumpAndSettle();
      expect(container.read(schedulerPausedProvider), isNull);
      final p = await SharedPreferences.getInstance();
      expect(p.containsKey(kSchedulerPausedKey), isFalse);
    });

    testWidgets('is absent while the scheduler is running', (tester) async {
      await pump(
        tester,
        (ctx, ref) => TextButton(
          onPressed: () => showTasksDialog(ctx),
          child: const Text('open'),
        ),
        overrides: [
          tasksProvider.overrideWith(() => _FixedTasks([_task()])),
        ],
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('Scheduling is paused'), findsNothing);
    });
  });

  group('Settings → Automation', () {
    Future<void> openSection(
      WidgetTester tester,
      List<TransferTask> tasks, {
      List<Override> extra = const [],
    }) async {
      await pump(
        tester,
        (ctx, ref) =>
            const SingleChildScrollView(child: AutomationSettingsSection()),
        overrides: [
          advancedModeProvider.overrideWith(_EasyMode.new),
          tasksProvider.overrideWith(() => _FixedTasks(tasks)),
          ...extra,
        ],
      );
      await tester.pumpAndSettle();
    }

    testWidgets('renders in EASY mode — the whole point of the section', (
      tester,
    ) async {
      // Scheduling shipped several releases ago behind advanced mode and was
      // effectively invisible. If this section ever acquires an `if (advanced)`
      // it is invisible again, so this is the regression, not decoration.
      await openSection(tester, [
        _task(
          schedule: const TaskSchedule(
            kind: ScheduleKind.interval,
            intervalMinutes: 60,
          ),
        ),
      ]);
      expect(find.text(schedulingSummary), findsOneWidget);
      expect(find.text('photos to backup'), findsOneWidget);
    });

    testWidgets('says what to do when nothing is scheduled yet', (
      tester,
    ) async {
      // A task with no schedule must not be listed as if it were automated.
      await openSection(tester, [_task()]);
      expect(find.textContaining('Nothing is scheduled yet'), findsOneWidget);
      expect(find.text('photos to backup'), findsNothing);
    });

    testWidgets('surfaces a tripped breaker here too, not only in the dialog', (
      tester,
    ) async {
      // The dialog is behind the three gates this section exists to bypass, so
      // a pause that is only visible there is a pause nobody sees.
      await openSection(
        tester,
        [
          _task(
            schedule: const TaskSchedule(
              kind: ScheduleKind.interval,
              intervalMinutes: 60,
            ),
          ),
        ],
        extra: [schedulerPausedProvider.overrideWith(_AlreadyPaused.new)],
      );
      expect(find.text('Scheduling is paused'), findsOneWidget);
      expect(find.text('Resume'), findsOneWidget);
    });
  });

  group('schedule editor delete cap', () {
    Future<_FixedTasks> open(
      WidgetTester tester,
      TransferTask t, {
      bool scheduleOn = false,
    }) async {
      final tasks = _FixedTasks([t]);
      await pump(
        tester,
        (ctx, ref) => TextButton(
          onPressed: () => showScheduleDialog(ctx, ref, t),
          child: const Text('open'),
        ),
        overrides: [tasksProvider.overrideWith(() => tasks)],
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      if (scheduleOn) {
        await tester.tap(find.text('Run automatically on a schedule'));
        await tester.pumpAndSettle();
      }
      return tasks;
    }

    testWidgets('seeds an uncapped Sync with the default, visibly', (
      tester,
    ) async {
      await open(tester, _task(), scheduleOn: true);
      expect(
        find.textContaining('Stop if a run would delete more than'),
        findsOneWidget,
      );
      // The number must be ON SCREEN. Applying it only at run time would leave
      // the user with a scheduler that can stop for a reason they never saw.
      expect(
        find.widgetWithText(TextField, '$kDefaultScheduledDeleteCap'),
        findsOneWidget,
      );
    });

    testWidgets('shows a cap the user already chose rather than the default', (
      tester,
    ) async {
      await open(tester, _task(cap: 7), scheduleOn: true);
      expect(find.widgetWithText(TextField, '7'), findsOneWidget);
    });

    testWidgets('is absent for Copy, which never deletes at the destination', (
      tester,
    ) async {
      await open(tester, _task(mode: TransferMode.copy), scheduleOn: true);
      expect(
        find.textContaining('Stop if a run would delete more than'),
        findsNothing,
      );
    });

    testWidgets('Save persists the edited cap onto the task', (tester) async {
      final tasks = await open(tester, _task(), scheduleOn: true);
      await tester.enterText(
        find.widgetWithText(TextField, '$kDefaultScheduledDeleteCap'),
        '25',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      expect(tasks.saved?.schedule, isNotNull);
      expect(tasks.saved?.options.maxDeleteFiles, 25);
    });

    testWidgets('an emptied field saves the default, never "no cap"', (
      tester,
    ) async {
      final tasks = await open(tester, _task(cap: 7), scheduleOn: true);
      await tester.enterText(find.widgetWithText(TextField, '7'), '');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();

      // Blanking the field must not read as "unlimited" — that is the exact
      // state this feature exists to make unreachable for a repeating Sync.
      expect(tasks.saved?.options.maxDeleteFiles, kDefaultScheduledDeleteCap);
    });
  });
}

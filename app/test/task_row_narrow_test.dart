import 'dart:io' show ProcessResult;

import 'package:airclone/src/state/scheduler_controller.dart';
import 'package:airclone/src/state/task_kind.dart';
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

/// A saved task's row on a phone: its name and places were squeezed to one
/// letter a line beside up to six controls.
class _Tasks extends TasksController {
  @override
  List<TransferTask> build() => [
    // The most controls: restore, clean up, edit, schedule, run, delete.
    TransferTask(
      id: '1',
      name: 'Back up the photographs of the long summer holiday by the sea',
      kind: TaskKind.backup,
      srcFs: '/storage/emulated/0/DCIM/Camera',
      srcLabel: 'Camera (DCIM):Camera',
      dstFs: 'backup:',
      dstLabel: 'backup:Airclone/Backups/a phone with a long name/Camera',
      options: const TransferOptions(),
      schedule: const TaskSchedule(kind: ScheduleKind.daily, hour: 2),
      history: [TaskRunRecord(at: DateTime(2026, 1, 1), ok: false)],
    ),
    const TransferTask(
      id: '2',
      name: 'Both ways, first run',
      srcFs: 'one:',
      srcLabel: 'one:',
      dstFs: 'two:',
      dstLabel: 'two:',
      options: TransferOptions(mode: TransferMode.bisync),
    ),
    const TransferTask(
      id: '3',
      name: 'Both ways',
      srcFs: 'one:',
      srcLabel: 'one:',
      dstFs: 'two:',
      dstLabel: 'two:',
      options: TransferOptions(
        mode: TransferMode.bisync,
        baselineEstablished: true,
      ),
    ),
  ];
}

class _NoTimerScheduler extends SchedulerController {
  @override
  SchedulerStatus build() => const SchedulerStatus();
}

Future<void> _open(WidgetTester tester, Size size, double scale) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        tasksProvider.overrideWith(_Tasks.new),
        schedulerProvider.overrideWith(_NoTimerScheduler.new),
        windowsTaskSchedulerProvider.overrideWithValue(
          WindowsTaskScheduler(
            runner: (_, _) async => ProcessResult(0, 1, '', ''),
          ),
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.light(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showTasksDialog(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  const phones = [
    Size(320, 240), // split screen
    Size(320, 640),
    Size(360, 740),
    Size(411, 890),
    Size(640, 320),
    Size(740, 360),
    Size(890, 411),
  ];
  for (final size in phones) {
    for (final scale in [1.0, 1.3, 2.0]) {
      testWidgets('${size.width.toInt()}x${size.height.toInt()}, text x$scale: '
          'the row is readable and every control is there', (tester) async {
        await _open(tester, size, scale);
        expect(tester.takeException(), isNull);
        final dialog = tester.getRect(find.byType(Dialog));
        final name = find.textContaining('Back up the photographs');
        // Wide enough for words, not for a letter.
        expect(tester.getSize(name).width, greaterThan(150));
        // The list is lazy and short on a phone held sideways.
        for (final (task, tips) in [
          (
            'Back up the photographs',
            [
              'Restore from this backup…',
              'Clean up old versions…',
              'Rename…',
              'Edit schedule',
              'Delete',
            ],
          ),
          ('Both ways, first run', ['Edit…', 'Schedule…', 'Delete']),
          ('Both ways', ['Do the first sync again…', 'Delete']),
        ]) {
          for (final tip in tips) {
            // Look from the top down: a lazy list builds rows as they come.
            final list = find.byType(Scrollable).last;
            await tester.drag(list, const Offset(0, 4000));
            await tester.pumpAndSettle();
            for (var i = 0; i < 60 && !tester.any(find.byTooltip(tip)); i++) {
              await tester.drag(list, const Offset(0, -60));
              await tester.pump();
            }
            final button = find.byTooltip(tip).first;
            await tester.ensureVisible(button);
            await tester.pumpAndSettle();
            final rect = tester.getRect(button);
            expect(rect.left, greaterThanOrEqualTo(dialog.left), reason: tip);
            expect(rect.right, lessThanOrEqualTo(dialog.right), reason: tip);
          }
          expect(find.textContaining(task), findsWidgets);
        }
        expect(tester.takeException(), isNull);
        // Still there, and not scrolled away or covered.
        expect(find.byTooltip('Close').hitTestable(), findsOneWidget);
        await tester.tap(find.byTooltip('Close'));
        await tester.pumpAndSettle();
        expect(find.byType(Dialog), findsNothing);
      });
    }
  }

  for (final size in [const Size(800, 1280), const Size(1400, 900)]) {
    testWidgets(
      '${size.width.toInt()} wide: the controls stay beside the text',
      (tester) async {
        await _open(tester, size, 1);
        expect(tester.takeException(), isNull);
        final name = tester.getRect(
          find.textContaining('Back up the photographs'),
        );
        final delete = tester.getRect(find.byTooltip('Delete').first);
        expect(delete.left, greaterThan(name.right - 1));
      },
    );
  }
}

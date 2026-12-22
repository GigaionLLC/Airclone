import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/ui/jobs_panel.dart';
import 'package:airclone/src/ui/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// The Transfers header's Clear drop-down, and the status chip of a row that
/// was retried. Reported: a retried transfer that worked still showed its old
/// Failed line, and "Clear finished" was the only way to tidy the list.

/// One job per status, with fixed ids so tests can name them.
List<Job> _mixed() => const [
  Job(id: 1, type: JobType.copy, source: 'a:1', dest: 'b:1'),
  Job(
    id: 2,
    type: JobType.copy,
    source: 'a:2',
    dest: 'b:2',
    status: JobStatus.queued,
  ),
  Job(
    id: 3,
    type: JobType.copy,
    source: 'a:3',
    dest: 'b:3',
    status: JobStatus.success,
  ),
  Job(
    id: 4,
    type: JobType.copy,
    source: 'a:4',
    dest: 'b:4',
    status: JobStatus.failed,
    error: 'boom',
  ),
  Job(
    id: 5,
    type: JobType.copy,
    source: 'a:5',
    dest: 'b:5',
    status: JobStatus.canceled,
  ),
  Job(
    id: 6,
    type: JobType.copy,
    source: 'a:6',
    dest: 'b:6',
    status: JobStatus.success,
    attempts: 2,
    previousError: 'HTTP 403',
  ),
];

/// Holds a fixed snapshot: the real controller's 1s poll timer would keep
/// `pumpAndSettle` from ever settling.
class _FakeJobs extends JobsController {
  _FakeJobs(this._jobs);
  final List<Job> _jobs;
  @override
  List<Job> build() => _jobs;
}

/// Lets a popup menu open or close. Not `pumpAndSettle`: a running row with an
/// unknown total shows an indeterminate progress bar that never settles.
Future<void> _openOrClose(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

Set<int> _ids(ProviderContainer c) =>
    c.read(jobsControllerProvider).map((j) => j.id).toSet();

void main() {
  group('JobsController.clear', () {
    ProviderContainer seeded() {
      final c = ProviderContainer(
        overrides: [
          jobsControllerProvider.overrideWith(() => _FakeJobs(_mixed())),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    test('clear failed removes only failed rows', () {
      final c = seeded();
      c.read(jobsControllerProvider.notifier).clear({JobStatus.failed});
      expect(_ids(c), {1, 2, 3, 5, 6});
    });

    test('clear completed removes successes, retried ones included', () {
      final c = seeded();
      c.read(jobsControllerProvider.notifier).clear({JobStatus.success});
      expect(_ids(c), {1, 2, 4, 5});
    });

    test('clear canceled removes only canceled rows', () {
      final c = seeded();
      c.read(jobsControllerProvider.notifier).clear({JobStatus.canceled});
      expect(_ids(c), {1, 2, 3, 4, 6});
    });

    test('clearFinished keeps exactly the running and queued rows', () {
      final c = seeded();
      c.read(jobsControllerProvider.notifier).clearFinished();
      expect(_ids(c), {1, 2});
    });

    test('never clears a running or queued row, even if asked', () {
      final c = seeded();
      c.read(jobsControllerProvider.notifier).clear({
        JobStatus.running,
        JobStatus.queued,
      });
      expect(_ids(c), {1, 2, 3, 4, 5, 6});
    });
  });

  group('status chip', () {
    const first = Job(
      id: 9,
      type: JobType.copy,
      source: 's',
      dest: 'd',
      status: JobStatus.success,
    );

    test('a first-run row reads as before, with no tooltip', () {
      expect(statusChipLabel(first), 'Done');
      expect(statusChipTooltip(first), isNull);
    });

    test('a retried success says so, and keeps the earlier error', () {
      final retried = first.copyWith(attempts: 2, previousError: 'HTTP 403');
      expect(statusChipLabel(retried), 'Done (retried)');
      expect(statusChipTooltip(retried), contains('HTTP 403'));
    });

    test('a retry in flight and a repeated failure are labelled', () {
      final again = first.copyWith(attempts: 3, status: JobStatus.failed);
      expect(statusChipLabel(again), 'Failed (3 tries)');
      expect(
        statusChipLabel(first.copyWith(attempts: 2, status: JobStatus.running)),
        'Retrying',
      );
      expect(
        statusChipLabel(first.copyWith(attempts: 2, status: JobStatus.queued)),
        'Retry queued',
      );
    });
  });

  group('Clear drop-down', () {
    Future<ProviderContainer> pumpPanel(
      WidgetTester tester,
      List<Job> jobs,
    ) async {
      final c = ProviderContainer(
        overrides: [jobsControllerProvider.overrideWith(() => _FakeJobs(jobs))],
      );
      addTearDown(c.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: c,
          child: MaterialApp(
            theme: AppTheme.dark(),
            home: const Scaffold(
              body: SizedBox(height: 400, child: JobsPanel()),
            ),
          ),
        ),
      );
      await tester.pump();
      return c;
    }

    testWidgets('large text in a narrow window cuts no button off', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(701, 561);
      tester.view.devicePixelRatio = 1;
      // The test font is about twice as wide as a real one.
      tester.platformDispatcher.textScaleFactorTestValue = 1.2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pumpPanel(tester, _mixed());
      final menu = find.byKey(const ValueKey('jobs-clear-menu'));
      expect(tester.getRect(menu).right, lessThanOrEqualTo(701));
      expect(tester.takeException(), isNull);
    });

    testWidgets('lists each clear with its count and clears by status', (
      tester,
    ) async {
      final c = await pumpPanel(tester, _mixed());

      await tester.tap(find.byKey(const ValueKey('jobs-clear-menu')));
      await _openOrClose(tester);

      expect(find.text('Clear all finished (4)'), findsOneWidget);
      expect(find.text('Clear completed (2)'), findsOneWidget);
      expect(find.text('Clear failed (1)'), findsOneWidget);
      expect(find.text('Clear canceled (1)'), findsOneWidget);

      await tester.tap(find.text('Clear failed (1)'));
      await _openOrClose(tester);
      expect(_ids(c), {1, 2, 3, 5, 6});
      expect(tester.takeException(), isNull);
    });

    testWidgets('a clear with nothing to remove is disabled', (tester) async {
      final c = await pumpPanel(tester, [
        _mixed()[0],
        _mixed()[2], // one success, nothing failed or canceled
      ]);

      await tester.tap(find.byKey(const ValueKey('jobs-clear-menu')));
      await _openOrClose(tester);
      await tester.tap(find.text('Clear failed (0)'));
      await _openOrClose(tester);

      expect(_ids(c), {1, 3});
    });

    testWidgets('a retried success shows "Done (retried)", not Failed', (
      tester,
    ) async {
      await pumpPanel(tester, [_mixed()[5]]);
      expect(find.text('Done (retried)'), findsOneWidget);
      expect(find.text('Failed'), findsNothing);
    });
  });
}

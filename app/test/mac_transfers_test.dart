/// The transfers button of the macOS Style layout and the list under it.
library;

import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/state/bandwidth_controller.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/state/shell_layout.dart';
import 'package:airclone/src/ui/layout_kit/transfers.dart';
import 'package:airclone/src/ui/mac/mac_transfers.dart';
import 'package:airclone/src/ui/mac/mac_transfers_popover.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

import 'support/mac_rig.dart';
import 'support/shell_harness.dart';

const _mb = 1024 * 1024;

Job _job(
  int id, {
  JobType type = JobType.copy,
  JobStatus status = JobStatus.running,
  int bytes = 0,
  int total = 0,
  double speed = 0,
  String? error,
  String to = 'box:Backup',
}) => Job(
  id: id,
  type: type,
  source: 'work:Photos/f$id.jpg',
  dest: '$to/f$id.jpg',
  status: status,
  bytes: bytes,
  total: total,
  speedBps: speed,
  error: error,
  rcMethod: 'operations/copyfile',
  rcParams: const {},
);

/// The real one without its poll of the engine; it says what was stopped.
class _Jobs extends JobsController {
  final stopped = <int>[];

  @override
  List<Job> build() => const [];

  void put(List<Job> jobs) => state = jobs;

  @override
  Future<void> stop(int id) async => stopped.add(id);
}

final _button = find.byType(MacTransfersButton);
final _list = find.byType(MacTransfersPopover);

Future<(Shell, _Jobs)> _start(WidgetTester t) async {
  final jobs = _Jobs();
  final shell = await pumpMac(
    t,
    overrides: [jobsControllerProvider.overrideWith(() => jobs)],
  );
  // Most of these press the button themselves.
  await shell.container.read(openTransfersProvider.notifier).set(false);
  return (shell, jobs);
}

Finder _ring() => find.descendant(
  of: _button,
  matching: find.byWidgetPredicate(
    (w) => w is CustomPaint && w.painter is MacRing,
  ),
);

void main() {
  testWidgets('the ring fills, and the list is below it', (t) async {
    final (_, jobs) = await _start(t);
    expect(_ring(), findsNothing);
    jobs.put([_job(1, bytes: _mb, total: 4 * _mb, speed: 1024 * 1024)]);
    await t.pumpAndSettle();
    expect((t.widget<CustomPaint>(_ring()).painter! as MacRing).progress, .25);
    expect(_list, findsNothing);

    await t.tap(_button);
    await t.pumpAndSettle();
    expect(_list, findsOneWidget);
    // On screen, below the button.
    final box = t.getRect(_list);
    expect(box.top, greaterThan(t.getRect(_button).bottom));
    expect(box.right, lessThanOrEqualTo(1280));
    expect(
      find.text('1.0 MB of 4.0 MB, 1.0 MB/s, 3 seconds left'),
      findsOneWidget,
    );
    expect(find.textContaining('rclone v1.2.3'), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    expect(_list, findsNothing);
  }, variant: shellPlatform);

  testWidgets('a failure stays until it was seen, with its reason', (t) async {
    final (shell, jobs) = await _start(t);
    jobs.put([
      _job(
        1,
        status: JobStatus.failed,
        error: 'write: no space left on device',
      ),
      _job(9, status: JobStatus.success, to: 'box:Else'),
    ]);
    await t.pumpAndSettle();
    expect(
      shell.container.read(transferSummaryProvider).mood,
      TransferMood.failed,
    );
    expect(_ring(), findsOneWidget);
    await t.tap(_button);
    await t.pumpAndSettle();
    expect(
      find.text('There is not enough space where it was going.'),
      findsOneWidget,
    );
    expect(find.byTooltip('Retry'), findsOneWidget);
    // A press beside it closes it.
    await t.tapAt(const Offset(500, 700));
    await t.pumpAndSettle();
    expect(_list, findsNothing);
    expect(_ring(), findsNothing);
  }, variant: shellPlatform);

  testWidgets('pause, stop, clear, and the way to the whole list', (t) async {
    final (shell, jobs) = await _start(t);
    jobs.put([
      _job(1, bytes: 1, total: 10),
      _job(2, status: JobStatus.queued),
      _job(3, status: JobStatus.queued),
    ]);
    await t.pumpAndSettle();
    await t.tap(_button);
    await t.pumpAndSettle();
    await t.tap(find.text('Pause'));
    await t.pumpAndSettle();
    expect(shell.container.read(queuePausedProvider), isTrue);
    await t.tap(find.text('Resume'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Stop all of it'));
    // What waits first, or the queue would start it.
    expect(jobs.stopped, [2, 3, 1]);

    // Delete is not for the files behind it.
    shell.pane(0).selectOnly('alpha.txt');
    await t.pumpAndSettle();
    await shell.press(LogicalKeyboardKey.delete);
    expect(find.byType(Dialog), findsNothing);

    await t.tap(find.text('Show All'));
    await t.pumpAndSettle();
    expect(_list, findsNothing);
    expect(shell.container.read(jobsDockExpandedProvider), isTrue);
  }, variant: shellPlatform);

  testWidgets('the speed limit', (t) async {
    final (shell, _) = await _start(t);
    await t.tap(_button);
    await t.pumpAndSettle();
    expect(find.text('No transfers'), findsOneWidget);
    await t.tap(find.text('Speed Limit: Unlimited'));
    await t.pumpAndSettle();
    await t.tap(find.text('5 MB/s'));
    await t.pumpAndSettle();
    expect(shell.container.read(bandwidthControllerProvider).rate, '5M');
  }, variant: shellPlatform);
}

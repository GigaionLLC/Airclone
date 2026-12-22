import 'dart:async';

import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/state/quit_guard.dart';
import 'package:airclone/src/ui/quit_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Job _job(JobStatus status) =>
    Job(id: 0, type: JobType.copy, source: 'a', dest: 'b', status: status);

void main() {
  test('counts running and waiting transfers, not finished ones', () {
    final cost = QuitCost.of(
      jobs: JobStatus.values.map(_job),
      mounts: const [],
    );
    expect(cost.running, 1);
    expect(cost.waiting, 1);
    expect(cost.stopsTransfers, isTrue);
    expect(cost.isFree, isFalse);
  });

  test('nothing left to lose is free', () {
    final cost = QuitCost.of(
      jobs: [_job(JobStatus.success), _job(JobStatus.failed)],
      mounts: const [],
    );
    expect(cost.isFree, isTrue);
  });

  test('a system going down skips the transfers but not the mounts', () {
    final cost = QuitCost.of(
      jobs: [_job(JobStatus.running)],
      mounts: const ['X:'],
      transfersMayStop: true,
    );
    expect(cost.stopsTransfers, isFalse);
    expect(cost.mounts, ['X:']);
    expect(cost.isFree, isFalse);
  });

  test('the count reads naturally', () {
    String line(int r, int w) =>
        quitTransfersLine(QuitCost(running: r, waiting: w));
    expect(line(1, 0), '1 transfer is running.');
    expect(line(3, 0), '3 transfers are running.');
    expect(line(0, 1), '1 transfer is waiting to start.');
    expect(line(0, 2), '2 transfers are waiting to start.');
    expect(line(1, 4), '1 transfer is running and 4 are waiting.');
    expect(line(2, 1), '2 transfers are running and 1 is waiting.');
  });

  testWidgets('says that a file being sent may be left unfinished', (t) async {
    const warning = 'left at the destination unfinished';
    Future<void> ask(List<Job> jobs, Matcher warns) async {
      await t.pumpWidget(const MaterialApp(home: Scaffold()));
      unawaited(
        confirmQuitWithTransfers(
          t.element(find.byType(Scaffold)),
          QuitCost.of(jobs: jobs, mounts: const []),
        ),
      );
      await t.pumpAndSettle();
      expect(find.textContaining(warning), warns);
      await t.tap(find.text('Keep running'));
      await t.pumpAndSettle();
    }

    await ask([_job(JobStatus.running)], findsOneWidget);
    await ask([_job(JobStatus.queued)], findsNothing);
    await ask([
      const Job(id: 0, type: JobType.command, source: 'ls', dest: ''),
    ], findsNothing);
  });
}

import 'package:flutter/foundation.dart';

import '../rclone/models/job.dart';

/// What quitting right now would cut off. Kept pure so every rule is tested;
/// `ui/app.dart` gathers the inputs and asks the question.
@immutable
class QuitCost {
  const QuitCost({
    this.running = 0,
    this.waiting = 0,
    this.writing = 0,
    this.mounts = const [],
  });

  /// Counts [jobs] that are still going or still queued. A queued one counts
  /// because the queue lives in memory: quitting drops it for good.
  ///
  /// [transfersMayStop] leaves the transfers out: the user's system is logging
  /// off or shutting down, or an installer is waiting for Airclone to close,
  /// and a question about transfers must not hold either of those up.
  factory QuitCost.of({
    required Iterable<Job> jobs,
    required List<String> mounts,
    bool transfersMayStop = false,
  }) => QuitCost(
    running: transfersMayStop ? 0 : jobs.where((j) => j.isRunning).length,
    waiting: transfersMayStop ? 0 : jobs.where((j) => j.isQueued).length,
    writing: transfersMayStop
        ? 0
        : jobs
              .where(
                (j) =>
                    j.isRunning &&
                    j.type != JobType.command &&
                    j.type != JobType.delete,
              )
              .length,
    mounts: mounts,
  );

  final int running;
  final int waiting;

  /// Those of [running] that write files, and can leave one behind cut off.
  final int writing;

  /// Mount points that quitting disconnects.
  final List<String> mounts;

  bool get stopsTransfers => running + waiting > 0;
  bool get isFree => !stopsTransfers && mounts.isEmpty;
}

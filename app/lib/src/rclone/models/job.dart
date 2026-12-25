import 'package:flutter/foundation.dart';

import 'package:airclone_rc/airclone_rc.dart';

/// What kind of transfer a [Job] represents. Drives the row label in the UI.
enum JobType { copy, move, sync, delete, upload, download, command, archive }

/// Lifecycle of a [Job]. A job may sit [queued] (waiting for a transfer slot
/// when a concurrency limit is set), runs as [running] until the underlying
/// rclone job finishes, then settles into one of the terminal states.
enum JobStatus { queued, running, success, failed, canceled }

/// A single in-flight (or finished) transfer tracked by the Jobs engine.
///
/// Mutable by design: the periodic poller updates [bytes]/[total]/[speedBps]
/// in place and the controller swaps in fresh copies via [copyWith] so Riverpod
/// notifies listeners. [jobid] is the rclone async job id once the RC call that
/// kicked off the work has returned.
@immutable
class Job {
  const Job({
    required this.id,
    required this.type,
    required this.source,
    required this.dest,
    this.status = JobStatus.running,
    this.bytes = 0,
    this.total = 0,
    this.speedBps = 0,
    this.error,
    this.notice,
    this.jobid,
    this.rcMethod,
    this.rcParams,
    this.transferring = const [],
    this.work = 0,
    this.looked = 0,
    this.settles = false,
    this.attempts = 1,
    this.previousError,
    this.inBackground = false,
  });

  /// Local, app-assigned id (stable for the life of the job).
  final int id;

  final JobType type;

  /// Human-readable source, e.g. `gdrive:Work/file.txt`.
  final String source;

  /// Human-readable destination, e.g. `s3:backup/file.txt`.
  final String dest;

  final JobStatus status;

  /// Bytes transferred so far; for a [JobType.delete], how many items are done.
  final int bytes;

  /// Total bytes expected; `0` until known. Items for a [JobType.delete].
  final int total;

  /// Current speed in bytes per second.
  final double speedBps;

  /// Error text for a [JobStatus.failed] job, if any: what the engine said, and
  /// after a [note] what that means for the files.
  final String? error;
  static const note = '\n\n';

  /// What the user has to know about a job that went well: something that it
  /// could not take along.
  final String? notice;

  /// rclone async job id (from the `{jobid}` response). Null until assigned.
  final int? jobid;

  /// The RC method + params of this job, retained so the job can be replayed;
  /// without them it isn't retryable. A waiting transfer has them already, for
  /// where it is going to write. Until its source has been looked at, the method
  /// is the one for folders.
  final String? rcMethod;
  final Map<String, dynamic>? rcParams;

  /// Files currently moving within this job (from `core/stats` scoped to the
  /// job's group). Empty unless it's running with an active per-file breakdown.
  final List<TransferItem> transferring;

  /// Units of non-byte work the engine has done for this job so far: files
  /// checked, deleted, renamed or copied server-side, and directory entries
  /// listed (the `core/stats` counters, summed). It means nothing as a number;
  /// what matters is whether it moves. The stall watchdog in
  /// `recordRunOutcome` reads it next to [bytes], because a sync comparing a
  /// large tree that is already up to date moves no bytes for a long time and
  /// is still working.
  final int work;

  /// How many folders on a server were looked through for links so far, while it
  /// has not begun because of that; 0 at any other time.
  final int looked;

  /// What to say meanwhile, or null when it does not look for links.
  String? get lookingLabel => looked <= 0
      ? null
      : 'Looking for links, $looked ${looked == 1 ? 'folder' : 'folders'} done';

  /// Whether there is something left to do or to check when the engine is done
  /// with this attempt. The job then ends some time after the engine's, and may
  /// end otherwise.
  final bool settles;

  /// How many times this row has been dispatched. `1` for a first run; a Retry
  /// re-runs the SAME row (it does not add a new one) and bumps this, so a
  /// transfer that failed and then worked reads "Done (retried)" instead of
  /// leaving a stale Failed line behind.
  final int attempts;

  /// The error of the attempt before this one, kept after a retry so the row
  /// can still say why the earlier run failed. Null on a first run.
  final String? previousError;

  /// Whether the app started it by itself, such as a scheduled task. What the
  /// user starts shows the list of transfers.
  final bool inBackground;

  /// Whether this row has been retried at least once.
  bool get wasRetried => attempts > 1;

  /// The rclone stats `_group` for the CURRENT attempt. The first attempt keeps
  /// the historical `airclone/<id>`; each retry gets its own group, because
  /// rclone accumulates stats per group name and a reused group would start the
  /// retry at the failed run's byte count.
  String get statsGroup =>
      attempts <= 1 ? 'airclone/$id' : 'airclone/$id/$attempts';

  /// Whether this job can be re-run (it reached dispatch, then terminated).
  bool get canRetry =>
      rcMethod != null &&
      (status == JobStatus.failed || status == JobStatus.canceled);

  /// Whether the job is still actively transferring.
  bool get isRunning => status == JobStatus.running;

  /// Whether the job is waiting for a free transfer slot.
  bool get isQueued => status == JobStatus.queued;

  /// Whether the job is still pending or in flight (not yet terminal).
  bool get isActive =>
      status == JobStatus.queued || status == JobStatus.running;

  /// Whether the job has reached a terminal state.
  bool get isFinished =>
      status == JobStatus.success ||
      status == JobStatus.failed ||
      status == JobStatus.canceled;

  /// Fraction complete in `[0, 1]`. `0` while [total] is unknown.
  double get progress {
    if (total <= 0) return 0;
    return (bytes / total).clamp(0.0, 1.0);
  }

  /// Estimated time remaining as a short label (e.g. `12s`, `3m`, `—`).
  String get etaLabel {
    if (!isRunning) return '';
    if (speedBps <= 0 || total <= 0 || bytes >= total) return '—';
    final remaining = total - bytes;
    final seconds = (remaining / speedBps).round();
    if (seconds < 60) return '${seconds}s';
    if (seconds < 3600) return '${(seconds / 60).round()}m';
    return '${(seconds / 3600).round()}h';
  }

  Job copyWith({
    JobType? type,
    String? source,
    String? dest,
    JobStatus? status,
    int? bytes,
    int? total,
    double? speedBps,
    String? error,
    String? notice,
    int? jobid,
    String? rcMethod,
    Map<String, dynamic>? rcParams,
    List<TransferItem>? transferring,
    int? work,
    int? looked,
    bool? settles,
    int? attempts,
    String? previousError,
  }) => Job(
    id: id,
    type: type ?? this.type,
    source: source ?? this.source,
    dest: dest ?? this.dest,
    status: status ?? this.status,
    bytes: bytes ?? this.bytes,
    total: total ?? this.total,
    speedBps: speedBps ?? this.speedBps,
    error: error ?? this.error,
    notice: notice ?? this.notice,
    jobid: jobid ?? this.jobid,
    rcMethod: rcMethod ?? this.rcMethod,
    rcParams: rcParams ?? this.rcParams,
    transferring: transferring ?? this.transferring,
    work: work ?? this.work,
    looked: looked ?? this.looked,
    settles: settles ?? this.settles,
    attempts: attempts ?? this.attempts,
    previousError: previousError ?? this.previousError,
    inBackground: inBackground,
  );

  /// This job reset for another attempt: queued, progress and error cleared,
  /// the rclone [jobid] dropped, the stored RC call kept for the replay, and
  /// the error that ended this attempt carried into [previousError].
  Job forRetry() => Job(
    id: id,
    type: type,
    source: source,
    dest: dest,
    status: JobStatus.queued,
    rcMethod: rcMethod,
    rcParams: rcParams,
    attempts: attempts + 1,
    previousError: error ?? previousError,
  );
}

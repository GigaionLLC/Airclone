import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../rclone/models/job.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'engine_controller.dart';

/// Owns the list of transfer [Job]s and a SINGLE periodic poller that keeps
/// every running job's progress fresh.
///
/// The poller ticks once a second; for each running job that has an rclone
/// [Job.jobid] it asks `core/stats` for live bytes/total/speed and `job/status`
/// for completion. Every RC call is wrapped in try/catch so a transient engine
/// hiccup never tears the timer down. The timer is cancelled in [ref.onDispose].
class JobsController extends Notifier<List<Job>> {
  Timer? _timer;
  int _nextId = 0;

  /// Dispatch closures for jobs that are [JobStatus.queued], awaiting a free
  /// transfer slot. Keyed by the local job id so a cancel can drop them.
  final List<({int jobId, Future<void> Function() run})> _pending = [];

  /// Per-job cancel hooks for jobs whose cancellation isn't a plain rclone
  /// `job/stop` — e.g. a console command whose live stream lives in the
  /// ConsoleController. [stop] invokes the hook instead of `job/stop`.
  final Map<int, Future<void> Function()> _cancels = {};

  /// Registers a [cancel] callback owning the teardown of job [jobId] (it should
  /// itself mark the job terminal). Cleared when the job is removed.
  void registerCancel(int jobId, Future<void> Function() cancel) =>
      _cancels[jobId] = cancel;

  /// Drops a job's cancel hook (its owner has finished/cancelled it).
  void unregisterCancel(int jobId) => _cancels.remove(jobId);

  /// What is left to do on the remote once a job has succeeded, before it
  /// counts as done.
  final Map<int, Future<void> Function()> _finishing = {};

  /// Jobs a poll is ending right now. The next tick can come before that is
  /// over, and must not call them done.
  final Set<int> _ending = {};

  /// Runs [finish] when job [jobId] succeeds, on a later attempt too.
  void onSuccess(int jobId, Future<void> Function() finish) =>
      _finishing[jobId] = finish;

  @override
  List<Job> build() {
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _poll());
    ref.onDispose(() {
      _timer?.cancel();
      _timer = null;
    });
    return const [];
  }

  /// Registers a new job and returns it. Defaults to [JobStatus.running] for
  /// callers that dispatch immediately; the transfer queue creates jobs as
  /// [JobStatus.queued] and dispatches them via [enqueue]. The caller fills in
  /// [jobid] later (once the kick-off RC call returns) via [update].
  Job add({
    required JobType type,
    required String source,
    required String dest,
    int total = 0,
    JobStatus status = JobStatus.running,
  }) {
    final job = Job(
      id: _nextId++,
      type: type,
      source: source,
      dest: dest,
      total: total,
      status: status,
    );
    state = [...state, job];
    return job;
  }

  /// Queues a transfer's dispatch [run] closure for the job with [jobId]. The
  /// closure is invoked (which sets the rclone jobid or marks the job failed)
  /// as soon as a slot is free under the configured concurrency limit.
  void enqueue(int jobId, Future<void> Function() run) {
    _pending.add((jobId: jobId, run: run));
    _pump();
  }

  /// Number of TRANSFER jobs currently dispatched (occupying a transfer slot).
  /// Console commands ([JobType.command]) and archive ops ([JobType.archive]) run
  /// as their own subprocess/stream jobs and must NOT consume a transfer slot (a
  /// read-only `ls` or a user-initiated compress shouldn't stall queued copies).
  int get _runningCount => state
      .where(
        (j) =>
            j.status == JobStatus.running &&
            j.type != JobType.command &&
            j.type != JobType.archive,
      )
      .length;

  /// Public hook to re-evaluate the queue (e.g. after the limit is raised).
  void pumpQueue() => _pump();

  /// Start as many queued dispatches as the concurrency limit allows. A limit
  /// of `0` means unlimited (dispatch everything immediately). While the queue
  /// is paused nothing dispatches — queued jobs wait, running ones finish.
  void _pump() {
    if (ref.read(queuePausedProvider)) return;
    final limit = ref.read(transferConcurrencyProvider);
    while (_pending.isNotEmpty && (limit <= 0 || _runningCount < limit)) {
      final next = _pending.removeAt(0);
      // Claim the slot before the async dispatch so the count is accurate.
      update(next.jobId, status: JobStatus.running);
      // Fire-and-forget: the closure sets jobid or marks the job terminal.
      unawaited(next.run());
    }
  }

  /// Patches mutable fields of the job with [id]. Unspecified fields are kept.
  void update(
    int id, {
    JobStatus? status,
    int? bytes,
    int? total,
    double? speedBps,
    String? error,
    int? jobid,
    String? rcMethod,
    Map<String, dynamic>? rcParams,
    List<TransferItem>? transferring,
    int? work,
  }) {
    state = [
      for (final j in state)
        if (j.id == id)
          j.copyWith(
            status: status,
            bytes: bytes,
            total: total,
            speedBps: speedBps,
            error: error,
            jobid: jobid,
            rcMethod: rcMethod,
            rcParams: rcParams,
            transferring: transferring,
            work: work,
          )
        else
          j,
    ];
  }

  /// Moves the job with [id] into a terminal [status]. For a successful job we
  /// snap the progress bar to 100% by pinning bytes to total. Freeing a slot
  /// pumps the queue so the next pending transfer can start.
  ///
  /// No-op if the job is ALREADY terminal — so a stream that finishes right
  /// after the user hit Stop can't flip a Canceled job back to Done.
  void markDone(int id, JobStatus status, {String? error}) {
    final existing = _byId(id);
    if (existing != null && existing.isFinished) return;
    _cancels.remove(id);
    state = [
      for (final j in state)
        if (j.id == id)
          j.copyWith(
            status: status,
            speedBps: 0,
            error: error,
            bytes: status == JobStatus.success && j.total > 0 ? j.total : null,
          )
        else
          j,
    ];
    _pump();
  }

  /// Drops a single job from the list (also un-queues it if pending).
  void remove(int id) {
    _finishing.remove(id);
    _pending.removeWhere((p) => p.jobId == id);
    state = [
      for (final j in state)
        if (j.id != id) j,
    ];
  }

  /// Drops every job that has reached a terminal state.
  void clearFinished() =>
      clear(const {JobStatus.success, JobStatus.failed, JobStatus.canceled});

  /// Drops every job whose status is in [statuses]. Only terminal statuses are
  /// honoured: a queued or running job is never cleared from here (it would
  /// orphan its pending dispatch or its live rclone job), so passing one is a
  /// no-op for it.
  void clear(Set<JobStatus> statuses) {
    state = [
      for (final j in state)
        if (j.isActive || !statuses.contains(j.status)) j,
    ];
    _finishing.removeWhere((id, _) => _byId(id) == null);
  }

  /// Resets the finished, retryable job [id] for another attempt in the SAME
  /// row (see [Job.forRetry]) and returns the reset job, or null when the job
  /// is gone or not retryable. Because the reset job is queued, a second Retry
  /// click before it finishes is a no-op instead of a duplicate transfer.
  Job? beginRetry(int id) {
    final existing = _byId(id);
    if (existing == null || !existing.canRetry) return null;
    final reset = existing.forRetry();
    state = [
      for (final j in state)
        if (j.id == id) reset else j,
    ];
    return reset;
  }

  /// Cancels a running or queued job: drops it from the pending queue, asks
  /// rclone to stop the async job if it was dispatched, then marks it canceled
  /// locally. Safe to call even if the engine is gone.
  Future<void> stop(int id) async {
    final job = _byId(id);
    if (job == null) return;
    // If it never left the queue, just remove the pending dispatch.
    _pending.removeWhere((p) => p.jobId == id);
    // A registered cancel (e.g. a console command) owns its own teardown +
    // terminal state — invoke it instead of job/stop.
    final hook = _cancels.remove(id);
    if (hook != null) {
      await hook();
      return;
    }
    final client = ref.read(engineControllerProvider).client;
    final jobid = job.jobid;
    if (client != null && jobid != null) {
      try {
        await RcApi(client).job.stop(jobid);
      } catch (_) {
        // Best-effort: the job may have already finished.
      }
    }
    markDone(id, JobStatus.canceled);
  }

  Job? _byId(int id) {
    for (final j in state) {
      if (j.id == id) return j;
    }
    return null;
  }

  /// One poll tick: refresh every running job that has a [Job.jobid].
  Future<void> _poll() async {
    final client = ref.read(engineControllerProvider).client;
    if (client == null) return;
    final running = state.where((j) => j.isRunning && j.jobid != null).toList();
    if (running.isEmpty) return;
    final api = RcApi(client);

    for (final job in running) {
      final jobid = job.jobid!;

      // Live byte counters / speed for this job's group. The group is keyed by
      // the LOCAL job id (plus the attempt number after a retry) — exactly the
      // `_group` the transfer was dispatched with ([Job.statsGroup], see
      // TransferService). It must NOT use the rclone `jobid`: local ids start
      // at 0 and rclone jobids at 1, so an rclone-jobid group would never match
      // and progress would read zero. (`job/status` below correctly takes the
      // rclone jobid.)
      try {
        final stats = await api.core.stats(group: job.statsGroup);
        final bytes = _asInt(stats['bytes']);
        final speed = _asDouble(stats['speed']);
        final items = TransferItem.listFrom(stats['transferring']);
        var total = _asInt(stats['totalBytes']);
        if (total <= 0 && items.isNotEmpty) {
          final sum = items.fold<int>(0, (s, t) => s + t.size);
          if (sum > 0) total = sum;
        }
        update(
          job.id,
          bytes: bytes,
          speedBps: speed,
          total: total > 0 ? total : null,
          transferring: items,
          work: workUnitsFromStats(stats),
        );
      } catch (_) {
        // Stats may be unavailable momentarily; skip this field this tick.
      }

      // Completion check.
      try {
        final status = await api.job.status(jobid);
        final finished = status['finished'] == true;
        if (finished && _ending.add(job.id)) {
          try {
            final success = status['success'] == true;
            final err = status['error'];
            if (success) await _finishing.remove(job.id)?.call();
            markDone(
              job.id,
              success ? JobStatus.success : JobStatus.failed,
              error: (err is String && err.isNotEmpty) ? err : null,
            );
          } finally {
            _ending.remove(job.id);
          }
        }
      } catch (_) {
        // Leave the job running; we'll try again next tick.
      }
    }
  }

  static int _asInt(Object? v) => v is num ? v.toInt() : 0;

  /// The [Job.work] value for one `core/stats` reply: every counter that rises
  /// when rclone does something other than move bytes. Absent keys count as
  /// zero, because older engines do not report `listed`.
  static int workUnitsFromStats(Map<String, dynamic> stats) =>
      _asInt(stats['checks']) +
      _asInt(stats['deletes']) +
      _asInt(stats['deletedDirs']) +
      _asInt(stats['renames']) +
      _asInt(stats['serverSideCopies']) +
      _asInt(stats['serverSideMoves']) +
      _asInt(stats['listed']) +
      _asInt(stats['transfers']);
  static double _asDouble(Object? v) => v is num ? v.toDouble() : 0;
}

final jobsControllerProvider = NotifierProvider<JobsController, List<Job>>(
  JobsController.new,
);

/// Whether the transfer queue is paused: queued jobs hold until resumed;
/// already-running transfers finish normally. Session-only (not persisted —
/// a paused queue surviving a restart would be a confusing trap).
class QueuePaused extends Notifier<bool> {
  @override
  bool build() => false;

  void toggle() {
    state = !state;
    // Resuming may free the whole queue — dispatch immediately.
    if (!state) ref.read(jobsControllerProvider.notifier).pumpQueue();
  }
}

final queuePausedProvider = NotifierProvider<QueuePaused, bool>(
  QueuePaused.new,
);

/// Maximum number of transfers allowed to run at once. `0` means unlimited
/// (every transfer dispatches immediately — the historical behavior). Persisted.
class TransferConcurrency extends Notifier<int> {
  static const _key = 'transfer_concurrency';

  @override
  int build() {
    _load();
    return 0;
  }

  Future<void> _load() async {
    try {
      final p = await SharedPreferences.getInstance();
      state = p.getInt(_key) ?? 0;
    } catch (_) {
      // keep default (unlimited)
    }
  }

  Future<void> set(int value) async {
    final v = value < 0 ? 0 : value;
    state = v;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setInt(_key, v);
    } catch (_) {
      // best-effort
    }
    // A higher limit may free capacity for queued transfers.
    ref.read(jobsControllerProvider.notifier).pumpQueue();
  }
}

final transferConcurrencyProvider = NotifierProvider<TransferConcurrency, int>(
  TransferConcurrency.new,
);

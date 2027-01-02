import 'dart:async';
import 'dart:collection';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../rclone/models/job.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'engine_controller.dart';

/// Owns the list of transfer [Job]s and a SINGLE periodic poller that keeps
/// every running job's progress fresh.
///
/// The poller ticks once a second; for each running job that has an rclone
/// [Job.jobid] it asks `job/status` for completion and `core/stats` for
/// bytes/total/speed. Every RC call is wrapped in try/catch so a transient engine
/// hiccup never tears the timer down. The timer is cancelled in [ref.onDispose].
///
/// Pasting thousands of files makes thousands of jobs, so nothing here may cost
/// more the longer the list is, except telling the listeners. In a list of more
/// than [_calm] jobs they are told [_gap] apart. Reading the provider always
/// gives the list as it is now, and that list goes on changing until they are
/// told: copy it before waiting for something in the middle of it.
class JobsController extends Notifier<List<Job>> {
  Timer? _timer;
  int _nextId = 0;

  // ---- The list ---------------------------------------------------------------

  static const _calm = 100;
  static const _gap = Duration(milliseconds: 250);

  /// The jobs, where each of them is, and how many of them hold a slot.
  List<Job> _jobs = [];
  Map<int, int> _at = {};
  int _slots = 0;

  /// What [state] was last set to here, and whether that is [_jobs] itself
  /// rather than a copy.
  List<Job>? _set;
  bool _live = false;

  /// What the listeners last got.
  List<Job> _told = const [];
  bool _quietly = false;
  Timer? _tellLater;
  final _sinceTold = Stopwatch();

  @override
  bool updateShouldNotify(List<Job> previous, List<Job> next) =>
      !_quietly && super.updateShouldNotify(previous, next);

  /// Console commands ([JobType.command]) and archive ops ([JobType.archive]) run
  /// as their own subprocess/stream jobs and must NOT consume a transfer slot (a
  /// read-only `ls` or a user-initiated compress shouldn't stall queued copies).
  /// A delete ([JobType.delete]) transfers nothing.
  static bool _holdsSlot(Job j) =>
      j.status == JobStatus.running &&
      j.type != JobType.command &&
      j.type != JobType.delete &&
      j.type != JobType.archive;

  /// Takes over a list that was put into [state] from outside.
  void _look() {
    final now = state;
    if (identical(now, _set)) return;
    _take(now);
    _set = _told = now;
  }

  void _take(Iterable<Job> jobs) {
    // A new list: somebody may still be reading the one before.
    _jobs = [...jobs];
    _at = {for (var i = 0; i < _jobs.length; i++) _jobs[i].id: i};
    _slots = _jobs.where(_holdsSlot).length;
    _live = false;
  }

  void _put(Job job) {
    _look();
    final at = _at[job.id];
    if (at == null) return;
    if (_holdsSlot(_jobs[at])) _slots--;
    if (_holdsSlot(job)) _slots++;
    _jobs[at] = job;
    if (job.isFinished) _ends.remove(job.id)?.complete(job);
    _changed();
  }

  void _changed() {
    if (_jobs.length <= _calm ||
        !_sinceTold.isRunning ||
        _sinceTold.elapsed >= _gap) {
      _tell();
      return;
    }
    if (!_live) {
      _setState(UnmodifiableListView(_jobs), quietly: true);
      _live = true;
    }
    _tellLater ??= Timer(_gap - _sinceTold.elapsed, _tell);
  }

  void _tell() {
    _tellLater?.cancel();
    _tellLater = null;
    // They compare with what they got last, not with what was read in between.
    if (!identical(state, _told)) _setState(_told, quietly: true);
    _told = List.unmodifiable(_jobs);
    _live = false;
    _sinceTold
      ..reset()
      ..start();
    _setState(_told);
  }

  void _setState(List<Job> jobs, {bool quietly = false}) {
    _set = jobs;
    _quietly = quietly;
    state = jobs;
    _quietly = false;
    final active = jobs.where((j) => j.isActive).length;
    if (ref.read(activeJobCountProvider) != active) {
      ref.read(activeJobCountProvider.notifier).state = active;
    }
  }

  // ---- The queue --------------------------------------------------------------

  /// Dispatch closures for jobs that are [JobStatus.queued], awaiting a free
  /// transfer slot, first come first served. By the local job id, so a cancel
  /// can drop them.
  final _pending = <int, Future<void> Function()>{};

  /// The jobs that [atOnce] holds back, and those of [_pending] that it doesn't.
  final _many = <int>{};
  final _single = <int>{};
  bool _pumping = false;

  /// How many plain copies and moves are at the engine at once when the user has
  /// set no limit. Each is one engine job of its own. Thousands of them at once
  /// make the engine forget the numbers of the first ones, open as many
  /// connections, and get in each other's way.
  static const atOnce = 100;

  /// Per-job cancel hooks for jobs whose cancellation isn't a plain rclone
  /// `job/stop` — e.g. a console command whose live stream lives in the
  /// ConsoleController. [stop] invokes the hook instead of `job/stop`.
  final Map<int, Future<void> Function()> _cancels = {};

  /// Registers a [cancel] callback owning the teardown of job [jobId] (it should
  /// itself mark the job terminal). Cleared when the job is removed.
  void registerCancel(int jobId, Future<void> Function() cancel) =>
      _cancels[jobId] = cancel;

  final _terminal = <int, void Function(Job)>{};

  /// Runs once when the initial attempt reaches the transfers list as finished.
  void whenTerminal(int id, void Function(Job) finished) =>
      _terminal[id] = finished;

  /// Who waits for a job to be over, by its id. See [endOf].
  final _ends = <int, Completer<Job?>>{};

  /// The job [id] as it is when its present attempt is first over, or null when
  /// it is removed before that. Ask while it runs: the row can be cleared, or
  /// reset for a retry, as soon as it has ended. While it stays, it can still be
  /// corrected ([wasDone]).
  Future<Job?> endOf(int id) {
    final job = jobOf(id);
    if (job == null || job.isFinished) return Future.value(job);
    return (_ends[id] ??= Completer<Job?>()).future;
  }

  final _looks = <int, Future<void>>{};

  /// A stopped job's row can still be corrected ([wasDone]) until [look] is over.
  void lookingInto(int id, Future<void> look) {
    _looks[id] = look;
    unawaited(
      look.whenComplete(() {
        if (identical(_looks[id], look)) _looks.remove(id);
      }),
    );
  }

  /// Over when a Stop has nothing more to correct in the row of job [id].
  Future<void> lookedInto(int id) => _looks[id] ?? Future.value();

  /// Jobs whose cancel hook is running.
  final Set<int> _stopping = {};

  /// Drops a job's cancel hook (its owner has finished/cancelled it).
  void unregisterCancel(int jobId) => _cancels.remove(jobId);

  /// The dispatch closures of all jobs that came through [enqueue], for another
  /// attempt.
  final Map<int, Future<void> Function()> _runs = {};

  /// What is left to do or to check once the engine has ended a job, before the
  /// job counts as over.
  final Map<int, Future<String?> Function(String? error)> _finishing = {};

  /// Which attempt of which job [_finishing] is at.
  final _settling = <(int, int)>{};

  /// Jobs that were done by the time the user pressed Stop.
  final _hurried = <int>{};

  /// Whether the user has pressed Stop for the running job [id], and waits for
  /// what is left to do for it. Looking into things has to end then, and what
  /// that leaves open has to be said.
  bool isHurried(int id) => _hurried.contains(id) || _stopping.contains(id);

  /// Jobs the engine is being asked about, or that are being ended, right now.
  /// The next tick can come before that is over, and must not ask again.
  final Set<int> _asked = {};

  /// Jobs this round of asking has still to come to.
  final _round = Queue<int>();
  int _asking = 0;
  int _ended = 0;
  int _wait = 0;
  Timer? _nextRound;
  bool _disposed = false;

  /// How many jobs are asked about at the same time.
  static const _askAtOnce = 16;

  /// What the engine said about the files of a job: how many it has sent (null
  /// when it does not say), and whether it was ever seen sending one.
  final Map<int, ({int? files, bool seen})> _sent = {};

  /// How many files the engine says job [jobId] has sent in this attempt.
  int? filesSent(int jobId) => _sent[jobId]?.files;

  /// Whether job [jobId] was seen sending something in this attempt.
  bool wasSending(int jobId) => _sent[jobId]?.seen ?? false;

  /// Runs [finish] when the engine has ended job [jobId]. It gets the engine's
  /// error, null after a success, and returns the one the job ends with.
  void onEnded(int jobId, Future<String?> Function(String? error) finish) {
    _finishing[jobId] = finish;
  }

  /// What to add when the engine goes away in the middle of job [jobId].
  void sayWhenCut(int jobId, String what) => _whenCut[jobId] = what;
  final _whenCut = <int, String>{};

  /// The closure job [jobId] was dispatched with, if it came through [enqueue].
  Future<void> Function()? runOf(int jobId) => _runs[jobId];

  @override
  List<Job> build() {
    _disposed = false;
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _poll());
    ref.onDispose(() {
      _disposed = true;
      for (final t in [_timer, _tellLater, _nextRound, ..._resting]) {
        t?.cancel();
      }
      _resting.clear();
      _timer = _tellLater = _nextRound = null;
    });
    ref.listen(engineControllerProvider.select((e) => e.client), (prev, next) {
      if (prev != null && !identical(prev, next)) _engineGone();
    });
    return const [];
  }

  /// Ends every job the engine that has just gone had, or was to get.
  ///
  /// A new engine counts its jobs from 1 again. The old numbers would lead to
  /// jobs of others: a transfer that was cut off would be called done when one of
  /// those is, and Stop would stop the wrong one. Waiting jobs do not go on by
  /// themselves either, because the new engine may have another config, in which
  /// the same names are other remotes.
  void _engineGone() {
    _pending.clear();
    _single.clear();
    _round.clear();
    for (final j in [...state]) {
      final onEngine = j.jobid != null || _runs.containsKey(j.id);
      if (!j.isActive || !onEngine) continue;
      markDone(
        j.id,
        JobStatus.failed,
        error: j.isQueued
            ? 'The engine stopped before this was started.'
            : [
                'The engine stopped before this was finished.',
                ?_whenCut[j.id],
              ].join(' '),
      );
    }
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
    bool inBackground = false,
  }) {
    final job = Job(
      id: _nextId++,
      type: type,
      source: source,
      dest: dest,
      total: total,
      status: status,
      inBackground: inBackground,
    );
    _look();
    _at[job.id] = _jobs.length;
    _jobs.add(job);
    if (_holdsSlot(job)) _slots++;
    _changed();
    return job;
  }

  /// Queues a transfer's dispatch [run] closure for the job with [jobId]. The
  /// closure is invoked (which sets the rclone jobid or marks the job failed)
  /// as soon as a slot is free under the configured concurrency limit. Without a
  /// limit that is at once, or, for one of [many], when fewer than [atOnce] are
  /// running. Another attempt is what the first one was.
  void enqueue(int jobId, Future<void> Function() run, {bool many = false}) {
    _runs[jobId] = run;
    _unqueue(jobId);
    _pending[jobId] = run;
    if (many) _many.add(jobId);
    if (!_many.contains(jobId)) _single.add(jobId);
    _pump();
  }

  Future<void> Function()? _unqueue(int jobId) {
    _single.remove(jobId);
    return _pending.remove(jobId);
  }

  /// Number of TRANSFER jobs currently dispatched (occupying a transfer slot).
  int get _runningCount {
    _look();
    return _slots;
  }

  /// Public hook to re-evaluate the queue (e.g. after the limit is raised).
  void pumpQueue() => _pump();

  /// Start as many queued dispatches as the concurrency limit allows. A limit
  /// of `0` means unlimited (see [atOnce]). While the queue is paused nothing
  /// dispatches — queued jobs wait, running ones finish.
  void _pump() {
    // A dispatch that fails at once ends its job, which leads back here.
    if (_pumping || ref.read(queuePausedProvider)) return;
    final limit = ref.read(transferConcurrencyProvider);
    _pumping = true;
    try {
      while (_pending.isNotEmpty) {
        var id = _pending.keys.first;
        if (limit > 0) {
          if (_runningCount >= limit) break;
        } else if (_runningCount >= atOnce) {
          if (_single.isEmpty) break;
          id = _single.first;
        }
        final run = _unqueue(id)!;
        // Claim the slot before the async dispatch so the count is accurate.
        update(id, status: JobStatus.running);
        // Fire-and-forget: the closure sets jobid or marks the job terminal.
        unawaited(run());
      }
    } finally {
      _pumping = false;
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
    String? notice,
    int? jobid,
    String? rcMethod,
    Map<String, dynamic>? rcParams,
    List<TransferItem>? transferring,
    int? work,
    int? looked,
  }) {
    final job = jobOf(id);
    if (job == null) return;
    _put(
      job.copyWith(
        status: status,
        bytes: bytes,
        total: total,
        speedBps: speedBps,
        error: error,
        notice: notice,
        jobid: jobid,
        rcMethod: rcMethod,
        rcParams: rcParams,
        transferring: transferring,
        work: work,
        looked: looked,
      ),
    );
  }

  /// Moves the job with [id] into a terminal [status]. For a successful job we
  /// snap the progress bar to 100% by pinning bytes to total. Freeing a slot
  /// pumps the queue so the next pending transfer can start.
  ///
  /// No-op if the job is ALREADY terminal — so a stream that finishes right
  /// after the user hit Stop can't flip a Canceled job back to Done.
  void markDone(int id, JobStatus status, {String? error}) {
    final job = jobOf(id);
    if (job != null && job.isFinished) return;
    _cancels.remove(id);
    _whenCut.remove(id);
    _hurried.remove(id);
    if (job != null) {
      _put(
        job.copyWith(
          status: status,
          speedBps: 0,
          error: error,
          bytes: status == JobStatus.success && job.total > 0
              ? job.total
              : null,
        ),
      );
    }
    final callback = _terminal.remove(id);
    final finished = callback == null ? null : jobOf(id);
    if (finished != null) callback!(finished);
    _pump();
  }

  /// Drops a single job from the list (also un-queues it if pending).
  void remove(int id) {
    _ends.remove(id)?.complete(null);
    _finishing.remove(id);
    _runs.remove(id);
    _sent.remove(id);
    _many.remove(id);
    _unqueue(id);
    _look();
    _take(_jobs.where((j) => j.id != id));
    _tell();
  }

  /// Drops every job that has reached a terminal state.
  void clearFinished() =>
      clear(const {JobStatus.success, JobStatus.failed, JobStatus.canceled});

  /// Drops every job whose status is in [statuses]. Only terminal statuses are
  /// honoured: a queued or running job is never cleared from here (it would
  /// orphan its pending dispatch or its live rclone job), so passing one is a
  /// no-op for it.
  void clear(Set<JobStatus> statuses) {
    _look();
    _take(_jobs.where((j) => j.isActive || !statuses.contains(j.status)));
    _finishing.removeWhere((id, _) => !_at.containsKey(id));
    _runs.removeWhere((id, _) => !_at.containsKey(id));
    _sent.removeWhere((id, _) => !_at.containsKey(id));
    _many.retainWhere(_at.containsKey);
    _tell();
  }

  /// Resets the finished, retryable job [id] for another attempt in the SAME
  /// row (see [Job.forRetry]) and returns the reset job, or null when the job
  /// is gone or not retryable. Because the reset job is queued, a second Retry
  /// click before it finishes is a no-op instead of a duplicate transfer.
  Job? beginRetry(int id) {
    final existing = jobOf(id);
    if (existing == null || !existing.canRetry) return null;
    // Of the attempt before; the next one says again what it needs.
    _finishing.remove(id);
    _sent.remove(id);
    final reset = existing.forRetry();
    _put(reset);
    return reset;
  }

  /// Cancels a running or queued job: drops it from the pending queue, asks
  /// rclone to stop the async job if it was dispatched, then marks it canceled
  /// locally. Safe to call even if the engine is gone.
  ///
  /// When the engine has ended it already, the job ends with what is found out
  /// about it: calling it canceled or done would hide that something is missing.
  Future<void> stop(int id) async {
    final job = jobOf(id);
    if (job == null) return;
    // If it never left the queue, just remove the pending dispatch.
    _unqueue(id);
    if (job.isRunning && _settling.contains((id, job.attempts))) {
      _hurried.add(id);
      return;
    }
    // A registered cancel (e.g. a console command) owns its own teardown +
    // terminal state — invoke it instead of job/stop.
    // It stays until the job is over, so that pressing Stop again does not call
    // a job canceled whose owner is still putting things right.
    if (_cancels[id] case final hook?) {
      if (!_stopping.add(id)) return;
      try {
        await hook();
      } finally {
        _stopping.remove(id);
      }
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

  final _resting = <Timer>{};

  /// Waits for [time]. Never ends once the window is closed.
  Future<void> rest(Duration time) {
    final over = Completer<void>();
    late final Timer timer;
    timer = Timer(time, () {
      _resting.remove(timer);
      over.complete();
    });
    _resting.add(timer);
    return over.future;
  }

  /// Attempt [attempt] of job [id] was stopped, but the engine had done all of it
  /// by then. The job ends as if nobody had pressed Stop.
  Future<void> wasDone(int id, int attempt) async {
    final job = jobOf(id);
    if (job == null || job.attempts != attempt) return;
    // Its last numbers are from the middle of it.
    _sent[id] = (files: null, seen: wasSending(id));
    if (job.isRunning) {
      _hurried.add(id);
      if (!_asked.add(id)) return; // It is being ended already.
      try {
        await _end(job, true, '');
      } finally {
        _asked.remove(id);
      }
      return;
    }
    if (job.status != JobStatus.canceled) return;
    final error = await _finishing.remove(id)?.call(null);
    final now = jobOf(id);
    if (now == null || now.attempts != attempt) return;
    if (now.status != JobStatus.canceled) return;
    _put(
      now.copyWith(
        status: error == null ? JobStatus.success : JobStatus.failed,
        error: error,
        bytes: error == null && now.total > 0 ? now.total : null,
      ),
    );
  }

  /// Whether attempt number [attempt] of job [id] is still under way: not
  /// stopped, and not followed by another one.
  bool isUnderWay(int id, int attempt) {
    final job = jobOf(id);
    return job != null && job.isRunning && job.attempts == attempt;
  }

  /// How many transfers the engine is working on.
  int get runningCount => _runningCount;

  /// The job with [id] as it is now, or null when it is gone.
  Job? jobOf(int id) {
    _look();
    final at = _at[id];
    return at == null ? null : _jobs[at];
  }

  /// One poll tick: ask about every running job that has a [Job.jobid]. When the
  /// answers take longer than a tick, the round goes on and no other is started.
  void _poll() {
    _nextRound?.cancel();
    _nextRound = null;
    if (ref.read(engineControllerProvider).client == null) return;
    if (_round.isNotEmpty) return;
    _look();
    _ended = 0;
    _round.addAll([
      for (final j in _jobs)
        if (j.isRunning && j.jobid != null && !_asked.contains(j.id)) j.id,
    ]);
    _askOn();
  }

  void _askOn() {
    if (_disposed) return;
    while (_asking < _askAtOnce && _round.isNotEmpty) {
      final client = ref.read(engineControllerProvider).client;
      final job = jobOf(_round.removeFirst());
      if (client == null || job == null || !job.isRunning) continue;
      if (job.jobid == null || !_asked.add(job.id)) continue;
      _asking++;
      unawaited(_ask(client, job));
    }
    if (_round.isNotEmpty || _asking > 0) return;
    // Small files are over long before the next tick, and others wait for their
    // slots. While nothing ends, the tick is soon enough.
    if (_jobs.length <= _calm || _pending.isEmpty) return;
    _wait = _ended > 0 ? 50 : _wait * 2;
    if (_wait == 0 || _wait >= 1000) return;
    _nextRound ??= Timer(Duration(milliseconds: _wait), _poll);
  }

  Future<void> _ask(RcloneClient client, Job job) async {
    var error = '';
    bool? success;
    try {
      final api = RcApi(client);
      try {
        final status = await api.job.status(job.jobid!);
        if (status['finished'] == true) {
          success = status['success'] == true;
          final said = status['error'];
          if (said is String) error = said;
          // A number from before the end says nothing about the end.
          _sent[job.id] = (files: null, seen: wasSending(job.id));
        }
      } on RcloneException catch (e) {
        // It drops an ended job after a minute, which goes by unasked when the
        // computer sleeps. It won't know it later either, and the job would
        // hold its slot for good. Anything else is asked again next tick.
        if (e.message.contains('job not found')) {
          success = false;
          error =
              'The engine no longer knows how this ended. Look at the '
              'destination to see whether it is complete.';
        }
      } catch (_) {
        // Leave the job running; we'll try again next tick.
      }
      // Live byte counters / speed for this job's group. The group is keyed by
      // the LOCAL job id (plus the attempt number after a retry) — exactly the
      // `_group` the transfer was dispatched with ([Job.statsGroup], see
      // TransferService). It must NOT use the rclone `jobid`: local ids start
      // at 0 and rclone jobids at 1, so an rclone-jobid group would never match
      // and progress would read zero. (`job/status` above correctly takes the
      // rclone jobid.)
      //
      // Asked last, so that an ended job shows its final numbers.
      try {
        if (isUnderWay(job.id, job.attempts)) {
          final stats = await api.core.stats(group: job.statsGroup);
          if (isUnderWay(job.id, job.attempts)) _showStats(job.id, stats);
        }
      } catch (_) {
        // Stats may be unavailable momentarily; skip this field this tick.
      }
    } finally {
      _asking--;
    }
    if (success != null) _ended++;
    _askOn();
    // What there is left to do can take long, and holds nobody up.
    try {
      if (success != null && !_disposed) await _end(job, success, error);
    } catch (_) {
      // It is asked about again.
    } finally {
      _asked.remove(job.id);
    }
  }

  void _showStats(int id, Map<String, dynamic> stats) {
    final items = TransferItem.listFrom(stats['transferring']);
    var total = _asInt(stats['totalBytes']);
    if (total <= 0 && items.isNotEmpty) {
      final sum = items.fold<int>(0, (s, t) => s + t.size);
      if (sum > 0) total = sum;
    }
    final bytes = _asInt(stats['bytes']);
    final files = stats['transfers'];
    _sent[id] = (
      files: files is num ? files.toInt() : null,
      seen: wasSending(id) || bytes > 0 || items.isNotEmpty,
    );
    update(
      id,
      bytes: bytes,
      speedBps: _asDouble(stats['speed']),
      total: total > 0 ? total : null,
      transferring: items,
      work: workUnitsFromStats(stats),
    );
  }

  Future<void> _end(Job job, bool success, String said) async {
    // Stopped, or started again, while this was asked.
    if (!isUnderWay(job.id, job.attempts)) return;
    var err = said.isEmpty ? null : said;
    if (_finishing.remove(job.id) case final finish?) {
      final attempt = (job.id, job.attempts);
      _settling.add(attempt);
      try {
        err = await finish(success ? null : err ?? 'unknown error');
      } finally {
        _settling.remove(attempt);
      }
      success = err == null;
      if (!isUnderWay(job.id, job.attempts)) return;
    }
    markDone(
      job.id,
      success ? JobStatus.success : JobStatus.failed,
      error: err,
    );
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

/// How many jobs are queued or running. Separate from the job list so the
/// engine controller can tell whether a background engine switch would stop
/// one, without depending on [jobsControllerProvider] (which listens to it).
final activeJobCountProvider = StateProvider<int>((_) => 0);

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

/// Keeps finished rclone rc job answers from filling memory after big listings.
///
/// rclone keeps the whole answer of every finished rc call until
/// `JobExpireDuration` is over, and checks that option every
/// `JobExpireInterval`. The desktop engine sets 24 h, because a transfer that
/// ended while the computer slept must still be readable. This class leaves
/// that normal value alone, and now and then shortens the value to 30 s for
/// 45 s so jobs whose answers no one is waiting for are let go.
library;

import 'dart:async';

import 'rclone_client.dart';

/// At 32 MiB of answers received, one sweep starts.
const int kRcJobSweepThresholdBytes = 32 * 1024 * 1024;

/// How long a sweep lowers `JobExpireDuration` to.
const Duration kRcJobSweepShortExpire = Duration(seconds: 30);

/// How long the lowered value stays before it is put back.
const Duration kRcJobSweepWait = Duration(seconds: 45);

/// At most this long a new `_async` call waits for the normal value to be back.
const Duration kRcJobSweepRestoreWait = Duration(seconds: 2);

/// How long to wait after putting the normal value back failed.
const Duration kRcJobSweepRetry = Duration(seconds: 5);

/// The rclone `rc` options block field, sent as an rclone duration string.
const String kRcJobSweepExpireField = 'JobExpireDuration';

/// Methods whose `_async` jobs nobody in the app ever asks the end of.
///
/// `MountController.refreshCache` starts `vfs/refresh` with `_async` and throws
/// the job id away: its answer is empty and never read. A finished job of one
/// of these is safe to let go. For every other `_async` call the caller waits
/// for its end, so its job holds a sweep until `job/status` has seen it
/// finished or gone, or `job/stop` stopped it.
const Set<String> kRcJobSweepFireAndForget = {'vfs/refresh'};

/// One pending `_async` job, from its start until seen finished/gone/stopped.
class _PendingJob {
  const _PendingJob({this.group, required this.fireAndForget});
  final String? group;
  final bool fireAndForget;
}

/// A timer a sweep is waiting on: real in the app, hand-advanced in tests.
abstract interface class RcJobSweepTimer {
  void cancel();
}

/// Schedules sweep timers. Tests pass a fake clock; the app uses [Timer].
abstract interface class RcJobSweepScheduler {
  RcJobSweepTimer schedule(Duration delay, void Function() action);
}

class _TimerJobSweepTimer implements RcJobSweepTimer {
  _TimerJobSweepTimer(this._timer);
  final Timer _timer;
  @override
  void cancel() => _timer.cancel();
}

class _TimerJobSweepScheduler implements RcJobSweepScheduler {
  const _TimerJobSweepScheduler();
  @override
  RcJobSweepTimer schedule(Duration delay, void Function() action) =>
      _TimerJobSweepTimer(Timer(delay, action));
}

/// Sends one rc call without going through the sweep (so its own calls are not
/// counted and cannot start another sweep).
typedef RcJobSweepSend =
    Future<Map<String, dynamic>> Function(
      String method,
      Map<String, dynamic> params,
    );

/// Shortens rclone's finished-job retention now and then, only while it is
/// safe to do so.
///
/// Create one per running engine and [dispose] it when that engine stops.
class RcJobExpirySweep {
  RcJobExpirySweep({
    required RcJobSweepSend send,
    required String? normalExpire,
    bool Function()? sweepsBlocked,
    int thresholdBytes = kRcJobSweepThresholdBytes,
    Duration shortExpire = kRcJobSweepShortExpire,
    Duration wait = kRcJobSweepWait,
    Duration restoreWait = kRcJobSweepRestoreWait,
    Duration retry = kRcJobSweepRetry,
    Set<String> fireAndForget = kRcJobSweepFireAndForget,
    RcJobSweepScheduler scheduler = const _TimerJobSweepScheduler(),
  }) : assert(thresholdBytes > 0),
       assert(shortExpire > Duration.zero),
       assert(wait > Duration.zero),
       assert(restoreWait > Duration.zero),
       assert(retry > Duration.zero),
       // ignore: prefer_initializing_formals
       _send = send,
       // ignore: prefer_initializing_formals
       _normalExpire = normalExpire,
       // ignore: prefer_initializing_formals
       _sweepsBlocked = sweepsBlocked,
       _thresholdBytes = thresholdBytes,
       _shortValue = '${shortExpire.inSeconds}s',
       _wait = wait,
       _restoreWait = restoreWait,
       _retry = retry,
       // ignore: prefer_initializing_formals
       _fireAndForget = fireAndForget,
       // ignore: prefer_initializing_formals
       _scheduler = scheduler;

  final RcJobSweepSend _send;

  /// The value put back after a sweep. Null disables this sweep entirely:
  /// librclone's rclone default is 1m0s, already short, so it needs none.
  final String? _normalExpire;

  /// Whether sweeps must wait now (the Web UI is on: its pages follow their
  /// own jobs).
  final bool Function()? _sweepsBlocked;

  final int _thresholdBytes;
  final String _shortValue;
  final Duration _wait;
  final Duration _restoreWait;
  final Duration _retry;
  final Set<String> _fireAndForget;
  final RcJobSweepScheduler _scheduler;

  /// Bytes of ordinary answers received since the last sweep started.
  int _bytes = 0;

  /// `_async` jobs not yet seen finished/gone by job/status, or stopped.
  final _pending = <int, _PendingJob>{};

  bool _disposed = false;
  bool _sweeping = false;
  bool _shortSet = false;
  bool _restoring = false;
  bool _checkingPending = false;
  bool _earlyRestore = false;
  Completer<void>? _sweepDone;
  RcJobSweepTimer? _waitTimer;
  RcJobSweepTimer? _retryTimer;

  /// Whether this sweep is active at all.
  bool get isEnabled => _normalExpire != null;

  /// True while the shortened value may be set.
  bool get isSweeping => _sweeping;

  /// Bytes counted since the last sweep started.
  int get countedBytes => _bytes;

  /// Number of `_async` jobs still blocking a sweep.
  int get pendingJobs => _pending.length;

  /// Before an ordinary call is sent. Only a new `_async` call during a sweep
  /// waits here: the normal value is put back first, at most [_restoreWait].
  Future<void> beforeCall(String method, Map<String, dynamic> params) async {
    if (!isEnabled || _disposed || params['_async'] != true) return;
    if (!_sweeping) return;
    _requestEarlyRestore();
    final done = _sweepDone;
    if (done == null || done.isCompleted) return;
    final wait = Completer<void>();
    final timer = _scheduler.schedule(_restoreWait, () {
      if (!wait.isCompleted) wait.complete();
    });
    unawaited(
      done.future.then((_) {
        timer.cancel();
        if (!wait.isCompleted) wait.complete();
      }),
    );
    await wait.future;
  }

  /// After a call's answer was received. Never awaits and never throws, so
  /// the call that caused a sweep is not delayed or failed by it.
  void afterCall(
    String method,
    Map<String, dynamic> params, {
    Map<String, dynamic>? body,
    Object? error,
    int bytes = 0,
  }) {
    if (!isEnabled || _disposed) return;
    try {
      var clearedPending = false;
      final int? jobId = _intOf(params['jobid']);
      if (method == 'job/status') {
        if (jobId != null && _pending.containsKey(jobId)) {
          final finished =
              error == null && body != null && body['finished'] == true;
          if (finished || _isJobNotFound(error)) {
            _pending.remove(jobId);
            clearedPending = true;
          }
        }
      } else if (method == 'job/stop') {
        if (jobId != null && _pending.containsKey(jobId)) {
          if (error == null || _isJobNotFound(error)) {
            _pending.remove(jobId);
            clearedPending = true;
          }
        }
      } else if (method == 'job/stopgroup') {
        final group = params['group'];
        if (group is String && (error == null || _isJobNotFound(error))) {
          final before = _pending.length;
          _pending.removeWhere((_, job) => job.group == group);
          if (before > _pending.length) clearedPending = true;
        }
      } else if (params['_async'] == true && error == null && body != null) {
        final started = _intOf(body['jobid']);
        if (started != null) {
          _pending[started] = _PendingJob(
            group: params['_group'] is String
                ? params['_group'] as String
                : null,
            fireAndForget: _fireAndForget.contains(method),
          );
          // It was on its way when the sweep began.
          _requestEarlyRestore();
        }
      }

      if (bytes > 0) _bytes += bytes;

      if (_sweeping && _blockedNow()) {
        _requestEarlyRestore();
      }
      if (clearedPending) {
        // The next answer after the job was seen ended is the first that may
        // start a sweep.
        return;
      }
      unawaited(_maybeSweep());
    } catch (_) {
      // Nothing in the sweep may fail the call that caused it.
    }
  }

  Future<void> _maybeSweep() async {
    if (!isEnabled || _disposed || _sweeping || _checkingPending) return;
    if (_bytes < _thresholdBytes) return;
    if (_blockedNow()) return;

    if (_pending.isNotEmpty) {
      if (_pending.values.any((job) => !job.fireAndForget)) return;
      _checkingPending = true;
      Map<String, dynamic>? listed;
      try {
        listed = await _send('job/list', const <String, dynamic>{});
      } catch (_) {
        // Try again on the next answer; no sweep while it could not be told.
      } finally {
        _checkingPending = false;
      }
      if (listed == null || _disposed) return;
      final rawRunning = listed['runningIds'];
      if (rawRunning is! List) return;
      final running = <int>{for (final id in rawRunning) ?_intOf(id)};
      _pending.removeWhere(
        (id, job) => job.fireAndForget && !running.contains(id),
      );
      if (_pending.isNotEmpty) return;
      if (_bytes < _thresholdBytes || _blockedNow()) return;
    }
    if (_disposed || _sweeping) return;
    unawaited(_startSweep());
  }

  Future<void> _startSweep() async {
    if (!isEnabled || _disposed || _sweeping) return;
    _sweeping = true;
    _shortSet = false;
    _earlyRestore = false;
    _bytes = 0;
    _sweepDone = Completer<void>();
    var failed = false;
    try {
      await _send('options/set', {
        'rc': {kRcJobSweepExpireField: _shortValue},
      });
    } catch (e) {
      if (e is RcloneException && e.statusCode != null) {
        // rclone said no, so nothing was set.
        if (!_disposed) _finishSweep();
        return;
      }
      // An answer that came too late can still have set it: put it back.
      failed = true;
    }
    if (_disposed) return;
    _shortSet = true;
    if (failed || _earlyRestore || _blockedNow()) {
      unawaited(_restore());
      return;
    }
    _waitTimer = _scheduler.schedule(_wait, () {
      _waitTimer = null;
      if (_disposed) return;
      unawaited(_restore());
    });
  }

  void _requestEarlyRestore() {
    if (!_sweeping) return;
    _earlyRestore = true;
    _waitTimer?.cancel();
    _waitTimer = null;
    if (_shortSet && !_restoring) unawaited(_restore());
  }

  Future<void> _restore() async {
    if (_disposed || _restoring || !_sweeping) return;
    _waitTimer?.cancel();
    _waitTimer = null;
    _retryTimer?.cancel();
    _retryTimer = null;
    _restoring = true;
    Object? error;
    try {
      await _send('options/set', {
        'rc': {kRcJobSweepExpireField: _normalExpire!},
      });
    } catch (e) {
      error = e;
    }
    if (_disposed) {
      _restoring = false;
      return;
    }
    _restoring = false;
    if (error == null) {
      _finishSweep();
      return;
    }
    _retryTimer = _scheduler.schedule(_retry, () {
      _retryTimer = null;
      if (_disposed) return;
      unawaited(_restore());
    });
  }

  void _finishSweep() {
    _sweeping = false;
    _shortSet = false;
    _restoring = false;
    _earlyRestore = false;
    _waitTimer?.cancel();
    _waitTimer = null;
    _retryTimer?.cancel();
    _retryTimer = null;
    final done = _sweepDone;
    _sweepDone = null;
    if (done != null && !done.isCompleted) done.complete();
  }

  /// The engine stopped. Nothing is sent any more and no timer survives.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _waitTimer?.cancel();
    _waitTimer = null;
    _retryTimer?.cancel();
    _retryTimer = null;
    _pending.clear();
    _sweeping = false;
    _shortSet = false;
    _restoring = false;
    final done = _sweepDone;
    _sweepDone = null;
    if (done != null && !done.isCompleted) done.complete();
  }

  bool _blockedNow() {
    try {
      return _sweepsBlocked?.call() == true;
    } catch (_) {
      return true;
    }
  }

  static int? _intOf(Object? value) =>
      value is num && value == value.toInt() ? value.toInt() : null;

  static bool _isJobNotFound(Object? error) =>
      error is RcloneException &&
      error.message.toLowerCase().contains('job not found');
}

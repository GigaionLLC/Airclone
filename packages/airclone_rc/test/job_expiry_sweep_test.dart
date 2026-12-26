import 'dart:async';

import 'package:airclone_rc/airclone_rc.dart';
import 'package:test/test.dart';

class _FakeTimer implements RcJobSweepTimer {
  _FakeTimer(this.scheduler, this.due, this.action);
  final _FakeScheduler scheduler;
  final Duration due;
  final void Function() action;
  bool active = true;

  @override
  void cancel() {
    active = false;
    scheduler._timers.remove(this);
  }
}

class _FakeScheduler implements RcJobSweepScheduler {
  Duration now = Duration.zero;
  final List<_FakeTimer> _timers = <_FakeTimer>[];

  int get activeTimers => _timers.where((t) => t.active).length;

  @override
  RcJobSweepTimer schedule(Duration delay, void Function() action) {
    final timer = _FakeTimer(this, now + delay, action);
    _timers.add(timer);
    return timer;
  }

  Future<void> advance(Duration by) async {
    final target = now + by;
    while (true) {
      await _pump();
      final ready = _timers.where((t) => t.active && t.due <= target).toList()
        ..sort((a, b) => a.due.compareTo(b.due));
      if (ready.isEmpty) {
        now = target;
        await _pump();
        return;
      }
      final timer = ready.first;
      now = timer.due;
      timer.active = false;
      _timers.remove(timer);
      timer.action();
      await _pump();
    }
  }
}

Future<void> _pump() async {
  for (var i = 0; i < 6; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

class _FakeSend {
  final calls = <(String, Map<String, dynamic>)>[];
  Future<Map<String, dynamic>> Function(String, Map<String, dynamic>)? handler;

  Future<Map<String, dynamic>> call(
    String method,
    Map<String, dynamic> params,
  ) async {
    calls.add((method, Map<String, dynamic>.from(params)));
    final h = handler;
    if (h != null) return h(method, params);
    return const <String, dynamic>{};
  }

  List<String> get methods => [for (final c in calls) c.$1];

  String? expireOf(int index) {
    final params = calls[index].$2;
    final rc = params['rc'];
    if (rc is! Map) return null;
    return rc['JobExpireDuration'] as String?;
  }
}

RcJobExpirySweep _sweep(
  _FakeSend send,
  _FakeScheduler scheduler, {
  String? normalExpire = '24h',
  bool Function()? blocked,
  Duration wait = const Duration(seconds: 45),
  Duration retry = const Duration(seconds: 5),
  int threshold = kRcJobSweepThresholdBytes,
}) => RcJobExpirySweep(
  send: send.call,
  normalExpire: normalExpire,
  sweepsBlocked: blocked,
  thresholdBytes: threshold,
  wait: wait,
  retry: retry,
  scheduler: scheduler,
);

void main() {
  late _FakeSend send;
  late _FakeScheduler scheduler;
  late RcJobExpirySweep sweep;

  setUp(() {
    send = _FakeSend();
    scheduler = _FakeScheduler();
    sweep = _sweep(send, scheduler);
  });

  tearDown(() => sweep.dispose());

  test('disabled (already short normal value) does nothing', () async {
    final off = _sweep(send, scheduler, normalExpire: null);
    addTearDown(off.dispose);
    await off.beforeCall('sync/copy', const {'_async': true});
    off.afterCall(
      'operations/list',
      const {},
      bytes: kRcJobSweepThresholdBytes,
    );
    await scheduler.advance(const Duration(minutes: 10));
    expect(send.calls, isEmpty);
    expect(off.isEnabled, isFalse);
  });

  test('32 MiB of answers sweeps: 30s now, normal value 45s later', () async {
    sweep.afterCall(
      'operations/list',
      const {},
      bytes: kRcJobSweepThresholdBytes - 1,
    );
    await _pump();
    expect(send.calls, isEmpty);
    expect(sweep.countedBytes, kRcJobSweepThresholdBytes - 1);

    sweep.afterCall('operations/list', const {}, bytes: 1);
    await _pump();
    expect(send.calls.length, 1);
    expect(send.calls.single.$1, 'options/set');
    expect(send.calls.single.$2, {
      'rc': {'JobExpireDuration': '30s'},
    });
    expect(sweep.isSweeping, isTrue);
    expect(sweep.countedBytes, 0);
    expect(scheduler.activeTimers, 1);

    await scheduler.advance(const Duration(seconds: 44));
    expect(send.calls.length, 1);
    expect(sweep.isSweeping, isTrue);

    await scheduler.advance(const Duration(seconds: 1));
    expect(send.calls.length, 2);
    expect(send.calls.last.$2, {
      'rc': {'JobExpireDuration': '24h'},
    });
    expect(sweep.isSweeping, isFalse);
    expect(scheduler.activeTimers, 0);
  });

  test('one sweep at a time; answers during it count for the next', () async {
    sweep.afterCall(
      'operations/list',
      const {},
      bytes: kRcJobSweepThresholdBytes,
    );
    await _pump();
    expect(send.methods, ['options/set']);

    sweep.afterCall(
      'operations/list',
      const {},
      bytes: kRcJobSweepThresholdBytes,
    );
    await _pump();
    expect(send.methods, ['options/set']);
    expect(sweep.countedBytes, kRcJobSweepThresholdBytes);

    await scheduler.advance(const Duration(seconds: 45));
    expect(send.methods, ['options/set', 'options/set']);
    expect(send.expireOf(1), '24h');
    expect(sweep.isSweeping, isFalse);

    sweep.afterCall('core/stats', const {}, bytes: 1);
    await _pump();
    expect(send.methods, ['options/set', 'options/set', 'options/set']);
    expect(send.expireOf(2), '30s');
    expect(sweep.isSweeping, isTrue);
  });

  test(
    'the call that triggers a sweep is not failed or delayed by it',
    () async {
      send.handler = (method, params) async {
        if (method == 'options/set') {
          throw RcloneException(method, 'no options', statusCode: 500);
        }
        return const {};
      };
      expect(
        () => sweep.afterCall(
          'operations/list',
          const {},
          bytes: kRcJobSweepThresholdBytes,
        ),
        returnsNormally,
      );
      await _pump();
      expect(send.methods, ['options/set']);
      expect(sweep.isSweeping, isFalse);
      expect(scheduler.activeTimers, 0);
    },
  );

  test('an _async job holds sweeps until job/status sees it end', () async {
    sweep.afterCall(
      'operations/list',
      const {'_async': true},
      body: const {'jobid': 7},
      bytes: kRcJobSweepThresholdBytes,
    );
    await _pump();
    expect(sweep.pendingJobs, 1);
    expect(send.calls, isEmpty);

    sweep.afterCall(
      'job/status',
      const {'jobid': 7},
      body: const {'finished': false},
    );
    await _pump();
    expect(sweep.pendingJobs, 1);
    expect(send.calls, isEmpty);

    // Finished: this answer is not itself the trigger; the next one is.
    sweep.afterCall(
      'job/status',
      const {'jobid': 7},
      body: const {'finished': true},
      bytes: kRcJobSweepThresholdBytes,
    );
    await _pump();
    expect(sweep.pendingJobs, 0);
    expect(send.calls, isEmpty);
    expect(sweep.isSweeping, isFalse);

    sweep.afterCall('core/stats', const {}, bytes: 1);
    await _pump();
    expect(send.methods, ['options/set']);
    expect(send.expireOf(0), '30s');
  });

  test('job/status job not found and job/stop clear a pending job', () async {
    Future<void> start(int id) async {
      sweep.afterCall(
        'operations/list',
        const {'_async': true},
        body: {'jobid': id},
        bytes: kRcJobSweepThresholdBytes,
      );
      await _pump();
      expect(sweep.pendingJobs, 1);
    }

    await start(1);
    sweep.afterCall('job/status', const {
      'jobid': 1,
    }, error: RcloneException('job/status', 'job not found'));
    await _pump();
    expect(sweep.pendingJobs, 0);
    expect(send.calls, isEmpty);
    sweep.afterCall('core/stats', const {}, bytes: 1);
    await _pump();
    expect(send.methods, ['options/set']);
    await scheduler.advance(const Duration(seconds: 45));

    // Stopped clears too; another error does not.
    sweep.dispose();
    sweep = _sweep(send, scheduler);
    send.calls.clear();
    await start(2);
    sweep.afterCall('job/stop', const {
      'jobid': 2,
    }, error: RcloneException('job/stop', 'boom', statusCode: 500));
    await _pump();
    expect(sweep.pendingJobs, 1);
    sweep.afterCall('job/stop', const {'jobid': 2});
    await _pump();
    expect(sweep.pendingJobs, 0);
    sweep.afterCall('core/stats', const {}, bytes: 1);
    await _pump();
    expect(send.methods, ['options/set']);
    await scheduler.advance(const Duration(seconds: 45));

    sweep.dispose();
    sweep = _sweep(send, scheduler);
    send.calls.clear();
    await start(3);
    sweep.afterCall('job/status', const {
      'jobid': 3,
    }, error: RcloneException('job/status', 'boom', statusCode: 500));
    await _pump();
    expect(sweep.pendingJobs, 1);
    sweep.afterCall('job/status', const {
      'jobid': 3,
    }, error: RcloneException('job/status', 'job not found'));
    await _pump();
    expect(sweep.pendingJobs, 0);
  });

  test(
    'a fire-and-forget _async job is cleared by job/list when not running',
    () async {
      var running = <int>[9];
      send.handler = (method, params) async {
        if (method == 'job/list') return {'runningIds': running};
        return const {};
      };
      sweep.afterCall(
        'vfs/refresh',
        const {'_async': true},
        body: const {'jobid': 9},
        bytes: kRcJobSweepThresholdBytes,
      );
      await _pump();
      expect(sweep.pendingJobs, 1);
      expect(send.methods, ['job/list']);
      expect(sweep.isSweeping, isFalse);

      // Still running: next answer asks once more and still waits.
      sweep.afterCall('core/stats', const {}, bytes: 1);
      await _pump();
      expect(send.methods, ['job/list', 'job/list']);
      expect(sweep.isSweeping, isFalse);

      // No longer running: nobody reads its result, so it no longer blocks.
      running = <int>[];
      sweep.afterCall('core/stats', const {}, bytes: 1);
      await _pump();
      expect(send.methods, ['job/list', 'job/list', 'job/list', 'options/set']);
      expect(send.expireOf(3), '30s');
      expect(sweep.pendingJobs, 0);
      expect(sweep.isSweeping, isTrue);
    },
  );

  test('clearing one pending job still waits for the next answer', () async {
    send.handler = (method, params) async =>
        method == 'job/list' ? {'runningIds': <int>[]} : <String, dynamic>{};
    sweep.afterCall(
      'sync/copy',
      const {'_async': true},
      body: const {'jobid': 7},
      bytes: kRcJobSweepThresholdBytes - 20,
    );
    sweep.afterCall(
      'vfs/refresh',
      const {'_async': true},
      body: const {'jobid': 9},
      bytes: 1,
    );
    await _pump();
    expect(sweep.pendingJobs, 2);
    expect(send.calls, isEmpty);

    // The copy ended; the refresh still holds the sweep, but this answer is
    // still not the one that starts asking/sweeping.
    sweep.afterCall(
      'job/status',
      const {'jobid': 7},
      body: const {'finished': true},
      bytes: kRcJobSweepThresholdBytes - sweep.countedBytes,
    );
    await _pump();
    expect(sweep.pendingJobs, 1);
    expect(send.calls, isEmpty);
    expect(sweep.isSweeping, isFalse);

    // The next answer asks what is running, finds the refresh done, and sweeps.
    sweep.afterCall('core/stats', const {}, bytes: 1);
    await _pump();
    expect(send.methods, ['job/list', 'options/set']);
    expect(sweep.pendingJobs, 0);
    expect(sweep.isSweeping, isTrue);
  });

  test('a polled _async job is not cleared by job/list', () async {
    send.handler = (method, params) async {
      if (method == 'job/list') return {'runningIds': <int>[]};
      return const {};
    };
    sweep.afterCall(
      'sync/copy',
      const {'_async': true},
      body: const {'jobid': 4},
      bytes: kRcJobSweepThresholdBytes,
    );
    await _pump();
    sweep.afterCall('core/stats', const {}, bytes: 1);
    await _pump();
    expect(send.methods, isEmpty);
    expect(sweep.pendingJobs, 1);
  });

  test('a fire-and-forget job stays blocked if job/list fails', () async {
    var fail = true;
    send.handler = (method, params) async {
      if (method == 'job/list' && fail) throw StateError('engine busy');
      return const {'runningIds': <int>[]};
    };
    sweep.afterCall(
      'vfs/refresh',
      const {'_async': true},
      body: const {'jobid': 9},
      bytes: kRcJobSweepThresholdBytes,
    );
    await _pump();
    expect(sweep.pendingJobs, 1);
    expect(sweep.isSweeping, isFalse);
    fail = false;
    sweep.afterCall('core/stats', const {}, bytes: 1);
    await _pump();
    expect(sweep.pendingJobs, 0);
    expect(sweep.isSweeping, isTrue);
  });

  test(
    'a new _async call during a sweep puts the normal value back first',
    () async {
      sweep.afterCall(
        'operations/list',
        const {},
        bytes: kRcJobSweepThresholdBytes,
      );
      await _pump();
      expect(send.methods, ['options/set']);
      expect(send.expireOf(0), '30s');

      await sweep.beforeCall('sync/copy', const {'_async': true});
      await _pump();
      expect(send.methods, ['options/set', 'options/set']);
      expect(send.expireOf(1), '24h');
      expect(sweep.isSweeping, isFalse);
      expect(scheduler.activeTimers, 0);
    },
  );

  test('a new _async call waits at most 2 s for a slow restore', () async {
    final restore = Completer<Map<String, dynamic>>();
    send.handler = (method, params) async {
      if (method == 'options/set' &&
          send.expireOf(send.calls.length - 1) == '24h') {
        return restore.future;
      }
      return const {};
    };
    sweep.afterCall(
      'operations/list',
      const {},
      bytes: kRcJobSweepThresholdBytes,
    );
    await _pump();
    var proceeded = false;
    final waiting = sweep
        .beforeCall('sync/copy', const {'_async': true})
        .then((_) => proceeded = true);
    await _pump();
    expect(send.methods, ['options/set', 'options/set']);
    expect(proceeded, isFalse);
    await scheduler.advance(const Duration(seconds: 2));
    await waiting;
    expect(proceeded, isTrue);
    expect(sweep.isSweeping, isTrue);

    restore.complete(const {});
    await _pump();
    expect(sweep.isSweeping, isFalse);
  });

  test('non-async calls never wait for a sweep', () async {
    final restore = Completer<Map<String, dynamic>>();
    send.handler = (method, params) async {
      if (method == 'options/set' &&
          send.expireOf(send.calls.length - 1) == '24h') {
        return restore.future;
      }
      return const {};
    };
    sweep.afterCall(
      'operations/list',
      const {},
      bytes: kRcJobSweepThresholdBytes,
    );
    await _pump();
    var proceeded = false;
    sweep.beforeCall('operations/list', const {}).then((_) => proceeded = true);
    await _pump();
    expect(proceeded, isTrue);
    restore.complete(const {});
    await _pump();
  });

  test('setting back is retried while the engine lives', () async {
    var failures = 2;
    send.handler = (method, params) async {
      if (method == 'options/set' && failures > 0) {
        final index = send.calls.length - 1;
        if (send.expireOf(index) == '24h') {
          failures--;
          throw StateError('nope');
        }
      }
      return const {};
    };
    sweep.afterCall(
      'operations/list',
      const {},
      bytes: kRcJobSweepThresholdBytes,
    );
    await _pump();
    await scheduler.advance(const Duration(seconds: 45));
    expect(send.methods.length, 2);
    expect(sweep.isSweeping, isTrue);
    expect(scheduler.activeTimers, 1);

    await scheduler.advance(const Duration(seconds: 5));
    expect(send.methods.length, 3);
    expect(sweep.isSweeping, isTrue);
    expect(scheduler.activeTimers, 1);

    await scheduler.advance(const Duration(seconds: 5));
    expect(send.methods.length, 4);
    expect(send.expireOf(3), '24h');
    expect(sweep.isSweeping, isFalse);
    expect(scheduler.activeTimers, 0);
  });

  test(
    'no sweep while the Web UI is on; one starts after it goes off',
    () async {
      var blocked = true;
      final s = _sweep(send, scheduler, blocked: () => blocked);
      addTearDown(s.dispose);
      s.afterCall(
        'operations/list',
        const {},
        bytes: kRcJobSweepThresholdBytes,
      );
      await _pump();
      expect(send.calls, isEmpty);
      expect(s.isSweeping, isFalse);

      blocked = false;
      s.afterCall('core/stats', const {}, bytes: 1);
      await _pump();
      expect(send.methods, ['options/set']);
      expect(send.expireOf(0), '30s');
      expect(s.isSweeping, isTrue);
    },
  );

  test(
    'the Web UI turning on during a sweep puts the normal value back',
    () async {
      var blocked = false;
      final s = _sweep(send, scheduler, blocked: () => blocked);
      addTearDown(s.dispose);
      s.afterCall(
        'operations/list',
        const {},
        bytes: kRcJobSweepThresholdBytes,
      );
      await _pump();
      expect(send.methods, ['options/set']);
      blocked = true;
      s.afterCall('core/stats', const {}, bytes: 1);
      await _pump();
      expect(send.methods, ['options/set', 'options/set']);
      expect(send.expireOf(1), '24h');
      expect(s.isSweeping, isFalse);
    },
  );

  test('a lowered value that may have arrived is put back', () async {
    var first = true;
    send.handler = (method, _) async {
      if (first) {
        first = false;
        throw RcloneException(method, 'transport error: too late');
      }
      return const {};
    };
    sweep.afterCall(
      'operations/list',
      const {},
      bytes: kRcJobSweepThresholdBytes,
    );
    await _pump();
    expect(send.expireOf(0), '30s');
    expect(send.expireOf(1), '24h');
    expect(sweep.isSweeping, isFalse);
  });

  test('a job that was on its way when the sweep began ends it', () async {
    const copy = {'_async': true};
    await sweep.beforeCall('sync/copy', copy);
    sweep.afterCall(
      'operations/list',
      const {},
      bytes: kRcJobSweepThresholdBytes,
    );
    await _pump();
    expect(sweep.isSweeping, isTrue);
    sweep.afterCall('sync/copy', copy, body: const {'jobid': 7}, bytes: 1);
    await _pump();
    expect(send.expireOf(1), '24h');
    expect(sweep.isSweeping, isFalse);
    expect(sweep.pendingJobs, 1);
  });

  test('no sweep when it cannot be told whether one may run', () async {
    final unsure = _sweep(send, scheduler, blocked: () => throw StateError(''));
    addTearDown(unsure.dispose);
    unsure.afterCall('x', const {}, bytes: kRcJobSweepThresholdBytes);
    await _pump();
    expect(send.calls, isEmpty);
  });

  test('dispose ends timers and retries; no call after it', () async {
    send.handler = (method, params) async {
      if (method == 'options/set' &&
          send.expireOf(send.calls.length - 1) == '24h') {
        throw StateError('nope');
      }
      return const {};
    };
    sweep.afterCall(
      'operations/list',
      const {},
      bytes: kRcJobSweepThresholdBytes,
    );
    await _pump();
    await scheduler.advance(const Duration(seconds: 45));
    expect(send.methods.length, 2);
    expect(scheduler.activeTimers, 1);

    sweep.dispose();
    expect(scheduler.activeTimers, 0);
    final before = send.calls.length;
    await scheduler.advance(const Duration(minutes: 10));
    expect(send.calls.length, before);

    // A waiting async call is let go on dispose too.
    final pending = _sweep(send, scheduler);
    addTearDown(pending.dispose);
    send.calls.clear();
    send.handler = null;
    pending.afterCall(
      'operations/list',
      const {},
      bytes: kRcJobSweepThresholdBytes,
    );
    await _pump();
    final waiting = pending.beforeCall('sync/copy', const {'_async': true});
    await _pump();
    pending.dispose();
    await waiting.timeout(const Duration(milliseconds: 100));
    expect(scheduler.activeTimers, 0);
  });

  test('dispose during the 45 s wait sends no restore later', () async {
    sweep.afterCall(
      'operations/list',
      const {},
      bytes: kRcJobSweepThresholdBytes,
    );
    await _pump();
    expect(send.methods, ['options/set']);
    sweep.dispose();
    expect(scheduler.activeTimers, 0);
    await scheduler.advance(const Duration(minutes: 10));
    expect(send.methods, ['options/set']);
  });
}

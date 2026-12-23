import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'host_platform.dart';

/// One tile's claim on the pictures it is showing.
///
/// A tile takes a want when it starts loading, passes it to every attempt, and
/// calls [release] when it is disposed or moves on to another file. Work that
/// has not started yet and that nobody wants any more never starts.
///
/// The want also holds the tile's place in the line, so a retry goes back to
/// where the tile was and does not jump ahead of tiles that came later.
class ThumbWant {
  ThumbWant._(this._batch, this._order);

  final int _batch;
  final int _order;
  final _jobs = <_Job<Object>>{};
  bool _released = false;

  bool get released => _released;

  void release() {
    if (_released) return;
    _released = true;
    for (final job in _jobs.toList()) {
      job.wants.remove(this);
      job.dropIfWaiting();
      if (!job.wanted) job.turn?.onUnwanted?.call();
    }
    _jobs.clear();
  }

  /// Negative when this want is served before [other]: the newest batch first,
  /// and inside a batch in the order the tiles were built (top to bottom).
  int _compareTo(ThumbWant other) => _batch != other._batch
      ? other._batch.compareTo(_batch)
      : _order.compareTo(other._order);
}

/// A limit on how much of one kind of work runs at the same time.
class ThumbGate {
  ThumbGate(this.slots);

  final int slots;
  int _busy = 0;
  final _waiting = <_Job<Object>, Completer<bool>>{};

  /// True once [job] holds a slot; false if it was dropped while waiting.
  Future<bool> _enter(_Job<Object> job) {
    if (_busy < slots) {
      _busy++;
      return Future.value(true);
    }
    return (_waiting[job] = Completer<bool>()).future;
  }

  /// Hands the slot straight to the next job in line, so a job arriving in
  /// between cannot take it and push the count over [slots].
  void _leave() {
    _Job<Object>? next;
    for (final job in _waiting.keys) {
      if (next == null || job.compareTo(next) < 0) next = job;
    }
    if (next == null) {
      _busy--;
    } else {
      _waiting.remove(next)!.complete(true);
    }
  }

  bool _drop(_Job<Object> job) {
    final waiting = _waiting.remove(job);
    waiting?.complete(false);
    return waiting != null;
  }
}

/// Held by work while it runs: whether anybody still waits for it.
class ThumbTurn {
  ThumbTurn._(this._job);
  final _Job<Object> _job;

  /// Called when the last want is released while the work runs. The work may
  /// go on; to stop it has to ask [call] first.
  void Function()? onUnwanted;

  /// Whether to go on. Once this answers false the work is on its own and
  /// should return null: a tile that asks again starts it anew.
  bool call() {
    // In the same step as deciding to stop, so that a tile asking again right
    // after starts a new job and does not join one about to answer null.
    if (!_job.wanted) _job.queue._forget(_job);
    return _job.wanted;
  }
}

class _Job<T extends Object> {
  _Job(this.queue, this.key, this.seq);

  final ThumbQueue queue;
  final String key;
  final int seq;
  final done = Completer<T?>();
  final wants = <ThumbWant>{};

  /// Asked for by something that is not a tile and has no want. It is
  /// never dropped, and it waits behind everything that is on screen.
  bool background = false;

  /// Set while the work runs.
  ThumbTurn? turn;

  /// The gate this job is waiting at, if it is waiting.
  ThumbGate? gate;

  bool get wanted => background || wants.isNotEmpty;

  void join(ThumbWant? want) {
    if (want == null) {
      background = true;
    } else {
      wants.add(want);
      want._jobs.add(this);
    }
  }

  void dropIfWaiting() {
    if (!wanted && (gate?._drop(this) ?? false)) queue._forget(this);
  }

  ThumbWant? get _best {
    ThumbWant? best;
    for (final w in wants) {
      if (best == null || w._compareTo(best) < 0) best = w;
    }
    return best;
  }

  int compareTo(_Job<Object> other) {
    final a = _best;
    final b = other._best;
    if (a == null && b == null) return seq.compareTo(other.seq);
    if (a == null) return 1;
    if (b == null) return -1;
    return a._compareTo(b);
  }
}

/// The limits of one place: a remote, or this computer. Each place has its own,
/// so that a remote that hangs only holds up itself.
class ThumbPlace {
  /// Everything that reads file bytes, whatever it draws from them.
  final files = ThumbGate(4);

  /// Folder covers: each lists a folder first.
  final folders = ThumbGate(3);
}

/// The one line that file thumbnails and folder covers wait in.
///
/// What is on screen now goes first, work nobody wants any more is dropped
/// before it starts, and the same key is never worked on twice at once.
class ThumbQueue {
  /// All work together.
  final all = ThumbGate(8);

  /// Video keyframes are FAR heavier than image decodes: each one spins up a
  /// whole libmpv player that streams and decodes real media. On a phone,
  /// several of those at once starve the player the user is actually watching
  /// (the reason cloud video previews felt unreliable on Android), so mobile
  /// captures them strictly one at a time. Desktop can afford two.
  ///
  /// Android is the exception now that it uses the platform frame grabber
  /// instead of libmpv: nothing there competes with playback, so a folder of
  /// videos doesn't have to fill in single file.
  final video = ThumbGate(HostPlatform.isIOS ? 1 : 2);

  final _places = <String, ThumbPlace>{};

  /// The gates of one job in [place], in the order every job takes them. With
  /// one order for all, no two jobs can wait for each other.
  List<ThumbGate> gates(
    String place, {
    bool video = false,
    bool folder = false,
  }) {
    final own = _places.putIfAbsent(place, ThumbPlace.new);
    return [if (video) this.video, if (folder) own.folders, own.files, all];
  }

  final _jobs = <String, _Job<Object>>{};

  /// How much work is under way, waiting in line not counted.
  @visibleForTesting
  int get running => _running;
  int _running = 0;

  int _batch = 0;
  bool _batchOpen = false;
  int _count = 0;

  /// A new want, placed ahead of every earlier one. Wants taken in one go (the
  /// tiles built in one frame) form a batch and keep their order inside it, so
  /// a screen fills from the top instead of from the bottom.
  ///
  /// With [last] it waits behind everything on screen: for loading a folder that
  /// nobody is looking at yet.
  ThumbWant want({bool last = false}) {
    if (last) return ThumbWant._(0, _count++);
    if (!_batchOpen) {
      _batchOpen = true;
      _batch++;
      scheduleMicrotask(() => _batchOpen = false);
    }
    return ThumbWant._(_batch, _count++);
  }

  /// Runs [work] once it holds a slot in each of [gates], taken in the order
  /// given: see [gates].
  ///
  /// A second call for a [key] already queued or running shares its result.
  /// Null means the work failed, or was dropped because every want was
  /// released. [work] gets a [ThumbTurn] that tells it when nobody is waiting any
  /// more.
  Future<T?> run<T extends Object>(
    String key, {
    required List<ThumbGate> gates,
    required Future<T?> Function(ThumbTurn turn) work,
    ThumbWant? want,
  }) {
    if (want != null && want._released) return Future.value();
    final existing = _jobs[key];
    if (existing != null) {
      existing.join(want);
      return existing.done.future.then((v) => v as T?);
    }
    final job = _Job<T>(this, key, _count++)..join(want);
    _jobs[key] = job;
    unawaited(_run(job, gates, work));
    return job.done.future;
  }

  Future<void> _run<T extends Object>(
    _Job<T> job,
    List<ThumbGate> gates,
    Future<T?> Function(ThumbTurn turn) work,
  ) async {
    final held = <ThumbGate>[];
    final turn = ThumbTurn._(job);

    T? result;
    try {
      for (final gate in gates) {
        job.gate = gate;
        final entered = await gate._enter(job);
        job.gate = null;
        if (!entered) return;
        held.add(gate);
        if (!turn()) return;
      }
      job.turn = turn;
      _running++;
      try {
        result = await work(turn);
      } finally {
        _running--;
      }
    } catch (_) {
      // A thumbnail that fails is a tile that keeps its icon.
    } finally {
      job.turn = null;
      for (final gate in held.reversed) {
        gate._leave();
      }
      _forget(job);
      for (final w in job.wants) {
        w._jobs.remove(job);
      }
      job.done.complete(result);
    }
  }

  void _forget(_Job<Object> job) {
    if (identical(_jobs[job.key], job)) _jobs.remove(job.key);
  }
}

/// The app's one [ThumbQueue].
final thumbQueueProvider = Provider<ThumbQueue>((ref) => ThumbQueue());

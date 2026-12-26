import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../rclone/models/remote.dart';
import '../rclone/models/job.dart';
import 'cloud_placeholder.dart';
import 'engine_controller.dart';
import 'file_ops.dart';
import 'folder_size_result.dart';
import 'folder_size_worker.dart';
import 'host_platform.dart';
import 'jobs_controller.dart';
import 'mount_controller.dart';

typedef FolderSizeAddress = ({Remote remote, String path});

class AutomaticFolderSizes extends Notifier<bool?> {
  static const _key = 'auto_local_folder_sizes';

  @override
  bool? build() {
    unawaited(_load());
    return null;
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      state ??= prefs.getBool(_key) ?? true;
    } catch (_) {
      state ??= true;
    }
  }

  Future<void> set(bool enabled) async {
    state = enabled;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_key, enabled);
    } catch (_) {
      // A preference that cannot be saved still works for this window.
    }
  }
}

final automaticFolderSizesProvider =
    NotifierProvider<AutomaticFolderSizes, bool?>(AutomaticFolderSizes.new);

class FolderSizes extends Notifier<Map<FolderSizeAddress, FolderMeasure>> {
  final _visible = <Object, (FolderSizeAddress, bool Function())>{};
  final _attempted = <FolderSizeAddress>{};
  final _manual = <_Count>[];
  _Count? _work;
  bool _foreground = true;
  bool _disposed = false;

  @override
  Map<FolderSizeAddress, FolderMeasure> build() {
    final life = AppLifecycleListener(
      onStateChange: (value) {
        _foreground = _seen(value);
        _pauseOrPump();
      },
    );
    final phase = WidgetsBinding.instance.lifecycleState;
    _foreground = phase == null || _seen(phase);
    ref.onDispose(() {
      _disposed = true;
      life.dispose();
      _work?.cancel();
      for (final work in _manual) {
        work.cancel();
        work.done.complete();
      }
    });
    ref.listen(automaticFolderSizesProvider, (_, _) => _pauseOrPump());
    ref.listen(engineControllerProvider.select((e) => e.client), (old, next) {
      if (!identical(old, next)) {
        _work?.cancel();
        for (final batch in ref.read(folderSizeBatchesProvider).values) {
          batch.stopped = true;
        }
        _dropQueued((_) => true);
        _attempted.clear();
        state = const {};
      }
    });
    return const {};
  }

  /// A window without the focus is still looked at; a hidden one is not.
  static bool _seen(AppLifecycleState state) =>
      state == AppLifecycleState.resumed || state == AppLifecycleState.inactive;

  bool get _canScan =>
      HostPlatform.isDesktop &&
      _foreground &&
      ref.read(automaticFolderSizesProvider) == true &&
      !_transferring;

  /// Not made just to be asked: without the list of jobs nothing runs.
  bool get _transferring =>
      ref.exists(jobsControllerProvider) &&
      ref.read(jobsControllerProvider).any((j) => j.isRunning);

  /// A transfer began or ended; see [_canScan].
  void transfersChanged() => _pauseOrPump();

  void _pauseOrPump() {
    if (_work?.automatic == true && !_canScan) _work!.cancel();
    _pump();
  }

  bool _visibilityPending = false;

  void visible(
    Object owner,
    FolderSizeAddress at, {
    required bool Function() inView,
  }) {
    _visible[owner] = (at, inView);
    if (_visibilityPending) return;
    _visibilityPending = true;
    scheduleMicrotask(() {
      _visibilityPending = false;
      _pump();
    });
  }

  void hidden(Object owner) {
    final removed = _visible.remove(owner)?.$1;
    final work = _work;
    if (work != null &&
        work.automatic &&
        work.at == removed &&
        !_visible.values.any((row) => row.$1 == removed)) {
      work.cancel();
    }
  }

  void calculate(FolderSizeAddress at) {
    if (ref.read(folderSizeBusyProvider).contains(at)) {
      stop(at);
      return;
    }
    _queue(at);
  }

  Future<void> calculateAll(
    FolderSizeAddress parent,
    Iterable<FolderSizeAddress> folders,
  ) async {
    final batches = ref.read(folderSizeBatchesProvider.notifier);
    if (batches.state[parent] case final running?) {
      running.stopped = true;
      if (running.current case final work?) {
        if (identical(work, _work)) work.cancel();
        _dropQueued((queued) => identical(queued, work));
      }
      batches.state = {...batches.state}..remove(parent);
      return;
    }
    final batch = _Batch();
    batches.state = {...batches.state, parent: batch};
    for (final at in folders.toSet()) {
      if (_disposed || batch.stopped) break;
      if (!state.containsKey(at)) {
        final work = _queue(at);
        batch.current = work;
        await work.done.future;
      }
    }
    if (!_disposed && identical(batches.state[parent], batch)) {
      batches.state = {...batches.state}..remove(parent);
    }
  }

  _Count _queue(FolderSizeAddress at) {
    final active = _work;
    if (active != null && !active.automatic && active.at == at) return active;
    for (final waiting in _manual) {
      if (waiting.at == at) return waiting;
    }
    final work = _Count(at, automatic: false);
    _manual.add(work);
    if (active?.automatic == true) active!.cancel();
    _notifyWork();
    _pump();
    return work;
  }

  void _dropQueued(bool Function(_Count work) remove) {
    _manual.removeWhere((work) {
      if (!remove(work)) return false;
      work.cancel();
      work.done.complete();
      return true;
    });
    _notifyWork();
  }

  void stop(FolderSizeAddress at) {
    _dropQueued((work) => work.at == at);
    if (_work?.at == at) _work!.cancel();
  }

  void _notifyWork() {
    if (_disposed) return;
    // Only what was asked for shows that it runs. A background count is silent:
    // a sign turning in row after row would keep the whole window drawing.
    ref.read(folderSizeBusyProvider.notifier).state = {
      if (_work case final work? when !work.automatic) work.at,
      for (final work in _manual) work.at,
    };
  }

  /// A change to a folder can affect both its members and their total in
  /// every ancestor. Refreshes and mutations use this same rule.
  void invalidate(String fs, String path) {
    bool touches(FolderSizeAddress at) {
      if (fs != at.remote.fs) return false;
      return path.isEmpty ||
          at.path.isEmpty ||
          path == at.path ||
          path.startsWith('${at.path}/') ||
          at.path.startsWith('$path/');
    }

    if (state.keys.any(touches)) {
      state = {
        for (final e in state.entries)
          if (!touches(e.key)) e.key: e.value,
      };
    }
    _attempted.removeWhere(touches);
    if (_work case final work? when touches(work.at)) work.cancel();
    for (final MapEntry(:key, :value)
        in ref.read(folderSizeBatchesProvider).entries) {
      if (touches(key)) value.stopped = true;
    }
    _dropQueued((work) => touches(work.at));
  }

  void jobsChanged(Iterable<Job> finished) {
    final locations = {
      for (final at in [
        ...state.keys,
        ..._attempted,
        ..._visible.values.map((row) => row.$1),
      ])
        at.remote.fs,
      if (_work != null) _work!.at.remote.fs,
      for (final work in _manual) work.at.remote.fs,
    };
    for (final job in finished) {
      if (job.type == JobType.command || job.type == JobType.download) continue;
      final params = job.rcParams;
      if (params == null) continue;
      for (final (fsKey, pathKey) in [
        ('dstFs', 'dstRemote'),
        if (job.type == JobType.move) ('srcFs', 'srcRemote'),
        if (job.type == JobType.delete || job.type == JobType.archive)
          ('fs', 'remote'),
      ]) {
        final target = params[fsKey];
        if (target is! String) continue;
        final path = (params[pathKey] as String?) ?? '';
        for (final fs in locations) {
          if (target == fs) {
            invalidate(fs, path);
          } else {
            final prefix = fs.endsWith('/') || fs.endsWith(':') ? fs : '$fs/';
            if (!target.startsWith(prefix)) continue;
            var path = target.substring(prefix.length);
            if (path.endsWith('/')) path = path.substring(0, path.length - 1);
            invalidate(fs, path);
          }
        }
      }
    }
  }

  Map<String, int> known(Remote remote) => {
    for (final MapEntry(key: at, value: size) in state.entries)
      if (at.remote.fs == remote.fs && !size.incomplete) at.path: size.bytes,
  };

  void _pump() {
    if (_disposed || _work != null) return;
    if (_manual.isNotEmpty) {
      unawaited(_run(_manual.removeAt(0)));
      return;
    }
    if (!_canScan) return;
    // Asked now and not when the row was built: rows built ahead of a scroll
    // are in view by the time their turn comes.
    final open = [
      for (final (at, inView) in _visible.values)
        if (!state.containsKey(at) &&
            !_attempted.contains(at) &&
            at.remote.isDisk)
          (at, inView()),
    ];
    final candidates = [
      for (final (at, inView) in open)
        if (inView) at,
      for (final (at, inView) in open)
        if (!inView) at,
    ];
    for (final at in candidates) {
      final path = localAbsolutePath(at.remote, at.path);
      if (path == null) continue;
      unawaited(_run(_Count(at, automatic: true), local: path));
      return;
    }
  }

  Future<void> _run(_Count work, {String? local}) async {
    _work = work;
    _notifyWork();
    final at = work.at;
    try {
      final FolderMeasure? measured;
      if (local != null) {
        final slash = at.path.lastIndexOf('/');
        final parent = localAbsolutePath(
          at.remote,
          slash < 0 ? '' : at.path.substring(0, slash),
        );
        final mounts = ref.exists(mountControllerProvider)
            ? ref
                  .read(mountControllerProvider)
                  .map((m) => m.mountPoint)
                  .toList()
            : const <String>[];
        measured = parent == null
            ? null
            : await measureLocalFolder(
                local,
                parent,
                mounts,
                stopped: work.stopped.future,
              );
      } else {
        final (count, bytes, :sizeless) = await ref
            .read(fileOpsProvider)
            .folderSize(folderFs(at.remote, at.path), job: work.job);
        measured = (
          bytes: bytes < 0 ? 0 : bytes,
          entries: count,
          incomplete: bytes < 0 || sizeless > 0,
        );
      }
      if (!_disposed && !work.stopped.isCompleted) {
        if (measured != null) state = {...state, at: measured};
        if (local != null) _attempted.add(at);
      }
    } catch (_) {
      if (!_disposed && !work.stopped.isCompleted) {
        if (local != null) {
          _attempted.add(at);
        } else {
          state = {...state, at: (bytes: 0, entries: -1, incomplete: true)};
        }
      }
    } finally {
      _work = null;
      work.done.complete();
      _notifyWork();
      _pump();
    }
  }
}

class _Count {
  _Count(this.at, {required this.automatic});
  final FolderSizeAddress at;
  final bool automatic;
  final job = CompareJob();
  final stopped = Completer<void>();
  final done = Completer<void>();

  void cancel() {
    if (!stopped.isCompleted) {
      stopped.complete();
      if (!automatic) unawaited(job.cancel());
    }
  }
}

final folderSizesProvider =
    NotifierProvider<FolderSizes, Map<FolderSizeAddress, FolderMeasure>>(
      FolderSizes.new,
    );

final folderSizeBusyProvider = StateProvider<Set<FolderSizeAddress>>(
  (_) => const {},
);

class _Batch {
  _Count? current;
  bool stopped = false;
}

final folderSizeBatchesProvider = StateProvider<Map<FolderSizeAddress, _Batch>>(
  (_) => const {},
);

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:airclone_rc/airclone_rc.dart';
import '../rclone/models/mount_options.dart';
import 'engine_controller.dart';
import 'host_platform.dart';
import 'mount_policy.dart';

/// The mount implementations the engine supports (`mount/types`). EMPTY on
/// Windows means WinFsp isn't installed — the UI then guides the user to it.
final mountTypesProvider = FutureProvider<List<String>>((ref) async {
  final client = ref.read(engineControllerProvider).client;
  if (client == null) return const [];
  try {
    // Awaited, not returned: an un-awaited future escapes this try block,
    // and the empty-list fallback below is the whole point of it.
    return await RcApi(client).mount.types();
  } catch (_) {
    return const [];
  }
});

/// Manages `rclone mount` instances (mount remotes as Windows drives/folders).
/// `mount/listmounts` is the source of truth (polled every 2s, mirroring
/// [ServeController]); nothing is persisted, so mounts never auto-resurrect.
class MountController extends Notifier<List<MountInfo>> {
  Timer? _timer;

  @override
  List<MountInfo> build() {
    _timer = Timer.periodic(const Duration(seconds: 2), (_) => _poll());
    ref.onDispose(() => _timer?.cancel());
    return const [];
  }

  Future<void> _poll() async {
    final client = ref.read(engineControllerProvider).client;
    if (client == null) return;
    try {
      state = await RcApi(client).mount.listMounts();
    } catch (_) {
      // keep last good snapshot
    }
  }

  /// Mounts [fs] at [mountPoint] (`*` = auto-assign a free drive letter),
  /// tuned by [options] (defaults to [MountOptions.defaults] when omitted).
  /// Returns the actual mount point. Never sets a shared cache dir — rclone
  /// picks a per-mount one (no corruption).
  ///
  /// rclone fixes a VFS's options AT MOUNT TIME and offers no RC to change them
  /// afterwards, which is why the UI tells the user that editing the defaults
  /// leaves a running mount alone.
  Future<String> mount({
    required String fs,
    required String mountPoint,
    MountOptions options = MountOptions.defaults,
  }) async {
    if (!ref.read(mountEnabledProvider)) {
      throw RcloneException('mount/mount', 'Mounting is disabled by policy.');
    }
    final client = ref.read(engineControllerProvider).client;
    if (client == null) {
      throw RcloneException('mount/mount', 'Engine not ready.');
    }
    final res = await RcApi(client).mount.mount(
      fs: fs,
      mountPoint: mountPoint,
      vfsOpt: options.toVfsOpt(),
      mountOpt: options.toMountOpt(windows: HostPlatform.isWindows),
    );
    await _poll();
    return (res['mountPoint'] as String?) ?? mountPoint;
  }

  /// Freshens the directory cache of the VFS behind [fs] (`vfs/refresh`,
  /// recursive) so changes made outside the mount become visible without
  /// remounting. Returns null once the refresh is DISPATCHED, else the error.
  ///
  /// Wire-format notes (verified against rclone's vfs/rc.go):
  /// - `recursive` must be the STRING 'true' — the handler hard-asserts string
  ///   params and rejects a JSON bool.
  /// - `fs` selects the VFS when several mounts exist, but a present-but-empty
  ///   value is looked up literally ("no VFS found with name ''") — omit the
  ///   key instead (legacy listmounts entries carry no fs) so rclone can
  ///   auto-select the sole active VFS.
  /// - `_async`: a recursive walk of a big remote takes minutes; run it as a
  ///   background job instead of holding (and timing out) the RC call.
  Future<String?> refreshCache(String fs) async {
    final client = ref.read(engineControllerProvider).client;
    if (client == null) return 'Engine not ready.';
    try {
      await RcApi(client).vfs.refresh(
        fs: fs.isEmpty ? null : fs,
        recursive: true,
        options: const RcOptions(async: true),
      );
      return null;
    } on RcloneException catch (e) {
      return e.message;
    } catch (e) {
      return '$e';
    }
  }

  Future<void> unmount(String mountPoint) async {
    final client = ref.read(engineControllerProvider).client;
    if (client == null) return;
    try {
      await RcApi(client).mount.unmount(mountPoint);
    } catch (_) {
      // may already be gone
    }
    await _poll();
  }

  /// Unmounts [mountPoint], or returns why it is still there.
  Future<String?> unmountOrSay(String mountPoint) async {
    final client = ref.read(engineControllerProvider).client;
    if (client == null) return 'Engine not ready.';
    String? why;
    try {
      await RcApi(client).mount.unmount(mountPoint);
    } on RcloneException catch (e) {
      why = e.message;
    } catch (e) {
      why = '$e';
    }
    await _poll();
    // It may have been gone already.
    return state.any((m) => m.mountPoint == mountPoint) ? why : null;
  }

  /// How many files are still to be uploaded from [mount], or null when that
  /// cannot be found out. Without a cache there are none: a file is then written
  /// to the remote before the program that saved it goes on.
  Future<int?> uploadsWaiting(MountInfo mount) async {
    final client = ref.read(engineControllerProvider).client;
    if (client == null) return null;
    try {
      final said = await RcApi(
        client,
      ).vfs.stats(fs: mount.fs.isEmpty ? null : mount.fs);
      final cache = said['diskCache'];
      if (cache is! Map) return 0;
      var files = 0;
      for (final key in const ['uploadsInProgress', 'uploadsQueued']) {
        if (cache[key] case final num n) files += n.toInt();
      }
      return files;
    } catch (_) {
      return null;
    }
  }

  Future<void> unmountAll() async {
    final client = ref.read(engineControllerProvider).client;
    if (client == null) return;
    try {
      await RcApi(client).mount.unmountAll();
    } catch (_) {}
    await _poll();
  }

  /// Unmount everything on the way out, WITHOUT the follow-up [_poll].
  ///
  /// rclone serves every OS mount from the `rcd` process, so stopping the
  /// engine first strands the mount point — on Windows the drive letter lingers
  /// in Explorer until something else tears it down. This must therefore run
  /// BEFORE the engine is stopped (see `ui/app.dart`'s `onExitRequested`).
  ///
  /// The poll is deliberately skipped: refreshing a list the app is about to
  /// throw away only delays the window close. Throws on failure so the caller
  /// can bound it — a wedged unmount must never hang the exit.
  /// Deliberately UNCONDITIONAL — it does not check [state] first. `state` is
  /// only refreshed by the 2s poller, so a mount created seconds before the
  /// user closes the window is not in it yet; skipping the call on an
  /// empty-looking list would strand exactly the mount this exists to clean up.
  /// `mount/unmountall` with nothing mounted is a cheap no-op.
  Future<void> unmountAllForExit() async {
    final client = ref.read(engineControllerProvider).client;
    if (client == null) return;
    await RcApi(client).mount.unmountAll();
  }
}

final mountControllerProvider =
    NotifierProvider<MountController, List<MountInfo>>(MountController.new);

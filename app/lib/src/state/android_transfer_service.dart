import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../rclone/models/job.dart';
import 'host_platform.dart';
import 'jobs_controller.dart';

/// Android: holds a dataSync foreground service (with a progress notification)
/// while transfers are queued/running, so the OS doesn't freeze the app — and
/// the rclone engine child process with it — when the user switches away. While
/// it is held, leaving the app puts it in the background instead of ending it
/// (MainActivity.kt).
///
/// Armed once from the shell's initState (same pattern as the scheduler);
/// no-op off Android. The jobs poller ticks every second, so this listener is
/// also the notification's update pulse (posts only when the text changes).
final transferForegroundServiceProvider = Provider<void>((ref) {
  if (!HostPlatform.isAndroid) return;
  final keeper = TransferServiceKeeper();
  ref.listen<List<Job>>(
    jobsControllerProvider,
    (_, jobs) => keeper.follow(jobs),
    // At once: a service left over from an earlier session has to go, or be
    // about what is really running.
    fireImmediately: true,
  );
  // If the provider graph is torn down mid-transfer, don't leak the service.
  ref.onDispose(keeper.dispose);
});

/// What the notification says about [jobs], or null when nothing is under way.
/// The speed is that of the jobs themselves, as the app shows it: the engine's
/// overall figure also counts what was done before.
@visibleForTesting
String? transferServiceText(List<Job> jobs) {
  final active = jobs.where(
    (j) => j.status == JobStatus.running || j.status == JobStatus.queued,
  );
  if (active.isEmpty) return null;
  final speed = active.fold(0.0, (sum, j) => sum + j.speedBps);
  return '${active.length} transfer${active.length == 1 ? '' : 's'}'
      '${speed > 0 ? ' · ${_humanSpeed(speed)}' : ''}';
}

/// Keeps the native service in step with the transfers, one call at a time: a
/// transfer can be over before the service was even started, for that waits for
/// an answer to the permission question.
@visibleForTesting
class TransferServiceKeeper {
  static const _channel = MethodChannel('airclone/native');
  static const _again = Duration(seconds: 5);

  String? _wanted;

  /// What the service was last told; null when it was stopped.
  String? _told;

  /// Whether [_told] is known. At the start a service of an earlier session may
  /// still be there, and after a failed call anything is possible.
  bool _sure = false;
  bool _asked = false;
  bool _busy = false;
  bool _gone = false;
  Timer? _retry;

  void follow(List<Job> jobs) {
    _wanted = transferServiceText(jobs);
    unawaited(_tell());
  }

  Future<void> _tell() async {
    if (_busy) return;
    _busy = true;
    _retry?.cancel();
    try {
      while (!_sure || _told != _wanted) {
        if (_wanted != null && !_asked) {
          // Android 13+ shows the progress notification only after this grant;
          // the service itself runs either way.
          _asked = true;
          await _channel.invokeMethod<void>('requestNotificationPermission');
          continue;
        }
        final text = _wanted;
        _sure = false;
        text == null
            ? await _channel.invokeMethod<void>('stopTransferService')
            : await _channel.invokeMethod<void>('startTransferService', {
                'title': 'Transferring files',
                'text': text,
              });
        _told = text;
        _sure = true;
      }
    } catch (_) {
      // Notification plumbing must never break transfers themselves. But a
      // service must not outlive them either.
      if (!_gone) _retry = Timer(_again, () => unawaited(_tell()));
    } finally {
      _busy = false;
    }
  }

  void dispose() {
    _gone = true;
    _wanted = null;
    if (_told != null || !_sure) unawaited(_tell());
    _retry?.cancel();
  }
}

String _humanSpeed(double bytesPerSec) {
  const units = ['B/s', 'KB/s', 'MB/s', 'GB/s'];
  var v = bytesPerSec;
  var i = 0;
  while (v >= 1024 && i < units.length - 1) {
    v /= 1024;
    i++;
  }
  return '${v.toStringAsFixed(v >= 10 ? 0 : 1)} ${units[i]}';
}

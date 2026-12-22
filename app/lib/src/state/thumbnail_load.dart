import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'browser_controller.dart';
import 'thumbnail_queue.dart';
import 'thumbnail_service.dart';

/// How far "Load all in this folder" is.
@immutable
class ThumbLoadProgress {
  const ThumbLoadProgress(this.done, this.total);
  final int done;
  final int total;
}

/// Loads the thumbnails of a whole folder, behind everything on screen, until it
/// is done, stopped, or the pane shows another folder.
class ThumbnailLoader extends Notifier<ThumbLoadProgress?> {
  ThumbWant? _want;
  int _run = 0;

  @override
  ThumbLoadProgress? build() {
    ref.onDispose(() => _want?.release());
    return null;
  }

  /// A few at a time: thousands of requests would all be held at once, with the
  /// pictures they bring.
  static const _atOnce = 8;

  /// Completes when it has ended, for whatever reason.
  Future<void> start(int pane, List<ThumbRequest> requests) async {
    stop();
    if (requests.isEmpty) return;
    final run = ++_run;
    final want = _want = ref.read(thumbQueueProvider).want(last: true);
    final service = ref.read(thumbnailServiceProvider);
    state = ThumbLoadProgress(0, requests.length);
    final leaving = ref.listen(
      paneProvider(pane).select((s) => (s.activeTab, s.remote, s.path)),
      (_, _) => _stopRun(run),
    );
    final line = requests.iterator;
    Future<void> worker() async {
      while (run == _run && line.moveNext()) {
        try {
          await service.load(line.current, want: want);
        } catch (_) {
          // Counted as done: it keeps its icon.
        }
        if (run != _run) return;
        state = ThumbLoadProgress(state!.done + 1, requests.length);
      }
    }

    await Future.wait([for (var i = 0; i < _atOnce; i++) worker()]);
    leaving.close();
    if (run != _run) return;
    _want = null;
    state = null;
  }

  void stop() => _stopRun(_run);

  void _stopRun(int run) {
    if (run != _run) return;
    _run++;
    _want?.release();
    _want = null;
    state = null;
  }
}

/// Null while nothing is being loaded.
final thumbnailLoadProvider =
    NotifierProvider<ThumbnailLoader, ThumbLoadProgress?>(ThumbnailLoader.new);

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/models/remote.dart';
import '../../state/engine_controller.dart';
import '../../state/remote_about.dart';

/// How full [Remote] is, for its tile on This PC. Null when it does not say.
///
/// Asked only while a tile shows it, two remotes at a time, and once: the
/// answer stays in [remoteAboutProvider] for as long as the app runs. A tile
/// that scrolls away before its turn gives the turn up.
final explorerStorageProvider = FutureProvider.autoDispose
    .family<RemoteAbout?, Remote>((ref, remote) async {
      final ready = ref.watch(
        engineControllerProvider.select((e) => e.isReady),
      );
      if (!ready) return null;
      final about = remoteAboutProvider(remote.fs);
      if (ref.exists(about)) return ref.read(about.future);
      var wanted = true;
      ref.onDispose(() => wanted = false);
      return ref
          .read(_turnsProvider(remote.isLocal))
          .take<RemoteAbout?>(() => wanted, () => ref.read(about.future));
    });

/// Disks have turns of their own, so they never wait for a slow remote.
final _turnsProvider = Provider.family<ExplorerTurns, bool>(
  (_, _) => ExplorerTurns(2),
);

/// Lets [atOnce] questions be out at the same time; the rest wait in line.
class ExplorerTurns {
  ExplorerTurns(this.atOnce, {this.patience = const Duration(seconds: 60)});
  final int atOnce;

  /// After this long an unanswered question no longer holds up the others. Its
  /// answer still counts when it comes.
  final Duration patience;

  int _out = 0;
  final _line = <void Function()>[];

  /// The answer to [ask], or null when it was no longer [wanted] by its turn.
  Future<T?> take<T>(bool Function() wanted, Future<T> Function() ask) {
    final done = Completer<T?>();
    _line.add(() {
      if (!wanted()) return done.complete(null);
      _out++;
      final answer = Future.sync(ask);
      done.complete(answer);
      final slow = Timer(patience, _next);
      void finished() {
        if (!slow.isActive) return;
        slow.cancel();
        _next();
      }

      answer.then((_) => finished(), onError: (Object _) => finished());
    });
    _start();
    return done.future;
  }

  void _next() {
    _out--;
    _start();
  }

  void _start() {
    while (_out < atOnce && _line.isNotEmpty) {
      _line.removeAt(0)();
    }
  }
}

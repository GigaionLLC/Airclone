import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/models/remote.dart';
import '../../state/engine_controller.dart';
import '../../state/remote_about.dart';

/// How full [Remote] is, for the start page, the status bar and the like. Null
/// inside when it does not say.
///
/// Asked only while something shows it, two remotes at a time, and again when
/// [StorageBook] finds the answer old, after changes there, or after a failure.
/// The number on screen stays until another one is there. What scrolls away before
/// its turn gives the turn up.
class PlaceStorage
    extends AutoDisposeFamilyNotifier<AsyncValue<RemoteAbout?>, Remote> {
  Timer? _timer;
  bool _inLine = false;
  bool _shown = true;

  @override
  AsyncValue<RemoteAbout?> build(Remote arg) {
    ref.onDispose(() {
      _shown = false;
      _timer?.cancel();
    });
    final ready = ref.watch(engineControllerProvider.select((e) => e.isReady));
    _shown = true;
    ref.listen(storageBookProvider, (_, _) => _plan());
    final book = ref.read(storageBookProvider.notifier);
    if (ready) scheduleMicrotask(_plan);
    return book.isKnown(arg) || !ready
        ? AsyncData(book.last(arg))
        : const AsyncLoading();
  }

  /// Shows what is known by now, and sees to the next question.
  void _plan() {
    if (!_shown) return;
    final book = ref.read(storageBookProvider.notifier);
    if (book.isKnown(arg)) {
      final now = AsyncData(book.last(arg));
      if (state != now) state = now;
    }
    _timer?.cancel();
    final due = book.dueIn(arg);
    if (due == null || _inLine) return;
    if (due > Duration.zero) {
      _timer = Timer(due, _plan);
      return;
    }
    // It says so when there is one, through the book.
    if (ref.read(engineControllerProvider).client == null) return;
    _inLine = true;
    ref
        .read(_turnsProvider(arg.isLocal))
        .take<void>(() => _shown, () {
          // From here on the book knows that the question is out.
          _inLine = false;
          return book.ask(arg);
        })
        .whenComplete(_plan);
  }
}

final placeStorageProvider = NotifierProvider.autoDispose
    .family<PlaceStorage, AsyncValue<RemoteAbout?>, Remote>(PlaceStorage.new);

/// Disks have turns of their own, so they never wait for a slow remote.
final _turnsProvider = Provider.family<KitTurns, bool>((_, _) => KitTurns(2));

/// Lets [atOnce] questions be out at the same time; the rest wait in line.
class KitTurns {
  KitTurns(this.atOnce, {this.patience = const Duration(seconds: 60)});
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

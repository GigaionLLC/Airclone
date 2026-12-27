/// How full disks and remotes are: what is known, and when to ask again.
library;

import 'dart:async';

import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../rclone/models/job.dart';
import '../rclone/models/remote.dart';
import 'engine_controller.dart';
import 'flatpak_disk.dart';
import 'reconnect.dart';
import 'remotes_provider.dart';
import 'sign_in_failure.dart';
import 'windows_disks.dart';

/// Storage totals for a remote, from rclone `operations/about`. Any field may be
/// null when the backend doesn't report it (or doesn't support `about` at all).
@immutable
class RemoteAbout {
  const RemoteAbout({this.total, this.used, this.free});
  final int? total;
  final int? used;
  final int? free;

  @override
  bool operator ==(Object other) =>
      other is RemoteAbout &&
      other.total == total &&
      other.used == used &&
      other.free == free;

  @override
  int get hashCode => Object.hash(total, used, free);
}

/// When a place that is on screen is asked again. A disk costs nothing to ask; a
/// remote counts every question, and may refuse the next transfer for it.
@immutable
class AboutPace {
  const AboutPace({
    required this.gap,
    required this.age,
    required this.retry,
    required this.longestRetry,
  });

  static AboutPace of(Remote remote) => remote.isDisk ? disk : cloud;

  static const disk = AboutPace(
    gap: Duration(seconds: 2),
    age: Duration(minutes: 1),
    retry: Duration(seconds: 10),
    longestRetry: Duration(minutes: 5),
  );
  static const cloud = AboutPace(
    gap: Duration(seconds: 30),
    age: Duration(minutes: 5),
    retry: Duration(seconds: 30),
    longestRetry: Duration(minutes: 10),
  );

  /// Between two questions, however much is going on.
  final Duration gap;

  /// How old an answer gets while nothing has happened.
  final Duration age;

  /// After a question that failed. Twice as long after each further one, up to
  /// [longestRetry].
  final Duration retry;
  final Duration longestRetry;

  Duration retryAfter(int failures) {
    final wait = retry * (1 << (failures - 1).clamp(0, 10));
    return wait < longestRetry ? wait : longestRetry;
  }
}

/// What is known of one place.
class _Note {
  _Note(this.remote);
  final Remote remote;

  /// The last answer that was one. A failure leaves it.
  RemoteAbout? last;

  /// Whether a question was answered, or failed, at all.
  bool known = false;

  /// When the last one was; null when the next one may go out at once.
  DateTime? at;
  int failures = 0;

  /// Files came or went there after the last question went out.
  bool changed = false;

  /// It cannot say, now or later.
  bool never = false;

  /// It did not accept the sign-in. Every question is another attempt, and a
  /// server may lock out who fails too often, so no timer asks again: only the
  /// user, an edit of the remotes, or another engine.
  bool refused = false;

  /// The question that is out.
  Object? out;
}

final storageClockProvider = Provider<DateTime Function()>((_) => DateTime.now);

/// Remembers how full every place is that was ever shown, for as long as the app
/// runs. It asks nothing by itself: what shows a place asks when [dueIn] says so
/// (see `placeStorageProvider`), so nobody is asked about what is not on screen.
///
/// The state only counts up, whenever an answer came or [dueIn] may have changed.
class StorageBook extends Notifier<int> {
  final _notes = <String, _Note>{};
  bool _over = false;

  @override
  int build() {
    ref.listen(
      engineControllerProvider.select((e) => e.isReady ? e.client : null),
      (_, client) {
        if (client == null) return;
        for (final note in _notes.values) {
          // The question went down with the engine that was asked.
          note
            ..out = null
            ..never = false
            ..refused = false
            ..at = null;
        }
        state++;
      },
    );
    // Read anew after every edit and every new sign-in.
    ref.listen(remotesProvider, (_, now) {
      if (now.isLoading) return;
      var any = false;
      for (final note in _notes.values.where((n) => n.refused)) {
        note
          ..refused = false
          ..at = null;
        any = true;
      }
      if (any) state++;
    });
    ref.listen(windowsDisksProvider, (was, now) {
      final gone = disksLost(was ?? '', now);
      if (gone.isEmpty) return;
      // The next one with that letter is another disk.
      _notes.removeWhere((_, n) => gone.contains(diskLetterOf(n.remote)));
      state++;
    });
    final life = AppLifecycleListener(onStateChange: (_) => state++);
    ref.onDispose(() {
      _over = true;
      life.dispose();
    });
    return 0;
  }

  RemoteAbout? last(Remote remote) => _notes[remote.fs]?.last;

  /// Whether [remote] has answered, or failed to, at least once.
  bool isKnown(Remote remote) => _notes[remote.fs]?.known ?? false;

  /// How long until [remote] should be asked, if it is still on screen by then.
  /// Null when there is nothing to wait for: it is being asked, it cannot say, it
  /// refused the sign-in, or nobody can see the window.
  Duration? dueIn(Remote remote) {
    if (_hidden) return null;
    final note = _notes[remote.fs];
    if (note == null) return Duration.zero;
    if (note.never || note.out != null) return null;
    final at = note.at;
    if (at == null) return Duration.zero;
    if (note.refused && !note.changed) return null;
    final since = ref.read(storageClockProvider)().difference(at);
    // The clock was set back.
    if (since.isNegative) return Duration.zero;
    final pace = AboutPace.of(remote);
    final wait = note.changed
        ? pace.gap
        : note.failures > 0
        ? pace.retryAfter(note.failures)
        : pace.age;
    return since >= wait ? Duration.zero : wait - since;
  }

  static bool get _hidden => switch (WidgetsBinding.instance.lifecycleState) {
    AppLifecycleState.hidden ||
    AppLifecycleState.paused ||
    AppLifecycleState.detached => true,
    _ => false,
  };

  /// Asks [remote] how full it is, unless that is not due any more.
  Future<void> ask(Remote remote) async {
    final client = ref.read(engineControllerProvider).client;
    if (client == null || dueIn(remote) != Duration.zero) return;
    final note = _notes[remote.fs] ??= _Note(remote);
    final question = note.out = Object();
    note.changed = false;
    final fs = diskAboutFsFor(
      remote: remote,
      environment: ref.read(flatpakEnvironmentProvider),
      flatpakInfo: ref.read(flatpakInfoProvider),
      isDirectory: ref.read(flatpakDirectoryProbeProvider),
    );
    if (fs == null) {
      // A Flatpak with only some folders allowed: the sandbox has no honest
      // number for "Computer", so show no bar rather than a wrong one.
      if (_over || !identical(note.out, question)) return;
      note
        ..out = null
        ..known = true
        ..at = ref.read(storageClockProvider)()
        ..never = true
        ..last = null
        ..failures = 0;
      state++;
      return;
    }
    RemoteAbout? answer;
    Object? error;
    try {
      final res = await RcApi(client).operations.about(fs);
      int? n(String k) => res[k] is num ? (res[k] as num).toInt() : null;
      answer = RemoteAbout(total: n('total'), used: n('used'), free: n('free'));
    } catch (e) {
      error = e;
    }
    if (_over || !identical(note.out, question)) return;
    final refused =
        error != null &&
        signInFailureReason(
              '$error',
              remote: remote.name,
              usesSignIn: ref.read(remoteUsesSignInProvider(remote.type)),
            ) !=
            null;
    // What changed meanwhile is no reason to try the same sign-in again.
    if (refused) note.changed = false;
    note
      ..out = null
      ..known = true
      ..at = ref.read(storageClockProvider)()
      ..never = '$error'.contains("doesn't support about")
      ..refused = refused
      ..last = answer ?? note.last
      ..failures = answer == null ? note.failures + 1 : 0;
    state++;
  }

  /// Files came or went on [remote], or the user asks to look again; without it,
  /// everywhere.
  void changed([Remote? remote]) => _mark(
    (note) =>
        remote == null ||
        (remote.isDisk
            ? _sameDisk(note.remote, remote)
            : _nameOf(note.remote) == _nameOf(remote)),
  );

  /// [jobs] have ended, however they did: a part of the work may be done.
  void jobsEnded(Iterable<Job> jobs) {
    final touched = [
      for (final j in jobs)
        // Of a command nobody knows what it did.
        if (j.type != JobType.command) ...[
          j.dest,
          // A copy only reads there.
          if (!_copies.contains(j.type)) j.source,
        ],
    ];
    if (touched.isEmpty) return;
    _mark(
      (note) =>
          // A disk goes by many names here, and costs nothing to ask.
          note.remote.isDisk ||
          !note.refused &&
              touched.any((t) => t.startsWith('${note.remote.name}:')),
    );
  }

  static const _copies = {JobType.copy, JobType.upload, JobType.download};

  void _mark(bool Function(_Note note) which) {
    var any = false;
    for (final note in _notes.values) {
      if (note.changed || !which(note)) continue;
      any = note.changed = true;
    }
    if (any) state++;
  }

  static bool _sameDisk(Remote a, Remote b) {
    if (!a.isDisk) return false;
    final (one, other) = (diskLetterOf(a), diskLetterOf(b));
    return one == null || other == null || one == other;
  }

  static String _nameOf(Remote remote) => remote.fs.split(':').first;
}

final storageBookProvider = NotifierProvider<StorageBook, int>(StorageBook.new);

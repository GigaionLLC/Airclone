/// Which disks a Windows computer has right now: a stick that is plugged in
/// appears, and one that is pulled out goes.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../native/native_probes.dart';
import '../rclone/models/remote.dart';

/// How often Windows is asked which letters it uses. That reads no disk; see
/// [windowsDriveLetters].
const Duration kDiskWatch = Duration(seconds: 2);

/// How often a disk is looked at that can change while its letter stays; see
/// [WindowsDisks].
const Duration kDiskRecheck = Duration(seconds: 6);

typedef DiskVolume = ({int? serial, bool removable});

/// Which volume is in the disk at a root like `E:/`; see [windowsVolume].
final diskVolumeProvider = Provider<Future<DiskVolume> Function(String root)>(
  (_) =>
      (root) => compute(windowsVolume, root),
);

/// Whether something answers at a root like `E:/`. It may throw, and it may
/// take a minute: a network drive whose server is gone does both. So this must
/// never be the kind that blocks (`existsSync`).
final diskStatProvider = Provider<Future<bool> Function(String root)>(
  (_) =>
      (root) => Directory(root).exists(),
);

/// The letters Windows uses, as bits, or null when that cannot be asked.
final diskBitsProvider = Provider<int? Function()>((_) => windowsDriveLetters);

/// The letters of the disks that answer, in order: `CDE`. Empty, and nothing is
/// ever asked, until the app calls [start], which it does on Windows only.
///
/// Most disks come and go with their letter, and [windowsDriveLetters] tells. A
/// card reader keeps its letter without a card, and a network drive without its
/// server. So while the window can be seen, a disk that is made to be taken out
/// is looked at every [kDiskRecheck], and so is one that is missed.
class WindowsDisks extends Notifier<String> {
  static final _letters = [
    for (var c = 'C'.codeUnitAt(0); c <= 'Z'.codeUnitAt(0); c++)
      String.fromCharCode(c),
  ];

  bool _started = false;
  bool _over = false;
  AppLifecycleListener? _life;
  Timer? _timer;

  /// The letters that were asked and have not answered yet. A dead one is never
  /// asked twice at a time, or every look would leave one more thread waiting.
  final _asking = <String>{};

  /// Of [_asking]: something may have changed since, so ask once more.
  final _again = <String>{};
  final _answered = <String>{};

  /// The number of the volume in each disk that is there and has one.
  final _serials = <String, int>{};
  final _removable = <String>{};

  /// The letters that were there before, or that a tab is on, and that are not
  /// there now.
  final _missed = <String>{};

  int? _bits;
  int _looksLeft = 0;
  int _sinceRecheck = 0;

  @override
  String build() {
    ref.onDispose(() {
      _over = true;
      _life?.dispose();
      _timer?.cancel();
    });
    return '';
  }

  /// Look now, whenever the window gets the focus, and soon after a letter comes
  /// or goes.
  void start() {
    if (_started) return;
    _started = true;
    _bits = ref.read(diskBitsProvider)();
    _life = AppLifecycleListener(onResume: () => unawaited(look()));
    _timer = Timer.periodic(kDiskWatch, _tick);
    unawaited(look());
  }

  // Also while the window is hidden: two sticks can be exchanged meanwhile, and
  // with the same letter the rows of the first would pass for the second.
  void _tick(Timer _) {
    final bits = ref.read(diskBitsProvider)();
    // A new disk has its letter a moment before it can be read.
    if (bits != _bits) _looksLeft = 3;
    _bits = bits;
    if (_looksLeft > 0) {
      _looksLeft--;
      unawaited(look());
      return;
    }
    if (++_sinceRecheck < kDiskRecheck.inSeconds ~/ kDiskWatch.inSeconds) {
      return;
    }
    _sinceRecheck = 0;
    if (_unseen) return;
    for (final letter in {..._missed, ..._removable}) {
      if (_inUse(letter) && !_asking.contains(letter)) unawaited(_ask(letter));
    }
  }

  /// Nobody can see the window. It is looked again when it has the focus.
  static bool get _unseen => switch (WidgetsBinding.instance.lifecycleState) {
    AppLifecycleState.hidden ||
    AppLifecycleState.paused ||
    AppLifecycleState.detached => true,
    _ => false,
  };

  bool _inUse(String letter) => switch (_bits) {
    final bits? => bits & (1 << (letter.codeUnitAt(0) - 65)) != 0,
    null => true,
  };

  /// Asks every letter whether it is there. Each answer counts as soon as it
  /// comes, so a disk that does not answer holds up none of the others; until it
  /// does, what was known of it stays.
  Future<void> look() async {
    if (!_started) return;
    await Future.wait(_letters.map(_ask));
  }

  /// Whether the disk [letter] was asked and is not there.
  bool isGone(String letter) =>
      _answered.contains(letter) && !state.contains(letter);

  /// A tab shows that [letter] is gone, and waits for it.
  void miss(String letter) {
    if (_started && isGone(letter)) _missed.add(letter);
  }

  Future<void> _ask(String letter) async {
    if (!_asking.add(letter)) {
      _again.add(letter);
      return;
    }
    do {
      _again.remove(letter);
      var there = false;
      try {
        there = await ref.read(diskStatProvider)('$letter:/');
      } catch (_) {
        // Not ready (an empty card reader), locked, or its server is gone. One
        // unreadable letter costs that letter and nothing else.
      }
      if (_over) return;
      _answered.add(letter);
      if (!there && state.contains(letter)) _missed.add(letter);
      if (there) _missed.remove(letter);
      _put(letter, there);
      if (!there) {
        _serials.remove(letter);
        _removable.remove(letter);
        continue;
      }
      DiskVolume volume = (serial: null, removable: false);
      try {
        volume = await ref.read(diskVolumeProvider)('$letter:/');
      } catch (_) {
        // Then only its coming and going counts.
      }
      if (_over) return;
      final (:serial, :removable) = volume;
      if (removable) _removable.add(letter);
      if (serial == null) continue;
      final was = _serials[letter];
      _serials[letter] = serial;
      if (was != null && was != serial) {
        // Another one in its place. Whoever listens hears the first one go, and
        // drops all it knows of it.
        _put(letter, false);
        _put(letter, true);
      }
    } while (_again.contains(letter));
    _asking.remove(letter);
  }

  void _put(String letter, bool there) {
    if (there == state.contains(letter)) return;
    state = [
      for (final l in _letters)
        if (l == letter ? there : state.contains(l)) l,
    ].join();
  }
}

final windowsDisksProvider = NotifierProvider<WindowsDisks, String>(
  WindowsDisks.new,
);

final _onLetter = RegExp(r'^([A-Za-z]):([/\\]|$)');

/// The letter of the Windows disk that [remote] is on, or null.
String? diskLetterOf(Remote? remote) => remote == null || !remote.isLocal
    ? null
    : _onLetter.firstMatch(remote.fs)?.group(1)!.toUpperCase();

/// The disks of [was] that are not in [now].
Set<String> disksLost(String was, String now) =>
    was.split('').toSet().difference(now.split('').toSet());

/// What to say of a listing of [remote] that failed with [error]. When its disk
/// is gone that is the reason, and [error] only follows it: the engine says no
/// more than that there is no such folder.
String listingFailure(Ref ref, Remote remote, Object error) {
  final letter = diskLetterOf(remote);
  if (letter == null) return '$error';
  final disks = ref.read(windowsDisksProvider.notifier);
  // Pulled out so lately, perhaps, that nobody has noticed yet.
  unawaited(disks.look());
  if (!disks.isGone(letter)) return '$error';
  disks.miss(letter);
  return '${_gone(letter)}$_note$error';
}

/// The reason that [listingFailure] put before [error], or null.
String? diskGoneReason(String error) {
  final end = error.indexOf(_note);
  if (end < 0) return null;
  final why = error.substring(0, end);
  final letter = RegExp(r'"([A-Z]):"').firstMatch(why)?.group(1);
  return letter != null && why == _gone(letter) ? why : null;
}

const _note = '\n\n';
String _gone(String letter) =>
    'The disk "$letter:" is not connected. When it is back, this folder opens '
    'again by itself.';

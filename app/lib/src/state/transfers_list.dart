/// Whether the list of transfers is open, and when it opens by itself.
///
/// Shared by all layouts. Each draws the list where it has room for it: watch
/// [transfersListProvider], and report what the user does to it.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../rclone/models/job.dart';
import 'app_layout.dart' show layoutPreferencesProvider;
import 'jobs_controller.dart';
import 'shell_layout.dart';

/// The words of the switch, the same wherever it is.
const kOpenTransfersLabel = 'Open this when a transfer starts';

/// Whether the list of transfers opens by itself when one starts. On until the
/// user says otherwise, so that everybody learns where it is.
class OpenTransfers extends Notifier<bool> {
  static const key = 'open_transfers_on_start';
  bool _chosen = false;

  @override
  bool build() {
    final loaded = ref.read(layoutPreferencesProvider);
    if (loaded != null) return _of(loaded);
    _load();
    return true;
  }

  static bool _of(SharedPreferences p) => switch (p.get(key)) {
    final bool on => on,
    _ => true,
  };

  Future<void> _load() async {
    try {
      final on = _of(await SharedPreferences.getInstance());
      if (!_chosen) state = on;
    } catch (_) {
      // It stays on.
    }
  }

  Future<void> set(bool on) async {
    _chosen = true;
    state = on;
    try {
      await (await SharedPreferences.getInstance()).setBool(key, on);
    } catch (_) {
      // Best effort: it still holds for this run of the app.
    }
  }
}

final openTransfersProvider = NotifierProvider<OpenTransfers, bool>(
  OpenTransfers.new,
);

/// The clock, so a test can move it.
final transferClockProvider = Provider<DateTime Function()>(
  (_) => DateTime.now,
);

enum TransfersShown {
  closed,

  /// A transfer started. It must not take the keyboard, and may go again when
  /// all is well.
  byItself,

  /// The user opened it.
  asked;

  bool get isOpen => this != closed;
}

/// The list of transfers of the layout in use.
///
/// It opens once per batch: from the first transfer that starts while none is
/// active until none has been for [rest]. Who closes it during a batch is not
/// shown it again before the next.
class TransfersList extends Notifier<TransfersShown> {
  /// Files pasted together can start one after the other is done.
  static const rest = Duration(seconds: 3);

  /// Job id to the attempt that was seen last.
  var _known = <int, int>{};
  bool _busy = false;
  bool _offered = false;
  DateTime? _ended;

  @override
  TransfersShown build() {
    // Read now, or the first transfer comes before the answer.
    ref.listen(openTransfersProvider, (_, _) {});
    _known = {
      for (final j in ref.read(jobsControllerProvider)) j.id: j.attempts,
    };
    _busy = _offered = ref.read(jobsControllerProvider).any(_isBusy);
    ref.listen(jobsControllerProvider, (_, jobs) => _look(jobs));
    return TransfersShown.closed;
  }

  /// Whether [job] is something the user started and wants to follow. A console
  /// command shows itself in its console.
  static bool counts(Job job) =>
      !job.inBackground && job.type != JobType.command;

  static bool _isBusy(Job j) => j.isActive && counts(j);

  void _look(List<Job> jobs) {
    var started = false;
    var busy = false;
    final now = <int, int>{};
    for (final j in jobs) {
      now[j.id] = j.attempts;
      if (!counts(j)) continue;
      started |= j.isActive && (_known[j.id] ?? 0) < j.attempts;
      busy |= j.isActive;
    }
    _known = now;
    if (started) _begin();
    if ((_busy || started) && !busy) _ended = ref.read(transferClockProvider)();
    _busy = busy;
  }

  void _begin() {
    final ended = _ended;
    if (!_busy &&
        (ended == null ||
            ref.read(transferClockProvider)().difference(ended) > rest)) {
      _offered = false;
    }
    if (_offered) return;
    _offered = true;
    // The dock is the same list, larger.
    if (state.isOpen || ref.read(jobsDockExpandedProvider)) return;
    if (ref.read(openTransfersProvider)) state = TransfersShown.byItself;
  }

  void open() => state = TransfersShown.asked;

  void close() => state = TransfersShown.closed;
  void toggle() => state.isOpen ? close() : open();
}

final transfersListProvider = NotifierProvider<TransfersList, TransfersShown>(
  TransfersList.new,
);

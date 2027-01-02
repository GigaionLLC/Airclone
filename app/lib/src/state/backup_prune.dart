import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:airclone_rc/airclone_rc.dart';
import 'backup_retention.dart';
import 'engine_controller.dart';
import 'server_links.dart';

/// The most deletions one go of a cleanup performs.
///
/// Every version is kept, so more than this is ordinary. A go takes the oldest
/// of those that may go and says how many are left; the next one takes the
/// next. Which may go is judged over all of them, never over one go's share.
const int kMaxPrunePerPass = 500;

/// What a prune did, or would do.
typedef PruneResult = ({
  /// The versions this go deletes, oldest first: at most [kMaxPrunePerPass].
  List<RcloneFile> candidates,

  /// How many versions may go in all, this go's included.
  int total,

  /// Everything old enough to go, oldest first, with the files whose names
  /// carry no time too, whether or not this pass takes them.
  List<RcloneFile> all,

  /// How many were actually deleted. Zero for a dry run.
  int deleted,

  /// Bytes the deleted versions were holding.
  int bytesFreed,

  /// It was asked to stop before the last of [candidates].
  bool stopped,

  /// The first engine error, if deleting stopped early.
  String? error,
});

PruneResult _nothing(String error) => (
  candidates: const <RcloneFile>[],
  total: 0,
  all: const <RcloneFile>[],
  deleted: 0,
  bytesFreed: 0,
  stopped: false,
  error: error,
);

/// What one go takes of [all], and of how many.
///
/// A name with no time in it may be a copy an older Airclone kept, or a file of
/// the user's own called `x.replaced.txt` beside `x.txt`. Nothing tells them
/// apart, so they are taken only where someone who saw their names says so.
({List<RcloneFile> candidates, int total}) pickVersions(
  List<RcloneFile> all, {
  bool includeUnstamped = false,
  int max = kMaxPrunePerPass,
}) {
  final may = includeUnstamped
      ? all
      : [
          for (final f in all)
            if (replacedAt(f.name) != null) f,
        ];
  return (candidates: may.take(max).toList(), total: may.length);
}

/// Deletes old versions from a backup folder, or reports what it would delete.
///
/// **Dry run by default.** Every caller has to opt in to deleting, which is the
/// right default for the most destructive operation in the app — and it means
/// the UI can show the user what is about to happen using exactly the code that
/// will happen.
///
/// The decision about *what* to delete is not here: it is
/// [prunableVersionsRecursive], which is pure and tested without a network. This
/// class only lists, asks, and deletes.
class BackupPruner {
  BackupPruner(this._ref);

  final Ref _ref;

  /// Lists [fs] recursively and prunes versions older than [retentionDays].
  ///
  /// [now] is injected so a caller (and a test) controls the cutoff rather than
  /// inheriting whatever the clock says mid-run.
  ///
  /// [stopped] is asked before each file, and [onDeleted] told after it.
  Future<PruneResult> prune({
    required String fs,
    required int retentionDays,
    bool dryRun = true,
    bool includeUnstamped = false,
    int maxPerPass = kMaxPrunePerPass,
    DateTime? now,
    bool Function()? stopped,
    void Function(int deleted)? onDeleted,
  }) async {
    final client = _ref.read(engineControllerProvider).client;
    if (client == null) return _nothing('The rclone engine is not running.');

    final List<RcloneFile> entries;
    try {
      // listOrNull: this function DELETES what it finds, so an answer with
      // no listing in it must not arrive here as "the folder is empty".
      final listed = await RcApi(client).operations.listOrNull(
        // What a link on a server leads to is not a part of the backup.
        await ServerLinks(client).without(fs),
        '',
        // Recursive, files only: a folder is never a version and listing them
        // would only add noise the grouping then has to ignore.
        opt: const {'recurse': true, 'filesOnly': true, 'showHash': false},
      );
      if (listed == null) {
        return _nothing('The backup folder could not be listed.');
      }
      entries = listed;
    } catch (e) {
      // A listing that failed means we do not know what is there, and deleting
      // on a guess is exactly what must not happen.
      return _nothing('$e');
    }

    final all = prunableVersionsRecursive(
      entries: entries,
      retentionDays: retentionDays,
      now: now ?? DateTime.now(),
    );
    DateTime when(RcloneFile f) => replacedAt(f.name) ?? f.modTime!;
    all.sort((a, b) {
      final byTime = when(a).compareTo(when(b));
      return byTime != 0 ? byTime : a.path.compareTo(b.path);
    });
    final (:candidates, :total) = pickVersions(
      all,
      includeUnstamped: includeUnstamped,
      max: maxPerPass,
    );

    var deleted = 0;
    var freed = 0;
    PruneResult done({bool stopped = false, String? error}) => (
      candidates: candidates,
      total: total,
      all: all,
      deleted: deleted,
      bytesFreed: freed,
      stopped: stopped,
      error: error,
    );
    if (dryRun) return done();

    for (final v in candidates) {
      if (stopped?.call() ?? false) return done(stopped: true);
      try {
        await RcApi(client).operations.deleteFile(fs, v.path);
        deleted++;
        freed += v.size < 0 ? 0 : v.size;
        onDeleted?.call(deleted);
      } catch (e) {
        // Stop at the first failure rather than pressing on: whatever broke may
        // break the next one differently, and a partial prune the user can see
        // beats a long one they cannot explain.
        return done(error: '$e');
      }
    }
    return done();
  }
}

final backupPrunerProvider = Provider<BackupPruner>(BackupPruner.new);

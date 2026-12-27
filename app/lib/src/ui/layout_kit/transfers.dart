import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/display_name.dart';
import '../../rclone/models/job.dart';
import '../../state/jobs_controller.dart';
import '../../state/transfers_list.dart';

export '../../state/transfers_list.dart';

/// What a layout shows as one transfer: the jobs that one user
/// action started.
///
/// The app starts one job per item and a [Job] does not record which action it
/// came from, so this is worked out in [KitTransfers]. Two actions of the
/// same kind between the same two folders within [KitTransfers.gap] of
/// each other still read as one.
@immutable
class KitTransfer {
  const KitTransfer(this.jobs);

  /// Never empty, oldest first.
  final List<Job> jobs;

  /// Stays the same while jobs are added to the end or retried.
  int get id => jobs.first.id;
  JobType get type => jobs.first.type;

  List<Job> _with(JobStatus status) => [
    for (final j in jobs)
      if (j.status == status) j,
  ];
  List<Job> get failed => _with(JobStatus.failed);
  int get waiting => _with(JobStatus.queued).length;
  int get done => _with(JobStatus.success).length;

  bool get isActive => jobs.any((j) => j.isActive);
  bool get isRunning => jobs.any((j) => j.isRunning);

  /// Over, and not all of it was done because the user stopped it.
  bool get canceled =>
      !isActive &&
      failed.isEmpty &&
      jobs.any((j) => j.status == JobStatus.canceled);

  /// Console commands and archives are jobs too, but not of a kind that the
  /// queue holds back, and commands are not transfers at all.
  bool get isCommand => type == JobType.command;

  /// Jobs a Retry would start again: the failed ones, or the canceled ones
  /// when nothing failed.
  List<Job> get retryable {
    final again = failed.isEmpty ? _with(JobStatus.canceled) : failed;
    return isActive
        ? const []
        : [
            for (final j in again)
              if (j.canRetry) j,
          ];
  }

  /// What the user has to know about what went well (see [Job.notice]), or null.
  String? get notice {
    final all = [
      for (final j in _with(JobStatus.success))
        if (j.notice != null) j,
    ];
    if (isActive || all.isEmpty) return null;
    final first = all.first;
    if (jobs.length == 1) return first.notice;
    return [
      all.length == 1
          ? '1 of them is not complete.'
          : '${all.length} of them are not complete. The first:',
      '${displayName(nameOfPlace(first.source))}. ${first.notice}',
    ].join(' ');
  }

  double? get progress => transferProgress(jobs);

  /// What it does before it begins, when that takes long.
  String? get lookingLabel => jobs
      .where((j) => j.isRunning)
      .map((j) => j.lookingLabel)
      .nonNulls
      .firstOrNull;

  /// Bytes per second over all its running jobs; 0 when not known.
  double get speed =>
      jobs.fold(0, (sum, j) => sum + (j.isRunning ? j.speedBps : 0));

  /// Null unless the size of everything left is known. An item that waits has
  /// not been measured yet, so a time that ignored it would be too short.
  Duration? get timeLeft {
    if (speed <= 0) return null;
    var left = 0;
    for (final j in jobs.where((j) => j.isActive)) {
      if (j.total <= 0) return null;
      left += (j.total - j.bytes).clamp(0, j.total);
    }
    return left <= 0 ? null : Duration(seconds: (left / speed).ceil());
  }

  String get title {
    final one = jobs.length == 1;
    final what = one ? nameOfPlace(jobs.first.source) : '${jobs.length} items';
    if (isCommand) return 'Command: ${displayName(jobs.first.source)}';
    if (type == JobType.archive) return 'Archive: $what';
    final (doing, did, verb) = switch (type) {
      JobType.move => ('Moving', 'Moved', 'move'),
      JobType.sync => ('Syncing', 'Synced', 'sync'),
      JobType.delete => ('Deleting', 'Deleted', 'delete'),
      JobType.upload => ('Uploading', 'Uploaded', 'upload'),
      JobType.download => ('Downloading', 'Downloaded', 'download'),
      _ => ('Copying', 'Copied', 'copy'),
    };
    if (isActive) return '$doing $what';
    if (canceled) {
      return done == 0
          ? 'Canceled ${doing.toLowerCase()} $what'
          : 'Canceled: ${did.toLowerCase()} $done of ${jobs.length} items';
    }
    if (done == jobs.length) return '$did $what';
    if (one || done == 0) return 'Could not $verb $what';
    return '$did $done of ${jobs.length} items';
  }

  /// It is about all of a remote, so [title] has the name of that in it, which
  /// is never cut. A file may lose a part of its name.
  bool get ofRemote {
    final source = jobs.first.source;
    return jobs.length == 1 &&
        !isCommand &&
        source.endsWith(':') &&
        parentOfPlace(source) == source;
  }

  /// "Photos to box", or null when the job names no destination.
  String? get route {
    if (jobs.first.dest.isEmpty || isCommand) return null;
    // One job copies a whole folder INTO its destination under the same name,
    // so what matters to the reader is the folder each of them sits in.
    final from = parentOfPlace(jobs.first.source);
    final to = parentOfPlace(jobs.first.dest);
    final a = nameOfPlace(from), b = nameOfPlace(to);
    // A copy beside the original.
    if (from == to) return 'In $a';
    return a == b ? '${displayName(from)} to ${displayName(to)}' : '$a to $b';
  }
}

/// How far [jobs] have come, 0 to 1, or null when that is not known. Jobs that
/// failed or were canceled are left out: they will not get any further.
///
/// Counted in bytes once every size is known. Until then each job counts the
/// same, because waiting jobs have not been measured.
double? transferProgress(Iterable<Job> jobs) {
  var bytes = 0, total = 0, count = 0;
  var fractions = 0.0;
  var measured = true, started = false;
  for (final j in jobs) {
    if (j.status == JobStatus.failed || j.status == JobStatus.canceled) {
      continue;
    }
    count++;
    bytes += j.bytes.clamp(0, j.total);
    total += j.total;
    measured &= j.total > 0;
    started |= j.total > 0 || j.status == JobStatus.success;
    fractions += j.status == JobStatus.success ? 1 : j.progress;
  }
  if (!started) return null;
  return measured ? bytes / total : fractions / count;
}

/// Rounded down, so 100% is never shown before the end. The nudge undoes
/// floating point error.
int percentOf(double progress) => (progress * 100 + 1e-6).floor().clamp(0, 100);

/// The folder of a job label such as `work:Photos/a.jpg`: `work:Photos`, and
/// `work:` for something in the root.
String parentOfPlace(String label) {
  final slash = label.lastIndexOf('/');
  if (slash > 0) return label.substring(0, slash);
  final colon = label.lastIndexOf(':');
  return colon < 0 ? label : label.substring(0, colon + 1);
}

/// The last name in a job label; a remote's own name for its root.
String nameOfPlace(String label) {
  final parent = parentOfPlace(label);
  if (parent.length < label.length) {
    final name = label.substring(parent.length).replaceFirst('/', '');
    if (name.isNotEmpty) return displayName(name);
  }
  return displayName(
    parent.endsWith(':') ? parent.substring(0, parent.length - 1) : label,
  );
}

/// The jobs list as transfers, oldest first.
///
/// Jobs join the transfer before them when they are the same kind, between the
/// same two folders, and arrived right after it. The arrival time is noted
/// here because a [Job] has none; without it, copying one more file an hour
/// later would turn a finished row back into "Copying 4 items".
class KitTransfers extends Notifier<List<KitTransfer>> {
  static const gap = Duration(seconds: 2);

  /// Per job id: when it was first seen and the transfer it belongs to.
  final _known = <int, ({DateTime at, int transfer})>{};

  @override
  List<KitTransfer> build() {
    final jobs = ref.watch(jobsControllerProvider);
    final now = ref.read(transferClockProvider)();
    final ids = {for (final j in jobs) j.id};
    _known.removeWhere((id, _) => !ids.contains(id));
    final out = <int, List<Job>>{};
    Job? before;
    for (final j in jobs) {
      final seen = _known[j.id] ??= (
        at: now,
        transfer:
            before != null &&
                _together(before, j) &&
                now.difference(_known[before.id]!.at) <= gap
            ? _known[before.id]!.transfer
            : j.id,
      );
      (out[seen.transfer] ??= []).add(j);
      before = j;
    }
    return [for (final group in out.values) KitTransfer(group)];
  }

  static bool _together(Job a, Job b) =>
      a.type == b.type &&
      const {
        JobType.copy,
        JobType.move,
        JobType.upload,
        JobType.download,
        JobType.delete,
      }.contains(a.type) &&
      parentOfPlace(a.source) == parentOfPlace(b.source) &&
      parentOfPlace(a.dest) == parentOfPlace(b.dest);
}

final transfersProvider = NotifierProvider<KitTransfers, List<KitTransfer>>(
  KitTransfers.new,
);

/// The finished jobs the user has looked at, as `id/attempt`. Kept for the
/// session, like the jobs themselves.
class SeenTransfers extends Notifier<Set<String>> {
  @override
  Set<String> build() => const {};

  static String _key(Job j) => '${j.id}/${j.attempts}';

  bool has(Job j) => state.contains(_key(j));

  /// Everything that is over now counts as seen.
  void markAll() => state = {
    for (final j in ref.read(jobsControllerProvider))
      if (j.isFinished) _key(j),
  };
}

final seenTransfersProvider = NotifierProvider<SeenTransfers, Set<String>>(
  SeenTransfers.new,
);

enum TransferMood { quiet, busy, paused, done, canceled, failed }

/// What a transfer button in one line says.
@immutable
class TransferSummary {
  const TransferSummary(
    this.mood,
    this.text, {
    String? short,
    this.progress,
    this.note = '',
  }) : short = short ?? text;

  final TransferMood mood;

  /// Empty when [mood] is quiet.
  final String text;

  /// The same in as little room as possible.
  final String short;

  /// 0 to 1, or null when there is nothing to draw.
  final double? progress;

  /// What stands behind the name of the button: how many, how far, and what
  /// failed. Empty when there is nothing to say.
  final String note;

  static const quiet = TransferSummary(TransferMood.quiet, '');

  factory TransferSummary.of(
    List<KitTransfer> all, {
    required bool Function(Job) seen,
    required bool paused,
  }) {
    final transfers = [
      for (final t in all)
        if (!t.isCommand) t,
    ];
    final active = [
      for (final t in transfers)
        if (t.isActive) t,
    ];
    final fresh = [
      for (final t in transfers)
        for (final j in t.jobs)
          if (j.isFinished && !seen(j)) j,
    ];
    final failed = fresh.where((j) => j.status == JobStatus.failed).length;

    if (active.isEmpty) {
      if (failed > 0) {
        return TransferSummary(
          TransferMood.failed,
          failed == 1 ? '1 transfer failed' : '$failed transfers failed',
          short: '$failed failed',
          note: '$failed failed',
        );
      }
      if (fresh.isEmpty) return quiet;
      // What came last is what the user is waiting for.
      final last = transfers.lastWhere(
        (t) => t.jobs.any((j) => j.isFinished && !seen(j)),
      );
      return last.canceled
          ? const TransferSummary(TransferMood.canceled, 'Canceled')
          : const TransferSummary(TransferMood.done, 'All done');
    }

    final progress = transferProgress([for (final t in active) ...t.jobs]);
    final percent = progress == null ? null : '${percentOf(progress)}%';
    final bad = failed == 0 ? null : '$failed failed';
    // Pausing holds back only what waits, so it is news once nothing runs.
    final held = paused && !active.any((t) => t.isRunning);
    final waiting = active.fold(0, (n, t) => n + t.waiting);
    return TransferSummary(
      failed > 0
          ? TransferMood.failed
          : held
          ? TransferMood.paused
          : TransferMood.busy,
      [
        if (held)
          'Paused, $waiting waiting'
        else ...[
          active.length == 1 ? '1 transfer' : '${active.length} transfers',
          ?percent,
        ],
        ?bad,
      ].join(', '),
      short: bad ?? (held ? 'Paused' : percent ?? '${active.length}'),
      progress: progress,
      note: [
        if (active.length > 1 || percent == null) '${active.length}',
        ?percent,
        ?bad,
      ].join(' \u00b7 '),
    );
  }
}

final transferSummaryProvider = Provider<TransferSummary>((ref) {
  ref.watch(seenTransfersProvider);
  return TransferSummary.of(
    ref.watch(transfersProvider),
    seen: ref.read(seenTransfersProvider.notifier).has,
    paused: ref.watch(queuePausedProvider),
  );
});

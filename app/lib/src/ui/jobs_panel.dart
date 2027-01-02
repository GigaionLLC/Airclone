import 'dart:math';

import '../state/display_name.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../rclone/models/job.dart';
import '../state/jobs_controller.dart';
import '../state/transfer_service.dart';
import 'format.dart';
import 'theme/tokens.dart';
import 'overflow_name.dart';

/// Recognizes the class of rclone bisync failure that means its two saved
/// listings (the "baseline") are missing or unusable, so the only recovery is a
/// fresh `--resync`. rclone phrases this several ways across versions, e.g.
/// "cannot find prior Path1 listing", "cannot find prior Path1 or Path2
/// listings", "Bisync aborted. Must run --resync to recover", or "Try running
/// bisync again with --resync". We deliberately match tolerantly — lowercased
/// `contains` on two stable signals, not any single exact sentence — so wording
/// drift between rclone releases still lands the hint:
///   • the `--resync` flag itself (unambiguous: a plain "sync" error has no such
///     double-dashed token), or
///   • a "prior … listing" word pair (both words survive even when rclone
///     splices "Path1"/"Path2" between them, which a literal "prior listing"
///     substring match would miss).
/// Kept a pure top-level function so it is unit-testable in isolation.
bool looksLikeBisyncNeedsResync(String error) {
  final e = error.toLowerCase();
  return e.contains('--resync') ||
      (e.contains('prior') && e.contains('listing'));
}

/// Bottom dock listing active and finished transfers. The shell gives this its
/// height; we just fill the space with a header + scrollable job rows.
class JobsPanel extends ConsumerWidget {
  const JobsPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = AircloneTheme.of(context);
    final jobs = ref.watch(jobsControllerProvider);

    final running = jobs.where((j) => j.isRunning).length;
    final queued = jobs.where((j) => j.isQueued).length;
    final counts = FinishedCounts.of(jobs);

    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(top: BorderSide(color: colors.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Header(running: running, queued: queued, finished: counts),
          Divider(height: 1, color: colors.border),
          Expanded(
            child: jobs.isEmpty
                ? _EmptyState(colors: colors)
                : ListView.separated(
                    padding: const EdgeInsets.symmetric(vertical: Space.x1),
                    itemCount: jobs.length,
                    separatorBuilder: (_, _) =>
                        Divider(height: 1, color: colors.border),
                    // Keyed by job id: rows carry expansion state, and a
                    // ListView reusing an element by INDEX would otherwise move
                    // one job's "show every file" onto a different job when the
                    // list reorders or a finished job is cleared.
                    itemBuilder: (_, i) =>
                        _JobRow(key: ValueKey(jobs[i].id), job: jobs[i]),
                  ),
          ),
        ],
      ),
    );
  }
}

/// How many finished rows the Transfers list holds, per terminal status.
/// Drives the header's "N done" count and the Clear menu's per-item counts.
class FinishedCounts {
  const FinishedCounts({
    required this.completed,
    required this.failed,
    required this.canceled,
  });

  factory FinishedCounts.of(List<Job> jobs) => FinishedCounts(
    completed: jobs.where((j) => j.status == JobStatus.success).length,
    failed: jobs.where((j) => j.status == JobStatus.failed).length,
    canceled: jobs.where((j) => j.status == JobStatus.canceled).length,
  );

  final int completed;
  final int failed;
  final int canceled;

  int get total => completed + failed + canceled;
}

/// The choices behind the Clear button's drop-down arrow. Each one names the
/// terminal statuses it removes; running and queued rows are never cleared.
enum ClearChoice {
  allFinished('Clear all finished', {
    JobStatus.success,
    JobStatus.failed,
    JobStatus.canceled,
  }),
  completed('Clear completed', {JobStatus.success}),
  failed('Clear failed', {JobStatus.failed}),
  canceled('Clear canceled', {JobStatus.canceled});

  const ClearChoice(this.label, this.statuses);

  final String label;
  final Set<JobStatus> statuses;

  /// How many rows this choice would clear.
  int countIn(FinishedCounts c) => switch (this) {
    ClearChoice.allFinished => c.total,
    ClearChoice.completed => c.completed,
    ClearChoice.failed => c.failed,
    ClearChoice.canceled => c.canceled,
  };
}

/// Title, counts, and the Clear action (a button plus a drop-down of
/// narrower clears).
class _Header extends ConsumerWidget {
  const _Header({
    required this.running,
    required this.queued,
    required this.finished,
  });

  final int running;
  final int queued;
  final FinishedCounts finished;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = AircloneTheme.of(context);
    final hasFinished = finished.total > 0;
    final paused = ref.watch(queuePausedProvider);
    final counts = [
      '$running active',
      if (queued > 0) '$queued queued${paused ? ' (paused)' : ''}',
      '${finished.total} done',
    ].join(' · ');

    // Vertically compact ON PURPOSE: this header plus the dock's tab strip is
    // what [kMinJobsDockHeight] has to accommodate, and Material's default
    // 40-48px button targets would eat the whole dock at its minimum.
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Space.x4,
        Space.x2,
        Space.x3,
        Space.x2,
      ),
      child: LayoutBuilder(
        builder: (context, head) {
          // Large text on a phone: the counts and the buttons cannot share a
          // line, and each keeps its own.
          final two =
              head.maxWidth < 300 * MediaQuery.textScalerOf(context).scale(1);
          final title = LayoutBuilder(
            builder: (context, box) => Row(
              children: [
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: max(0, box.maxWidth - Space.x3),
                  ),
                  child: Text(
                    'Transfers',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.text,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: Space.x3),
                Expanded(
                  child: Text(
                    counts,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: colors.textMuted, fontSize: 12),
                  ),
                ),
              ],
            ),
          );
          final buttons = <Widget>[
            IconButton(
              tooltip: paused
                  ? 'Resume queue'
                  : 'Pause queue (queued transfers wait; running ones finish)',
              onPressed: () => ref.read(queuePausedProvider.notifier).toggle(),
              icon: Icon(paused ? Icons.play_arrow : Icons.pause, size: 18),
              color: paused ? colors.warning : colors.textMuted,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints.tightFor(width: 32, height: 28),
            ),
            TextButton(
              onPressed: hasFinished
                  ? () => ref
                        .read(jobsControllerProvider.notifier)
                        .clearFinished()
                  : null,
              style: TextButton.styleFrom(
                foregroundColor: colors.primary,
                disabledForegroundColor: colors.textFaint,
                minimumSize: const Size(0, 28),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                padding: const EdgeInsets.symmetric(
                  horizontal: Space.x3,
                  vertical: Space.x1,
                ),
              ),
              child: const Text('Clear finished'),
            ),
            PopupMenuButton<ClearChoice>(
              key: const ValueKey('jobs-clear-menu'),
              tooltip: 'More clear options',
              enabled: hasFinished,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 180),
              onSelected: (choice) => ref
                  .read(jobsControllerProvider.notifier)
                  .clear(choice.statuses),
              itemBuilder: (_) => [
                for (final choice in ClearChoice.values)
                  PopupMenuItem<ClearChoice>(
                    value: choice,
                    enabled: choice.countIn(finished) > 0,
                    height: 32,
                    child: Text(
                      '${choice.label} (${choice.countIn(finished)})',
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
              ],
              child: SizedBox(
                width: 24,
                height: 28,
                child: Icon(
                  Icons.arrow_drop_down,
                  size: 18,
                  color: hasFinished ? colors.primary : colors.textFaint,
                ),
              ),
            ),
          ];
          return two
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    title,
                    Wrap(
                      alignment: WrapAlignment.end,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: buttons,
                    ),
                  ],
                )
              : Row(
                  children: [
                    Expanded(child: title),
                    ...buttons,
                  ],
                );
        },
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.colors});

  final AircloneColors colors;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Text(
        'No transfers yet',
        style: TextStyle(color: colors.textFaint, fontSize: 12),
      ),
    );
  }
}

/// A single transfer line: type, source→dest, progress, sizes, speed, status.
class _JobRow extends ConsumerStatefulWidget {
  const _JobRow({super.key, required this.job});

  final Job job;

  @override
  ConsumerState<_JobRow> createState() => _JobRowState();
}

class _JobRowState extends ConsumerState<_JobRow> {
  /// How many in-flight files a collapsed row shows before the "+N more"
  /// expander. Three keeps the default dock readable with several jobs in it.
  static const int _collapsedFiles = 3;

  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final job = widget.job;
    final colors = AircloneTheme.of(context);
    final failed = job.status == JobStatus.failed;
    final barColor = failed ? colors.error : colors.primary;

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: Space.x4,
        vertical: Space.x3,
      ),
      // Beside each other they leave a phone a column a few letters wide.
      child: LayoutBuilder(
        builder: (context, row) {
          final narrow = row.maxWidth < 500;
          final about = Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LayoutBuilder(
                builder: (context, box) => Row(
                  children: [
                    Expanded(
                      child: OverflowName(
                        job.dest.isEmpty
                            ? job.source
                            : '${displayName(job.source)}  →  ${displayName(job.dest)}',
                        style: TextStyle(
                          color: colors.text,
                          fontSize: 12,
                          fontFamily: 'monospace',
                          fontFamilyFallback: const ['Consolas', 'Menlo'],
                        ),
                      ),
                    ),
                    const SizedBox(width: Space.x3),
                    // In a very narrow list some of the name stays.
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: box.maxWidth * .6),
                      child: Text(
                        _sizes(job),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: colors.textMuted, fontSize: 11),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: Space.x2),
              ClipRRect(
                borderRadius: BorderRadius.circular(Radii.full),
                child: LinearProgressIndicator(
                  value: job.isRunning && job.total <= 0 ? null : job.progress,
                  minHeight: 4,
                  backgroundColor: colors.surfaceSunken,
                  valueColor: AlwaysStoppedAnimation<Color>(barColor),
                ),
              ),
              // Per-file breakdown for a running multi-file job. Collapsed
              // to [_collapsedFiles] with a TAPPABLE expander — the old
              // "+N more" was plain text, so a job moving 16 files at once
              // showed three of them and no way to see the rest.
              if (job.isRunning && job.transferring.isNotEmpty) ...[
                for (final t
                    in _expanded
                        ? job.transferring
                        : job.transferring.take(_collapsedFiles))
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            displayName(t.name),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: colors.textFaint,
                              fontSize: 10,
                            ),
                          ),
                        ),
                        const SizedBox(width: Space.x2),
                        Text(
                          '${t.percentage}%',
                          style: TextStyle(
                            color: colors.textFaint,
                            fontSize: 10,
                          ),
                        ),
                      ],
                    ),
                  ),
                if (job.transferring.length > _collapsedFiles)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: InkWell(
                      onTap: () => setState(() => _expanded = !_expanded),
                      child: Padding(
                        padding: const EdgeInsets.only(top: 3, bottom: 1),
                        child: Text(
                          _expanded
                              ? 'Show fewer files'
                              : '+${job.transferring.length - _collapsedFiles}'
                                    ' more — show all',
                          style: TextStyle(color: colors.primary, fontSize: 10),
                        ),
                      ),
                    ),
                  ),
              ],
              if (job.status == JobStatus.success)
                if (job.notice case final notice?) ...[
                  const SizedBox(height: Space.x1),
                  Tooltip(
                    message: notice,
                    excludeFromSemantics: true,
                    child: Text(
                      notice,
                      maxLines: narrow ? null : 4,
                      overflow: narrow ? null : TextOverflow.ellipsis,
                      style: TextStyle(color: colors.text, fontSize: 11),
                    ),
                  ),
                ],
              if ((failed || job.status == JobStatus.canceled) &&
                  job.error != null) ...[
                const SizedBox(height: Space.x1),
                Text(
                  displayText(job.error!),
                  maxLines: narrow ? 4 : 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: colors.error, fontSize: 11),
                ),
                // The raw (truncated) bisync "lost baseline" error is a dead
                // end on its own — it names no fix. When we recognize it, add
                // a styled line pointing at the one-click recovery that ships
                // in Saved tasks (the "Re-establish baseline…" action).
                if (looksLikeBisyncNeedsResync(job.error!)) ...[
                  const SizedBox(height: 2),
                  Text(
                    'This two-way sync needs its first sync again: open '
                    'Saved tasks and use "Do the first sync again…".',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: colors.warning, fontSize: 11),
                  ),
                ],
              ],
            ],
          );
          final speed = SizedBox(
            width: 84,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  job.isRunning ? _speed(job) : '',
                  textAlign: TextAlign.right,
                  style: TextStyle(color: colors.textMuted, fontSize: 11),
                ),
                if (job.isRunning &&
                    job.etaLabel.isNotEmpty &&
                    job.etaLabel != '—')
                  Text(
                    '${job.etaLabel} left',
                    textAlign: TextAlign.right,
                    style: TextStyle(color: colors.textFaint, fontSize: 10),
                  ),
              ],
            ),
          );
          final state = <Widget>[
            _StatusChip(job: job, colors: colors),
            const SizedBox(width: Space.x1),
            if (job.isActive)
              SizedBox(
                width: 32,
                child: IconButton(
                  icon: const Icon(Icons.stop_circle_outlined, size: 18),
                  color: colors.textMuted,
                  tooltip: job.isQueued ? 'Cancel' : 'Stop',
                  onPressed: () =>
                      ref.read(jobsControllerProvider.notifier).stop(job.id),
                ),
              )
            else
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (job.canRetry)
                    IconButton(
                      icon: const Icon(Icons.replay, size: 16),
                      color: colors.textMuted,
                      tooltip: 'Retry',
                      onPressed: () =>
                          ref.read(transferServiceProvider).retry(job.id),
                    ),
                  IconButton(
                    icon: const Icon(Icons.close, size: 16),
                    color: colors.textFaint,
                    tooltip: 'Dismiss',
                    onPressed: () => ref
                        .read(jobsControllerProvider.notifier)
                        .remove(job.id),
                  ),
                ],
              ),
          ];
          final type = _TypeLabel(type: job.type, colors: colors);
          return narrow
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        type,
                        const Spacer(),
                        if (job.isRunning) ...[
                          speed,
                          const SizedBox(width: Space.x3),
                        ],
                        ...state,
                      ],
                    ),
                    const SizedBox(height: Space.x2),
                    about,
                  ],
                )
              : Row(
                  children: [
                    type,
                    const SizedBox(width: Space.x3),
                    Expanded(child: about),
                    const SizedBox(width: Space.x4),
                    speed,
                    const SizedBox(width: Space.x3),
                    ...state,
                  ],
                );
        },
      ),
    );
  }

  static String _sizes(Job job) {
    if (job.type == JobType.delete) return '${job.bytes} of ${job.total}';
    if (job.isRunning && job.lookingLabel != null) return job.lookingLabel!;
    final done = humanSize(job.bytes);
    if (job.total <= 0) return done;
    return '$done / ${humanSize(job.total)}';
  }

  static String _speed(Job job) {
    if (job.speedBps <= 0) return '';
    return '${humanSize(job.speedBps.round())}/s';
  }
}

/// Pill showing the transfer kind.
class _TypeLabel extends StatelessWidget {
  const _TypeLabel({required this.type, required this.colors});

  final JobType type;
  final AircloneColors colors;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 64,
      padding: const EdgeInsets.symmetric(
        horizontal: Space.x2,
        vertical: Space.x1,
      ),
      decoration: BoxDecoration(
        color: colors.surfaceSunken,
        borderRadius: BorderRadius.circular(Radii.sm),
      ),
      child: Text(
        _label(type),
        textAlign: TextAlign.center,
        style: TextStyle(
          color: colors.textMuted,
          fontSize: 11,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }

  static String _label(JobType type) => switch (type) {
    JobType.copy => 'Copy',
    JobType.move => 'Move',
    JobType.sync => 'Sync',
    JobType.delete => 'Delete',
    JobType.upload => 'Upload',
    JobType.download => 'Download',
    JobType.command => 'Command',
    JobType.archive => 'Archive',
  };
}

/// The status chip's text for [job]. A retried row says so, so a transfer
/// that failed and then worked reads as a success, not as a second failure.
String statusChipLabel(Job job) {
  final retried = job.wasRetried;
  return switch (job.status) {
    JobStatus.queued => retried ? 'Retry queued' : 'Queued',
    JobStatus.running => retried ? 'Retrying' : 'Running',
    JobStatus.success => retried ? 'Done (retried)' : 'Done',
    JobStatus.failed => retried ? 'Failed (${job.attempts} tries)' : 'Failed',
    JobStatus.canceled => 'Canceled',
  };
}

/// The status chip's hover text, or null for a first-attempt row. Names the
/// attempt and why the one before it failed.
String? statusChipTooltip(Job job) {
  if (!job.wasRetried) return null;
  final earlier = job.previousError;
  final attempt = 'Attempt ${job.attempts}.';
  return earlier == null
      ? '$attempt The earlier attempt did not finish.'
      : '$attempt The earlier attempt failed: $earlier';
}

/// Colored status chip reflecting the job's [JobStatus] (and whether it has
/// been retried).
class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.job, required this.colors});

  final Job job;
  final AircloneColors colors;

  @override
  Widget build(BuildContext context) {
    final label = statusChipLabel(job);
    final (fg, bg) = switch (job.status) {
      JobStatus.queued => (colors.textMuted, colors.surfaceSunken),
      JobStatus.running => (colors.info, colors.surfaceSunken),
      JobStatus.success => (colors.success, colors.successBg),
      JobStatus.failed => (colors.error, colors.errorBg),
      JobStatus.canceled => (colors.textMuted, colors.surfaceSunken),
    };

    final tip = statusChipTooltip(job);
    final chip = Container(
      padding: const EdgeInsets.symmetric(
        horizontal: Space.x2,
        vertical: Space.x1,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(Radii.full),
      ),
      child: Text(
        label,
        style: TextStyle(color: fg, fontSize: 11, fontWeight: FontWeight.w500),
      ),
    );
    return tip == null ? chip : Tooltip(message: tip, child: chip);
  }
}

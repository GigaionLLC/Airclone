/// What the row of jobs opens: every job with what it does, and the limit.
library;

import '../../state/display_name.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/models/job.dart';
import '../../state/bandwidth_controller.dart';
import '../../state/bw_schedule_controller.dart';
import '../../state/engine_controller.dart';
import '../../state/jobs_controller.dart';
import '../../state/shell_layout.dart';
import '../../state/transfer_service.dart';
import '../bandwidth_control.dart' show kBandwidthChoices, showBwScheduleDialog;
import '../commands/app_commands.dart' show CommandMark;
import '../commands/window_scope.dart';
import '../explorer/explorer_transfers_parts.dart'
    show timeLeftLabel, transferFailureText;
import '../format.dart';
import '../layout_kit/menu.dart';
import '../layout_kit/transfers.dart';
import '../layout_kit/transfers_open.dart';
import '../op_failure.dart' show failureReason;
import '../overflow_name.dart';
import 'linux_bubble.dart';
import 'linux_button.dart';
import 'linux_icons.dart';
import 'linux_item.dart';
import 'linux_menu.dart';
import 'linux_sidebar_row.dart' show LinuxSidebarLine;
import 'linux_style.dart';

/// Opens the list of a narrow window at [anchor], or as a sheet, until it is
/// closed. What is over by then counts as seen, a failure too. In a wide window
/// it hangs from its button: see `linux_jobs_row.dart`.
Future<void> showLinuxJobs(
  BuildContext context,
  WidgetRef ref, {
  required Rect anchor,
  bool beside = false,
}) async {
  final w = windowOf(context, ref);
  final dock = await showLinuxBubble<bool>(
    context,
    anchor: anchor,
    beside: beside,
    width: LinuxSizes.jobsBubble,
    label: 'Transfers',
    builder: (_, close) => LinuxJobsBubble(showAll: () => close(true)),
  );
  if (!w.context.mounted) return;
  closeTransfersList(w.ref);
  if (dock ?? false) w.ref.read(jobsDockExpandedProvider.notifier).state = true;
}

class LinuxJobsBubble extends ConsumerWidget {
  const LinuxJobsBubble({super.key, required this.showAll});

  /// Opens the list under the files, with everything there was.
  final VoidCallback showAll;

  /// More than this are only in the whole list.
  static const _most = 12;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = LinuxStyle.of(context);
    ref.watch(seenTransfersProvider);
    final seen = ref.read(seenTransfersProvider.notifier);
    final all = ref.watch(transfersProvider);
    final paused = ref.watch(queuePausedProvider);
    final phase = ref.watch(engineControllerProvider.select((e) => e.phase));
    bool failed(KitTransfer t) =>
        t.jobs.any((j) => j.status == JobStatus.failed && !seen.has(j));
    // What still goes on first, and then what is new, the last one first.
    final shown = [
      for (final t in all)
        if (t.isActive) t,
      for (final t in all.reversed)
        if (!t.isActive && t.jobs.any((j) => !seen.has(j))) t,
    ];
    // More than fits: the failures come before all, since closing this counts
    // them as seen.
    if (shown.length > _most) {
      final bad = shown.where(failed).toList();
      shown
        ..removeWhere(failed)
        ..insertAll(0, bad);
    }
    final more = shown.length - _most;
    const line = LinuxSidebarLine();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (phase != EnginePhase.ready) ...[_Engine(phase), line],
          if (shown.isEmpty && phase == EnginePhase.ready)
            Padding(
              padding: _inset,
              child: Text(
                'No transfers. Copies, moves and deletes are listed here.',
                style: s.second,
              ),
            ),
          for (final t in shown.take(_most))
            _Entry(key: ValueKey(t.id), transfer: t),
          if (more > 0)
            Padding(
              padding: _inset,
              child: Text('$more more in the whole list', style: s.caption),
            ),
          line,
          KitOpenTransfersSwitch(
            style: s.body,
            accent: s.color.accent,
            height: s.size.button,
            padding: const EdgeInsets.symmetric(horizontal: 18),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 8,
              runSpacing: 8,
              children: [
                const _Limit(),
                // The engine cannot stop in the middle of a file, only start no
                // other.
                if (paused || all.any((t) => t.waiting > 0))
                  Tooltip(
                    message: paused
                        ? 'Start what waits'
                        : 'Start nothing that waits. What runs is finished',
                    child: _small(
                      s,
                      paused ? 'Go on' : 'Pause',
                      ref.read(queuePausedProvider.notifier).toggle,
                    ),
                  ),
                _small(s, 'Show all', showAll),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static const _inset = EdgeInsets.symmetric(horizontal: 22, vertical: 8);
}

Widget _small(LinuxStyle s, String label, VoidCallback run) =>
    LinuxTextButton(label: label, height: s.size.button, onPressed: run);

/// Why nothing can run now.
class _Engine extends ConsumerWidget {
  const _Engine(this.phase);
  final EnginePhase phase;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = LinuxStyle.of(context);
    return Padding(
      padding: LinuxJobsBubble._inset,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(switch (phase) {
            EnginePhase.needsPassword =>
              'The remotes are locked with a password. It is asked for in the '
                  'middle of the window.',
            EnginePhase.notInstalled =>
              'The engine that talks to the remotes is not installed. The '
                  'window says how to get it.',
            EnginePhase.error =>
              'The engine that talks to the remotes does '
                  'not run.',
            _ => 'The engine is starting.',
          }, style: s.body),
          if (phase == EnginePhase.error) ...[
            const SizedBox(height: 10),
            _small(
              s,
              'Try again',
              () => unawaited(
                ref.read(engineControllerProvider.notifier).bootstrap(),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The bandwidth limit, and the menu that changes it.
class _Limit extends ConsumerWidget {
  const _Limit();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = LinuxStyle.of(context);
    final rate = ref.watch(bandwidthControllerProvider).rate;
    final limited = ref.watch(
      bandwidthControllerProvider.select((b) => b.isLimited),
    );
    final timed = ref.watch(
      bwScheduleControllerProvider.select((b) => b.enabled),
    );
    void set(String to) =>
        unawaited(ref.read(bandwidthControllerProvider.notifier).setLimit(to));
    return _small(
      s,
      'Limit: ${limited ? rateLabel(rate) : 'none'}',
      () => unawaited(
        showLinuxMenuRows(
          context,
          [
            for (final p in {
              ...kBandwidthChoices,
              // One that was set by the timetable or in another way.
              if (limited) rate,
            })
              KitMenuItem(
                label: p == 'off' ? 'No limit' : rateLabel(p),
                mark: CommandMark.radio,
                on: limited ? p == rate : p == 'off',
                onSelected: () => set(p),
              ),
            const KitMenuSeparator(),
            KitMenuItem(
              label: timed ? 'Schedule (on)\u2026' : 'Schedule\u2026',
              onSelected: () => unawaited(
                showBwScheduleDialog(windowOf(context, ref).context),
              ),
            ),
          ],
          title: 'Limit',
          below: linuxPlaceOf(context),
        ),
      ),
    );
  }
}

/// One job, as the user sees it: what was started at once is one.
class _Entry extends ConsumerWidget {
  const _Entry({super.key, required this.transfer});
  final KitTransfer transfer;

  /// So many failures are listed; the rest is a number.
  static const _failures = 3;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = transfer;
    final s = LinuxStyle.of(context);
    final progress = t.progress;
    final failed = t.failed;
    final again = t.retryable;
    final paused = ref.watch(queuePausedProvider);
    final bad = s.text(size: LinuxStyle.smallSize, color: s.color.dangerText);
    final route = t.route;
    return Padding(
      padding: const EdgeInsets.fromLTRB(22, 8, 12, 8),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              container: true,
              liveRegion: t.canceled,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  t.ofRemote
                      ? OverflowName(t.title, style: s.body)
                      : LinuxName(t.title, style: s.body),
                  if (route != null) OverflowName(route, style: s.caption),
                  if (t.isActive) ...[
                    const SizedBox(height: 6),
                    ExcludeSemantics(
                      child: LinearProgressIndicator(
                        // Nothing moves while everything waits.
                        value: t.isRunning ? progress : progress ?? 0,
                        minHeight: 8,
                        color: s.color.accent,
                        backgroundColor: s.color.menuHover,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(linuxJobAmounts(t, paused: paused), style: s.caption),
                  ],
                  if (t.canceled) Text(linuxWhatStays(t), style: s.caption),
                  for (final j in failed.take(_failures))
                    Tooltip(
                      message: failureReason(displayText(j.error ?? '')),
                      excludeFromSemantics: true,
                      child: Text(
                        linuxJobFailure(j, named: t.jobs.length > 1),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: bad,
                      ),
                    ),
                  if (t.notice case final notice?)
                    Tooltip(
                      message: notice,
                      excludeFromSemantics: true,
                      child: Text(
                        notice,
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                        style: s.text(size: LinuxStyle.smallSize),
                      ),
                    ),
                  if (failed.length > _failures)
                    Text(
                      '${failed.length - _failures} more failed',
                      style: bad,
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          if (again.isNotEmpty)
            _Round(
              glyph: Glyph.refresh,
              label: again.length > 1
                  ? 'Try the ${again.length} again'
                  : 'Try again',
              onPressed: () {
                final service = ref.read(transferServiceProvider);
                for (final j in again) {
                  unawaited(service.retry(j.id));
                }
              },
            ),
          if (t.isActive)
            _Round(
              glyph: Glyph.close,
              label: 'Cancel',
              tooltip: 'Cancel. ${linuxWhatStays(t)}',
              onPressed: () => _cancel(ref, t),
            )
          else if (failed.isEmpty && !t.canceled)
            Padding(
              padding: const EdgeInsets.all(9),
              child: LinuxIcon(Glyph.check, color: s.color.second),
            ),
        ],
      ),
    );
  }

  /// What waits goes first: stopping what runs would start the next.
  static void _cancel(WidgetRef ref, KitTransfer t) {
    final jobs = ref.read(jobsControllerProvider.notifier);
    for (final j in [
      ...t.jobs.where((j) => j.isQueued),
      ...t.jobs.where((j) => j.isRunning),
    ]) {
      unawaited(jobs.stop(j.id));
    }
  }
}

/// A round grey button beside a job.
class _Round extends StatelessWidget {
  const _Round({
    required this.glyph,
    required this.label,
    this.tooltip,
    required this.onPressed,
  });
  final Glyph glyph;
  final String label;
  final String? tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final s = LinuxStyle.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: s.color.menuHover,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(LinuxSizes.radius),
          ),
        ),
        child: LinuxButton(
          glyph: glyph,
          label: label,
          tooltip: tooltip,
          iconSize: 14,
          onPressed: onPressed,
        ),
      ),
    );
  }
}

/// "4.0 MB of 10 MB, 1.2 MB/s, 5 seconds left, 2 waiting".
String linuxJobAmounts(KitTransfer t, {required bool paused}) {
  final runs = t.jobs.where((j) => j.isRunning);
  final bytes = runs.fold(0, (n, j) => n + j.bytes);
  // Only what runs has a known size, so the sizes speak for that alone.
  final total = runs.any((j) => j.total <= 0)
      ? 0
      : runs.fold(0, (n, j) => n + j.total);
  final left = t.timeLeft;
  final parts = [
    if (t.type == JobType.delete && total > 0)
      '$bytes of $total items'
    else if (t.type != JobType.delete && total > 0)
      '${humanSize(bytes)} of ${humanSize(total)}'
    else if (t.type != JobType.delete && bytes > 0)
      humanSize(bytes),
    if (t.speed > 0 && t.type != JobType.delete)
      '${humanSize(t.speed.round())}/s',
    if (left != null) timeLeftLabel(left),
    if (t.waiting > 0)
      t.jobs.length > 1
          ? '${t.waiting} waiting'
          : paused
          ? 'Paused'
          : 'Waiting',
  ];
  return parts.isEmpty ? t.lookingLabel ?? 'Starting\u2026' : parts.join(', ');
}

/// What is left of [t] when it is canceled. Nothing is put back by itself.
String linuxWhatStays(KitTransfer t) {
  final dest = t.jobs.first.dest;
  final to = dest.isEmpty
      ? 'there'
      : 'in ${displayName(nameOfPlace(parentOfPlace(dest)))}';
  final from = nameOfPlace(parentOfPlace(t.jobs.first.source));
  return switch (t.type) {
    JobType.copy ||
    JobType.upload ||
    JobType.download => 'What was already copied stays $to.',
    JobType.move =>
      'What was already moved stays $to, the rest is still in $from.',
    JobType.delete => 'What was already deleted does not come back.',
    JobType.sync => 'What was already changed stays that way.',
    JobType.archive => 'The archive is not finished.',
    JobType.command => 'What it already did stays.',
  };
}

/// Why [job] failed, in words for people where they are known.
String linuxJobFailure(Job job, {required bool named}) {
  final error = job.error?.trim() ?? '';
  final why = error.isEmpty
      ? 'The engine gave no reason.'
      : transferFailureText(error) ?? failureReason(error);
  return named ? '${displayName(nameOfPlace(job.source))}: $why' : why;
}

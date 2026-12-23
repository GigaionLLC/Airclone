import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/models/job.dart';
import '../../state/jobs_controller.dart';
import '../../state/listing_error.dart' show looksLikeMissingFolder;
import '../../state/transfer_service.dart';
import '../change_failure.dart' show looksReadOnly;
import '../format.dart';
import '../jobs_panel.dart' show looksLikeBisyncNeedsResync;
import '../layout_kit/transfers.dart';
import '../op_failure.dart';
import '../theme/tokens.dart';
import 'explorer_form.dart';
import 'explorer_style.dart';
import '../overflow_name.dart';

/// The flat buttons of the status bar and its transfer panel: no ripple, a
/// quick hover fade and a clear outline for keyboard focus.
ButtonStyle statusButtonStyle(
  BuildContext context,
  ExplorerStyle s, {
  bool on = false,
  EdgeInsets padding = EdgeInsets.zero,
  double height = 0,
}) => ButtonStyle(
  animationDuration: MediaQuery.disableAnimationsOf(context)
      ? Duration.zero
      : const Duration(milliseconds: 83),
  splashFactory: NoSplash.splashFactory,
  overlayColor: const WidgetStatePropertyAll(Colors.transparent),
  backgroundColor: WidgetStateProperty.resolveWith(
    (st) => on
        ? s.toggled
        : s.hover.withValues(alpha: st.contains(WidgetState.hovered) ? 1 : 0),
  ),
  foregroundColor: WidgetStateProperty.resolveWith(
    (st) => st.contains(WidgetState.disabled) ? s.c.textFaint : s.c.text,
  ),
  side: WidgetStateProperty.resolveWith(
    (st) => st.contains(WidgetState.focused)
        ? BorderSide(color: s.c.text, width: 1.5)
        : BorderSide.none,
  ),
  shape: WidgetStatePropertyAll(
    RoundedRectangleBorder(borderRadius: BorderRadius.circular(Radii.sm)),
  ),
  textStyle: WidgetStatePropertyAll(
    DefaultTextStyle.of(context).style.copyWith(fontSize: 12, height: 1.2),
  ),
  padding: WidgetStatePropertyAll(padding),
  minimumSize: WidgetStatePropertyAll(Size(0, height)),
  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
  visualDensity: VisualDensity.standard,
);

/// An icon-only [statusButtonStyle] button, named by its tooltip.
class StatusIconButton extends StatelessWidget {
  const StatusIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.on,
    this.width,
    this.height,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  /// Null for a plain button, else whether this switch is on.
  final bool? on;

  /// Null for 28, or what a finger needs.
  final double? width;
  final double? height;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    excludeFromSemantics: true,
    // Merged, or the name and the state would sit on a parent of the button
    // instead of on the button.
    child: MergeSemantics(
      child: Semantics(
        toggled: on,
        label: tooltip,
        child: SizedBox(
          width: width ?? _side(context),
          height: height ?? _side(context),
          child: TextButton(
            onPressed: onPressed,
            style: statusButtonStyle(
              context,
              ExplorerStyle.of(context),
              on: on ?? false,
            ),
            child: Icon(icon, size: 16),
          ),
        ),
      ),
    ),
  );
}

double _side(BuildContext context) =>
    ExplorerSizing.of(context).touch ? ExplorerSizing.touching : 28;

/// A thin progress bar; moving back and forth when [value] is null.
class TransferLine extends StatelessWidget {
  const TransferLine({super.key, required this.value, required this.color});

  final double? value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    Widget bar(double? v) => LinearProgressIndicator(
      value: v,
      minHeight: 4,
      color: color,
      backgroundColor: AircloneTheme.of(
        context,
      ).borderStrong.withValues(alpha: .5),
      borderRadius: BorderRadius.circular(Radii.full),
    );
    // The text beside it already says the percentage.
    return ExcludeSemantics(
      child: value == null
          ? bar(still ? 0 : null)
          : TweenAnimationBuilder<double>(
              tween: Tween(end: value),
              duration: still
                  ? Duration.zero
                  : const Duration(milliseconds: 200),
              builder: (_, v, _) => bar(v),
            ),
    );
  }
}

/// "45 seconds left", "3 min left", "2 h 5 min left".
String timeLeftLabel(Duration d) {
  if (d.inSeconds < 60) {
    return d.inSeconds == 1 ? '1 second left' : '${d.inSeconds} seconds left';
  }
  if (d.inMinutes < 60) return '${d.inMinutes} min left';
  return '${d.inHours} h ${d.inMinutes % 60} min left';
}

/// Why [job] failed, in words for people, and in the engine's own words (safe to
/// show) where those say more.
({String text, String? engine}) _reason(Job job) {
  final error = job.error;
  if (error == null || error.trim().isEmpty) {
    return (text: 'The engine gave no reason.', engine: null);
  }
  final raw = failureReason(error);
  if (looksLikeBisyncNeedsResync(error)) {
    return (
      text: '$raw\nOpen Saved tasks and use "Re-establish baseline…".',
      engine: null,
    );
  }
  final [said, ...notes] = error.split(Job.note);
  final plain = transferFailureText(said);
  if (plain == null) return (text: raw, engine: null);
  return (
    text: [plain, for (final n in notes) failureReason(n)].join(' '),
    engine: raw,
  );
}

/// What is behind the engine's [error], or null when this does not know it: a
/// cause is never guessed.
String? transferFailureText(String error) {
  final e = error.toLowerCase();
  bool says(List<String> phrases) => phrases.any(e.contains);
  if (says(const [
    'no space left',
    'not enough space',
    'insufficient storage',
    'disk full',
    'remaining disk space',
    'storage quota',
    'storagequotaexceeded',
  ])) {
    return 'There is not enough space where it was going.';
  }
  if (says(const ['being used by another process', 'sharing violation'])) {
    return 'Another program is using the file.';
  }
  if (says(const [
    'permission denied',
    'access is denied',
    'accessdenied',
    'access denied',
    'forbidden',
    'insufficient permission',
  ])) {
    return 'There is no permission to read it, or to write where it was going.';
  }
  if (looksLikeMissingFolder(error) ||
      says(const [
        'object not found',
        'file not found',
        'no such file',
        'cannot find the file',
        'cannot find the path',
      ])) {
    return 'It is not there any more. It may have been moved, renamed or '
        'deleted.';
  }
  if (says(const [
    'no such host',
    'connection refused',
    'connection reset',
    'network is unreachable',
    'no route to host',
    'dial tcp',
    'i/o timeout',
    'timed out',
    'deadline exceeded',
    'connectex',
  ])) {
    return 'The connection failed. Check your internet connection and try '
        'again.';
  }
  if (says(const ['too many requests', 'rate limit', 'ratelimit'])) {
    return 'There were too many requests. Wait a moment and try again.';
  }
  if (looksReadOnly(error)) {
    return 'One of the two places can only be read, not changed.';
  }
  if (says(const ['409 conflict'])) {
    return 'The server does not accept it in that folder. Maybe the folder can '
        'only be read.';
  }
  if (says(const ['there were io errors', 'there were errors'])) {
    return 'Something in the folder could not be read, copied or deleted.';
  }
  return null;
}

/// Stops all of [jobs] that are not over yet. The waiting ones go first:
/// stopping a running one frees its slot, and the queue would start the next.
void _cancel(WidgetRef ref, List<Job> jobs) {
  final ctrl = ref.read(jobsControllerProvider.notifier);
  for (final j in jobs.where((j) => j.isQueued).toList()) {
    ctrl.stop(j.id);
  }
  for (final j in jobs.where((j) => j.isRunning).toList()) {
    ctrl.stop(j.id);
  }
}

void _retry(WidgetRef ref, List<Job> jobs) {
  final service = ref.read(transferServiceProvider);
  for (final j in jobs) {
    service.retry(j.id);
  }
}

/// One transfer in the panel.
class TransferRow extends ConsumerWidget {
  const TransferRow({
    super.key,
    required this.transfer,
    required this.expanded,
    required this.onExpand,
  });

  final KitTransfer transfer;
  final bool expanded;
  final VoidCallback onExpand;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = transfer;
    final s = ExplorerStyle.of(context);
    final c = s.c;
    final small = TextStyle(fontSize: 12, color: c.textMuted);
    final failed = t.failed;
    final route = t.route;
    final (icon, color) = failed.isNotEmpty
        ? (FluentIcons.error_circle_20_regular, c.error)
        : t.isActive
        ? (null, t.isRunning ? c.primary : c.warning)
        : t.canceled
        ? (FluentIcons.dismiss_circle_20_regular, c.textFaint)
        : (FluentIcons.checkmark_circle_20_regular, c.success);
    final progress = t.progress;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        Space.x4,
        Space.x2,
        Space.x2,
        Space.x2,
      ),
      child: Row(
        children: [
          if (icon != null) ...[
            Icon(icon, size: 20, color: color),
            const SizedBox(width: Space.x3),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                t.ofRemote
                    ? OverflowName(
                        t.title,
                        style: TextStyle(fontSize: 12, color: c.text),
                      )
                    : Text(
                        t.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: c.text),
                      ),
                if (route != null || t.isActive) ...[
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Expanded(child: OverflowName(route ?? '', style: small)),
                      if (t.isActive && progress != null)
                        Text('${percentOf(progress)}%', style: small),
                    ],
                  ),
                ],
                if (t.isActive) ...[
                  const SizedBox(height: 6),
                  TransferLine(
                    // Nothing moves while everything waits.
                    value: t.isRunning ? progress : progress ?? 0,
                    color: color,
                  ),
                  const SizedBox(height: Space.x1),
                  Text(
                    _live(t, paused: ref.watch(queuePausedProvider)),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: small,
                  ),
                ],
                if (failed.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  _Reason(
                    failed.first,
                    before: failed.length == 1
                        ? ''
                        : '${failed.length} failed. The first: ',
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(width: Space.x2),
          if (t.jobs.length > 1)
            StatusIconButton(
              icon: expanded
                  ? FluentIcons.chevron_up_20_regular
                  : FluentIcons.chevron_down_20_regular,
              tooltip: expanded ? 'Hide the items' : 'Show each item',
              onPressed: onExpand,
            ),
          if (t.retryable.isNotEmpty)
            StatusIconButton(
              icon: FluentIcons.arrow_clockwise_20_regular,
              tooltip: failed.length > 1
                  ? 'Retry the ${failed.length} that failed'
                  : 'Retry',
              onPressed: () => _retry(ref, t.retryable),
            ),
          if (t.isActive)
            StatusIconButton(
              icon: FluentIcons.dismiss_20_regular,
              tooltip: t.jobs.length > 1 ? 'Cancel all of it' : 'Cancel',
              onPressed: () => _cancel(ref, t.jobs),
            ),
        ],
      ),
    );
  }

  /// "4.0 MB of 10 MB, 1.2 MB/s, 5 seconds left, 2 waiting".
  static String _live(KitTransfer t, {required bool paused}) {
    final active = t.jobs.where((j) => j.isRunning);
    final bytes = active.fold(0, (n, j) => n + j.bytes);
    // Only what runs has a known size, so the sizes speak for that alone.
    final total = active.any((j) => j.total <= 0)
        ? 0
        : active.fold(0, (n, j) => n + j.total);
    final left = t.timeLeft;
    final parts = [
      if (t.type == JobType.delete)
        '$bytes of $total'
      else if (total > 0)
        '${humanSize(bytes)} of ${humanSize(total)}'
      else if (bytes > 0)
        humanSize(bytes),
      if (t.speed > 0) '${humanSize(t.speed.round())}/s',
      if (left != null) timeLeftLabel(left),
      if (t.waiting > 0)
        t.jobs.length == 1
            ? (paused ? 'Waiting, the queue is paused' : 'Waiting')
            : '${t.waiting} waiting',
    ];
    return parts.isEmpty ? 'Starting...' : parts.join(', ');
  }
}

/// One item of a [TransferRow] that is opened up.
class TransferItemRow extends ConsumerWidget {
  const TransferItemRow({super.key, required this.job});
  final Job job;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = AircloneTheme.of(context);
    final failed = job.status == JobStatus.failed;
    final state = switch (job.status) {
      JobStatus.queued => 'Waiting',
      JobStatus.running =>
        job.total > 0 ? '${percentOf(job.progress)}%' : 'Running',
      JobStatus.success => 'Done',
      JobStatus.failed => 'Failed',
      JobStatus.canceled => 'Canceled',
    };
    final name = nameOfPlace(job.source);
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.x5, 0, Space.x2, 0),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 28),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: c.text),
                  ),
                  if (failed) _Reason(job),
                ],
              ),
            ),
            const SizedBox(width: Space.x2),
            Text(
              state,
              style: TextStyle(
                fontSize: 12,
                color: failed ? c.error : c.textMuted,
              ),
            ),
            const SizedBox(width: Space.x1),
            if (job.canRetry)
              StatusIconButton(
                icon: FluentIcons.arrow_clockwise_20_regular,
                tooltip: 'Retry $name',
                onPressed: () => _retry(ref, [job]),
              )
            else if (job.isActive)
              StatusIconButton(
                icon: FluentIcons.dismiss_20_regular,
                tooltip: 'Cancel $name',
                onPressed: () => _cancel(ref, [job]),
              )
            else
              SizedBox(width: _side(context)),
          ],
        ),
      ),
    );
  }
}

/// Why a job failed, cut to a few lines. All of it, and what the engine said,
/// on hover.
class _Reason extends StatelessWidget {
  const _Reason(this.job, {this.before = ''});
  final Job job;
  final String before;

  @override
  Widget build(BuildContext context) {
    final (:text, :engine) = _reason(job);
    return Tooltip(
      message: ['$before$text', ?engine].join('\n\n'),
      excludeFromSemantics: true,
      child: Text(
        '$before$text',
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 12, color: AircloneTheme.of(context).error),
      ),
    );
  }
}

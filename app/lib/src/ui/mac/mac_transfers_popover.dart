/// What is under the transfers button: one row per thing the user did, the
/// speed limit, and how the engine is.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/models/job.dart';
import '../../rclone/rclone_version.dart';
import '../../state/bandwidth_controller.dart';
import '../../state/bw_schedule_controller.dart';
import '../../state/engine_controller.dart';
import '../../state/jobs_controller.dart';
import '../../state/shell_layout.dart';
import '../../state/transfer_service.dart';
import '../bandwidth_control.dart';
import '../commands/command.dart' show CommandMark;
import '../commands/window_scope.dart';
import '../explorer/explorer_transfers_parts.dart'
    show timeLeftLabel, transferFailureText;
import '../format.dart';
import '../layout_kit/menu.dart';
import '../layout_kit/transfers.dart';
import '../layout_kit/transfers_open.dart';
import '../op_failure.dart';
import '../theme/tokens.dart';
import 'mac_button.dart';
import 'mac_facts.dart';
import 'mac_icons.dart';
import 'mac_item.dart';
import 'mac_menu.dart';
import 'mac_style.dart';
import '../overflow_name.dart';

class MacTransfersPopover extends ConsumerWidget {
  const MacTransfersPopover({
    super.key,
    required this.onClose,
    this.page = false,
  });
  final VoidCallback onClose;

  /// It is a page, with a title of its own, and all there is.
  final bool page;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = MacStyle.of(context);
    final all = ref.watch(transfersProvider).reversed.toList();
    final paused = ref.watch(queuePausedProvider);
    final line = Divider(height: 1, thickness: 1, color: s.menuLine);
    final head = Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(
        Space.x4,
        Space.x2,
        Space.x2,
        Space.x2,
      ),
      // The buttons go below the title when large text needs the room.
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: Space.x2,
        children: [
          if (page)
            const SizedBox.shrink()
          else
            Semantics(
              header: true,
              child: Text(
                'Transfers',
                style: s.text(13, weight: FontWeight.w600),
              ),
            ),
          Wrap(
            children: [
              // The engine cannot pause what runs, only hold back the rest.
              if (paused || all.any((t) => t.waiting > 0))
                Tooltip(
                  message: paused
                      ? 'Start the waiting transfers'
                      : 'Hold back the waiting transfers. Running ones finish.',
                  child: MacTextButton(
                    paused ? 'Resume' : 'Pause',
                    onPressed: ref.read(queuePausedProvider.notifier).toggle,
                  ),
                ),
              MacTextButton(
                'Clear Finished',
                onPressed: all.any((t) => t.jobs.any((j) => j.isFinished))
                    ? ref.read(jobsControllerProvider.notifier).clearFinished
                    : null,
              ),
            ],
          ),
        ],
      ),
    );
    final empty = Padding(
      padding: const EdgeInsets.all(Space.x4),
      child: Text(
        'No transfers',
        textAlign: TextAlign.center,
        style: s.text(12, color: s.detail),
      ),
    );
    final end = [
      line,
      KitOpenTransfersSwitch(
        style: s.text(12),
        accent: s.accent,
        height: s.size.capsule,
        padding: const EdgeInsets.symmetric(horizontal: Space.x3),
      ),
      line,
      _Bottom(onClose: page ? null : onClose),
    ];
    // As a page all of it scrolls: in a low window or with large text the ends
    // alone would fill it.
    if (page) {
      return ListView(
        padding: EdgeInsets.zero,
        children: [
          head,
          line,
          if (all.isEmpty) empty,
          for (final (n, t) in all.indexed) ...[
            if (n > 0) line,
            MacTransferRow(key: ValueKey(t.id), transfer: t),
          ],
          ...end,
        ],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        head,
        line,
        if (all.isEmpty)
          empty
        else
          Flexible(
            child: ListView.separated(
              shrinkWrap: true,
              primary: false,
              padding: EdgeInsets.zero,
              itemCount: all.length,
              separatorBuilder: (_, _) => line,
              itemBuilder: (_, i) =>
                  MacTransferRow(key: ValueKey(all[i].id), transfer: all[i]),
            ),
          ),
        ...end,
      ],
    );
  }
}

/// One transfer: its name, how far it is, and what can be done about it.
class MacTransferRow extends ConsumerWidget {
  const MacTransferRow({super.key, required this.transfer});
  final KitTransfer transfer;

  /// The waiting ones first: a running one that stops makes room, and the queue
  /// would start the next.
  void _stop(WidgetRef ref) {
    final jobs = ref.read(jobsControllerProvider.notifier);
    for (final j in transfer.jobs.where((j) => j.isQueued).toList()) {
      jobs.stop(j.id);
    }
    for (final j in transfer.jobs.where((j) => j.isRunning).toList()) {
      jobs.stop(j.id);
    }
  }

  void _retry(WidgetRef ref) {
    final service = ref.read(transferServiceProvider);
    for (final j in transfer.retryable) {
      service.retry(j.id);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = MacStyle.of(context);
    final t = transfer;
    final quiet = s.text(11, color: s.detail);
    final progress = t.progress;
    final failed = t.failed;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(
        Space.x4,
        Space.x2,
        Space.x2,
        Space.x2,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                t.ofRemote
                    ? OverflowName(t.title, style: s.text(13))
                    : MacName(t.title, style: s.text(13)),
                if (t.isActive) ...[
                  const SizedBox(height: Space.x1),
                  ExcludeSemantics(
                    child: LinearProgressIndicator(
                      // Still while all of it waits, or while movement is unwanted.
                      value:
                          t.isRunning &&
                              !MediaQuery.disableAnimationsOf(context)
                          ? progress
                          : progress ?? 0,
                      minHeight: MacSizes.transferBar,
                      color: t.isRunning ? s.accent : s.app.warning,
                      backgroundColor: s.barLine,
                      borderRadius: BorderRadius.circular(Radii.full),
                    ),
                  ),
                  const SizedBox(height: Space.x1),
                  Text(
                    _live(t, paused: ref.watch(queuePausedProvider)),
                    style: quiet,
                  ),
                ] else if (t.route case final route?)
                  OverflowName(route, style: quiet),
                if (failed.isNotEmpty) _why(s, failed),
                if (t.notice case final notice?)
                  Tooltip(
                    message: notice,
                    excludeFromSemantics: true,
                    child: Text(
                      notice,
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                      style: s.text(11),
                    ),
                  ),
              ],
            ),
          ),
          if (t.retryable.isNotEmpty)
            MacToolbarButton(
              glyph: Glyph.refresh,
              label: failed.length > 1
                  ? 'Retry the ${failed.length} that failed'
                  : 'Retry',
              onPressed: () => _retry(ref),
            ),
          if (t.isActive)
            MacToolbarButton(
              glyph: Glyph.close,
              label: t.jobs.length > 1 ? 'Stop all of it' : 'Stop',
              onPressed: () => _stop(ref),
            )
          else if (failed.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.x2),
              child: MacIcon(
                t.canceled ? Glyph.canceled : Glyph.success,
                size: MacSizes.menuIcon,
                color: t.canceled ? s.detail : s.app.success,
                label: t.canceled ? 'Canceled' : 'Done',
              ),
            ),
        ],
      ),
    );
  }

  /// In words for people, and in those of the engine in the tooltip.
  Widget _why(MacStyle s, List<Job> failed) {
    final said = failed.first.error?.trim() ?? '';
    final raw = said.isEmpty
        ? 'The engine gave no reason.'
        : failureReason(said);
    final plain = said.isEmpty ? null : transferFailureText(said);
    final text = Text(
      '${failed.length == 1 ? '' : '${failed.length} failed. The first: '}'
      '${plain ?? raw}',
      maxLines: 4,
      overflow: TextOverflow.ellipsis,
      style: s.text(11, color: s.app.error),
    );
    return plain == null ? text : Tooltip(message: raw, child: text);
  }

  /// "4.0 MB of 10 MB, 1.2 MB/s, 5 seconds left, 2 waiting".
  static String _live(KitTransfer t, {required bool paused}) {
    final running = t.jobs.where((j) => j.isRunning);
    final bytes = running.fold(0, (n, j) => n + j.bytes);
    // Only of what runs is the size known.
    final total = running.any((j) => j.total <= 0)
        ? 0
        : running.fold(0, (n, j) => n + j.total);
    final left = t.timeLeft;
    final parts = [
      if (total > 0)
        '${humanSize(bytes)} of ${humanSize(total)}'
      else if (bytes > 0)
        humanSize(bytes),
      if (t.speed > 0) '${humanSize(t.speed.round())}/s',
      if (left != null) timeLeftLabel(left),
      if (t.waiting > 0)
        t.jobs.length > 1
            ? '${t.waiting} waiting'
            : paused
            ? 'Waiting, the queue is paused'
            : 'Waiting',
    ];
    return parts.isEmpty
        ? t.lookingLabel ?? 'Starting\u2026'
        : parts.join(', ');
  }
}

/// The speed limit, the engine, and the way to the whole list.
class _Bottom extends ConsumerWidget {
  const _Bottom({required this.onClose});

  /// Null where there is no larger list to show.
  final VoidCallback? onClose;

  void _limits(BuildContext context, WidgetRef ref) {
    final box = context.findRenderObject()! as RenderBox;
    final rate = ref.read(bandwidthControllerProvider).rate;
    final scheduled = ref.read(bwScheduleControllerProvider).enabled;
    // A press in the menu closes the list below it; the window stays.
    final w = windowOf(context, ref);
    showMacMenuRows(context, [
      for (final to in kBandwidthChoices)
        KitMenuItem(
          label: to == 'off' ? 'Unlimited' : rateLabel(to),
          mark: CommandMark.radio,
          on: rate == to,
          onSelected: () =>
              w.ref.read(bandwidthControllerProvider.notifier).setLimit(to),
        ),
      const KitMenuSeparator(),
      KitMenuItem(
        label: scheduled ? 'Schedule (on)\u2026' : 'Schedule\u2026',
        onSelected: () => showBwScheduleDialog(w.context),
      ),
    ], below: box.localToGlobal(Offset.zero) & box.size);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = MacStyle.of(context);
    final limit = ref.watch(bandwidthControllerProvider);
    // Kept loaded for the menu.
    ref.watch(bwScheduleControllerProvider.select((it) => it.enabled));
    final engine = ref.watch(engineControllerProvider);
    final version = engine.version;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: Space.x3,
        vertical: Space.x2,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            children: [
              Builder(
                builder: (context) => MacTextButton(
                  'Speed Limit: '
                  '${limit.isLimited ? rateLabel(limit.rate) : 'Unlimited'}',
                  onPressed: () => _limits(context, ref),
                ),
              ),
              if (onClose case final close?)
                MacTextButton(
                  'Show All',
                  onPressed: () {
                    close();
                    ref.read(jobsDockExpandedProvider.notifier).state = true;
                  },
                ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(left: 4, right: 4, top: 2),
            child: Text(
              engine.isReady
                  ? 'Engine running${version == null ? '' : ', ${engineLabel(version)}'}'
                  : engine.message ?? 'The engine is not running',
              style: s.text(11, color: s.detail),
            ),
          ),
        ],
      ),
    );
  }
}

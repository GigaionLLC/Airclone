import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/jobs_controller.dart';
import '../../state/recent_activity_controller.dart';
import '../../state/transfer_service.dart';
import '../format.dart';
import '../layout_kit/menu_panel.dart' show KitMenuItem;
import '../layout_kit/transfers.dart';
import '../layout_kit/transfers_open.dart';
import '../op_failure.dart' show failureReason;
import '../theme/tokens.dart';
import 'explorer_style.dart';
import 'explorer_transfers_parts.dart' show TransferLine, timeLeftLabel;
import 'explorer_tv_home.dart' show ExplorerTvHint;
import 'explorer_tv_menu.dart';
import 'explorer_tv_parts.dart';
import '../overflow_name.dart';

/// Says under the files that a transfer started, how far it is, and where to look
/// for it. It takes no focus, so the remote control goes on working in the files.
class ExplorerTvTransferLine extends ConsumerWidget {
  const ExplorerTvTransferLine({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!watchTransfersList(context, ref)) return const SizedBox.shrink();
    final s = ExplorerStyle.of(context);
    final sum = ref.watch(transferSummaryProvider);
    final all = ref.watch(transfersProvider).where((t) => !t.isCommand);
    if (all.isEmpty) return const SizedBox.shrink();
    final newest = all.where((t) => t.isActive).lastOrNull ?? all.last;
    final failed = sum.mood == TransferMood.failed;
    final part = sum.progress;
    final said = [newest.title, if (sum.note.isNotEmpty) sum.note].join(', ');
    final style = ExplorerTvText.of(
      s,
      16,
    ).copyWith(color: failed ? s.c.error : null);
    return KitTransfersLeave(
      child: Container(
        key: const ValueKey('tv-transfer-line'),

        margin: const EdgeInsets.fromLTRB(Space.x3, Space.x2, 0, 0),
        padding: const EdgeInsets.symmetric(
          horizontal: Space.x4,
          vertical: Space.x3,
        ),
        decoration: BoxDecoration(
          color: s.flyout,
          borderRadius: BorderRadius.circular(Radii.md),
          border: Border.all(color: s.c.borderStrong),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            newest.ofRemote
                ? OverflowName(said, style: style)
                : Text(
                    said,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style,
                  ),
            if (part != null) ...[
              const SizedBox(height: Space.x2),
              TransferLine(
                value: part,
                color: failed ? s.c.error : s.c.primary,
              ),
            ],
            const SizedBox(height: Space.x1),
            Text(
              'Go left to Transfers to see more or to stop it',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: ExplorerTvText.of(s, ExplorerTvText.small, muted: true),
            ),
          ],
        ),
      ),
    );
  }
}

/// The transfers on a television, newest first, and under them the files the
/// engine finished lately. OK on a transfer shows what can be done with it.
class ExplorerTvTransfers extends ConsumerStatefulWidget {
  const ExplorerTvTransfers({super.key});

  @override
  ConsumerState<ExplorerTvTransfers> createState() =>
      _ExplorerTvTransfersState();
}

class _ExplorerTvTransfersState extends ConsumerState<ExplorerTvTransfers> {
  final _first = FocusNode(debugLabel: 'tv first transfer');
  bool _landing = true;

  @override
  void dispose() {
    _first.dispose();
    super.dispose();
  }

  void _check(bool lost) {
    final scope = FocusScope.of(context, createDependency: false);
    if (!lost && !(_landing && scope.hasFocus)) return;
    _landing = false;
    if (_first.context?.mounted ?? false) _first.requestFocus();
  }

  void _cancel(KitTransfer t) {
    final jobs = ref.read(jobsControllerProvider.notifier);
    // What waits goes first: stopping a running one would start the next.
    for (final j in [
      ...t.jobs.where((j) => j.isQueued),
      ...t.jobs.where((j) => j.isRunning),
    ]) {
      jobs.stop(j.id);
    }
  }

  void _retry(KitTransfer t) {
    final service = ref.read(transferServiceProvider);
    for (final j in t.retryable) {
      service.retry(j.id);
    }
  }

  void _menu(KitTransfer t) => showExplorerTvMenu(
    context,
    title: t.title,
    rows: [
      if (t.isActive)
        KitMenuItem(
          label: t.jobs.length > 1 ? 'Cancel all of it' : 'Cancel',
          icon: FluentIcons.dismiss_20_regular,
          onSelected: () => _cancel(t),
        ),
      if (t.retryable.isNotEmpty)
        KitMenuItem(
          label: t.failed.length > 1
              ? 'Retry the ${t.failed.length} that failed'
              : 'Retry',
          icon: FluentIcons.arrow_clockwise_20_regular,
          onSelected: () => _retry(t),
        ),
      const KitMenuItem(
        label: 'Close',
        icon: FluentIcons.arrow_left_20_regular,
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final s = ExplorerStyle.of(context);
    final all = ref.watch(transfersProvider).reversed.toList();
    final recent = ref.watch(recentTransfersProvider).valueOrNull ?? const [];
    final paused = ref.watch(queuePausedProvider);
    ref.listen(transfersProvider, (_, _) => _seen());
    _seen();
    return ExplorerTvKeeper(
      onCheck: _check,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ExplorerTvHeader(
            title: 'Transfers',
            detail: paused ? 'The queue is paused' : null,
            buttons: [
              if (paused || all.any((t) => t.waiting > 0))
                ExplorerTvButton(
                  icon: paused
                      ? FluentIcons.play_24_regular
                      : FluentIcons.pause_24_regular,
                  label: paused ? 'Resume queue' : 'Pause queue',
                  onPressed: ref.read(queuePausedProvider.notifier).toggle,
                ),
              if (all.any((t) => t.jobs.any((j) => j.isFinished)))
                ExplorerTvButton(
                  icon: FluentIcons.broom_24_regular,
                  label: 'Clear finished',
                  onPressed: ref
                      .read(jobsControllerProvider.notifier)
                      .clearFinished,
                ),
            ],
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(3),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (all.isEmpty)
                    SizedBox(
                      height: explorerTvHeight(context, 56),
                      child: ExplorerTvItem(
                        label: 'No transfers',
                        focusNode: _first,
                        onOpen: () {},
                        child: Text(
                          'No transfers',
                          style: ExplorerTvText.of(s, 16, muted: true),
                        ),
                      ),
                    ),
                  for (final (i, t) in all.indexed)
                    Padding(
                      key: ValueKey(t.id),
                      padding: const EdgeInsets.only(bottom: Space.x2),
                      child: ExplorerTvItem(
                        label: '${t.title}. ${_state(t, paused: paused)}',
                        focusNode: i == 0 ? _first : null,
                        onOpen: () => _menu(t),
                        onMenu: () => _menu(t),
                        menuOnRight: true,
                        padding: const EdgeInsets.all(Space.x3),
                        child: _transfer(s, t, paused: paused),
                      ),
                    ),
                  if (recent.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        Space.x3,
                        Space.x3,
                        0,
                        Space.x1,
                      ),
                      child: Text(
                        'Recently completed',
                        style: ExplorerTvText.of(
                          s,
                          ExplorerTvText.small,
                          strong: true,
                          muted: true,
                        ),
                      ),
                    ),
                    // They can take the focus so that the page scrolls to them.
                    for (final it in recent.take(50))
                      ExplorerTvItem(
                        label:
                            '${it.name}, ${it.succeeded ? 'done' : 'failed'}',
                        onOpen: () {},
                        padding: const EdgeInsets.symmetric(
                          horizontal: Space.x3,
                          vertical: Space.x2,
                        ),
                        child: Row(
                          children: [
                            _mark(s, failed: it.failed),
                            const SizedBox(width: Space.x3),
                            Expanded(
                              child: Text(
                                it.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: ExplorerTvText.of(s, 16),
                              ),
                            ),
                            const SizedBox(width: Space.x2),
                            Text(
                              it.failed ? 'Failed' : humanSize(it.size),
                              style: ExplorerTvText.of(
                                s,
                                ExplorerTvText.small,
                                muted: true,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
          const ExplorerTvHint(text: 'OK shows what you can do. Back returns.'),
        ],
      ),
    );
  }

  /// What is on this page is no news on the rail any more.
  void _seen() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted) return;
    final seen = ref.read(seenTransfersProvider.notifier);
    final jobs = ref.read(jobsControllerProvider);
    if (jobs.any((j) => j.isFinished && !seen.has(j))) seen.markAll();
  });

  Icon _mark(ExplorerStyle s, {required bool failed}) => Icon(
    failed
        ? FluentIcons.error_circle_24_regular
        : FluentIcons.checkmark_circle_24_regular,
    size: 24,
    color: failed ? s.c.error : s.c.success,
  );

  static String _state(KitTransfer t, {required bool paused}) {
    if (t.failed.isNotEmpty && !t.isActive) {
      final why = t.failed.first.error;
      return why == null || why.trim().isEmpty
          ? 'The engine gave no reason.'
          : failureReason(why);
    }
    if (!t.isActive) return t.route ?? '';
    final left = t.timeLeft;
    return [
      if (t.speed > 0) '${humanSize(t.speed.round())}/s',
      if (left != null) timeLeftLabel(left),
      if (t.waiting > 0)
        paused ? '${t.waiting} waiting, paused' : '${t.waiting} waiting',
      if (t.failed.isNotEmpty) '${t.failed.length} failed',
      ?t.route,
    ].join(', ');
  }

  Widget _transfer(ExplorerStyle s, KitTransfer t, {required bool paused}) {
    final progress = t.progress;
    final note = _state(t, paused: paused);
    return Row(
      children: [
        if (t.isActive)
          Icon(FluentIcons.arrow_sync_24_regular, size: 24, color: s.c.primary)
        else if (t.canceled)
          Icon(
            FluentIcons.dismiss_circle_24_regular,
            size: 24,
            color: s.c.textMuted,
          )
        else
          _mark(s, failed: t.failed.isNotEmpty),
        const SizedBox(width: Space.x3),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: t.ofRemote
                        ? OverflowName(
                            t.title,
                            style: ExplorerTvText.of(s, ExplorerTvText.name),
                          )
                        : Text(
                            t.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: ExplorerTvText.of(s, ExplorerTvText.name),
                          ),
                  ),
                  if (t.isActive && progress != null)
                    Text(
                      '${percentOf(progress)}%',
                      style: ExplorerTvText.of(
                        s,
                        ExplorerTvText.name,
                        strong: true,
                      ),
                    ),
                ],
              ),
              if (t.isActive)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: Space.x2),
                  child: TransferLine(
                    value: t.isRunning ? progress : progress ?? 0,
                    color: t.isRunning ? s.c.primary : s.c.warning,
                  ),
                ),
              if (note.isNotEmpty)
                OverflowName(
                  note,
                  style: ExplorerTvText.of(
                    s,
                    ExplorerTvText.small,
                    muted: true,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

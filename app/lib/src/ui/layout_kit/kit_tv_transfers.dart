import 'package:flutter/material.dart';
import '../../state/display_name.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/jobs_controller.dart';
import '../../state/recent_activity_controller.dart';
import '../../state/transfer_service.dart';
import '../format.dart';
import 'menu_panel.dart' show KitMenuItem;
import 'transfer_line.dart';
import 'transfers.dart';
import 'transfers_open.dart';
import '../op_failure.dart' show failureReason;
import '../theme/tokens.dart';
import 'kit_tv_look.dart';
import 'kit_tv_home.dart' show KitTvHint;
import 'kit_tv_menu.dart';
import 'kit_tv_parts.dart';

/// Says under the files that a transfer started, how far it is, and where to look
/// for it. It takes no focus, so the remote control goes on working in the files.
class KitTvTransferLine extends ConsumerWidget {
  const KitTvTransferLine({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!watchTransfersList(context, ref)) return const SizedBox.shrink();
    final s = KitTvLook.of(context);
    final sum = ref.watch(transferSummaryProvider);
    final all = ref.watch(transfersProvider).where((t) => !t.isCommand);
    if (all.isEmpty) return const SizedBox.shrink();
    final newest = all.where((t) => t.isActive).lastOrNull ?? all.last;
    final failed = sum.mood == TransferMood.failed;
    final part = sum.progress;
    final said = [newest.title, if (sum.note.isNotEmpty) sum.note].join(', ');
    final style = s.font(s.body).copyWith(color: failed ? s.error : null);
    return KitTransfersLeave(
      child: Container(
        key: const ValueKey('tv-transfer-line'),

        margin: const EdgeInsets.fromLTRB(Space.x3, Space.x2, 0, 0),
        padding: const EdgeInsets.symmetric(
          horizontal: Space.x4,
          vertical: Space.x3,
        ),
        decoration: BoxDecoration(
          color: s.menu,
          borderRadius: BorderRadius.circular(s.cardRadius),
          border: Border.all(color: s.strongLine),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            newest.ofRemote
                ? KitTvName(said, look: s, style: style)
                : Text(
                    said,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style,
                  ),
            if (part != null) ...[
              const SizedBox(height: Space.x2),
              TransferLine(value: part, color: failed ? s.error : s.accent),
            ],
            if (newest.notice case final notice?)
              Text(
                notice,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: s.font(s.small),
              ),
            const SizedBox(height: Space.x1),
            Text(
              'Go left to Transfers to see more or to stop it',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: s.font(s.small, muted: true),
            ),
          ],
        ),
      ),
    );
  }
}

/// The transfers on a television, newest first, and under them the files the
/// engine finished lately. OK on a transfer shows what can be done with it.
class KitTvTransfers extends ConsumerStatefulWidget {
  const KitTvTransfers({super.key});

  @override
  ConsumerState<KitTvTransfers> createState() => _KitTvTransfersState();
}

class _KitTvTransfersState extends ConsumerState<KitTvTransfers> {
  /// By transfer, so that the focus stays on the one it is on when another comes
  /// in above it.
  final _nodes = <int, FocusNode>{};
  static const _none = -1;
  int _first = _none;
  bool _landing = true;

  @override
  void dispose() {
    for (final n in _nodes.values) {
      n.dispose();
    }
    super.dispose();
  }

  void _check(bool lost) {
    final scope = FocusScope.of(context, createDependency: false);
    if (!lost && !(_landing && scope.hasFocus)) return;
    _landing = false;
    final node = _nodes[_first];
    if (node?.context?.mounted ?? false) node!.requestFocus();
  }

  FocusNode _node(int id) =>
      _nodes.putIfAbsent(id, () => FocusNode(debugLabel: 'tv transfer $id'));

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

  void _menu(KitTransfer t) {
    final tv = KitTvTheme.read(context);
    showKitTvMenu(
      context,
      title: t.title,
      rows: [
        if (t.isActive)
          KitMenuItem(
            label: t.jobs.length > 1 ? tv.words.cancelAll : 'Cancel',
            art: tv.icon(KitTvIcon.cancelMenu),
            onSelected: () => _cancel(t),
          ),
        if (t.retryable.isNotEmpty)
          KitMenuItem(
            label: t.failed.length > 1
                ? 'Retry the ${t.failed.length} that failed'
                : 'Retry',
            art: tv.icon(KitTvIcon.retryMenu),
            onSelected: () => _retry(t),
          ),
        KitMenuItem(label: 'Close', art: tv.icon(KitTvIcon.closeMenu)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = KitTvLook.of(context);
    final all = ref.watch(transfersProvider).reversed.toList();
    final recent = ref.watch(recentTransfersProvider).valueOrNull ?? const [];
    final paused = ref.watch(queuePausedProvider);
    _first = all.firstOrNull?.id ?? _none;
    final tv = KitTvTheme.of(context);
    final words = tv.words;
    ref.listen(transfersProvider, (_, _) => _seen());
    _seen();
    return KitTvKeeper(
      onCheck: _check,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          KitTvHeader(
            title: words.transfers,
            detail: paused ? 'The queue is paused' : null,
            buttons: [
              if (paused || all.any((t) => t.waiting > 0))
                KitTvButton(
                  icon: paused ? KitTvIcon.play : KitTvIcon.pause,
                  label: paused ? words.resumeQueue : words.pauseQueue,
                  onPressed: ref.read(queuePausedProvider.notifier).toggle,
                ),
              if (all.any((t) => t.jobs.any((j) => j.isFinished)))
                KitTvButton(
                  icon: KitTvIcon.clearFinished,
                  label: words.clearFinished,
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
                      height: kitTvHeight(context, 56),
                      child: KitTvItem(
                        label: words.noTransfers,
                        focusNode: _node(_none),
                        onOpen: () {},
                        builder: (s) => Text(
                          words.noTransfers,
                          style: s.font(s.body, muted: true),
                        ),
                      ),
                    ),
                  for (final t in all)
                    Padding(
                      key: ValueKey(t.id),
                      padding: const EdgeInsets.only(bottom: Space.x2),
                      child: KitTvItem(
                        label: '${t.title}. ${_state(t, paused: paused)}',
                        focusNode: _node(t.id),
                        subject: t.id,
                        onOpen: () => _menu(t),
                        onMenu: () => _menu(t),
                        menuOnRight: true,
                        padding: const EdgeInsets.all(Space.x3),
                        builder: (s) => _transfer(s, t, paused: paused),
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
                        words.recent,
                        style: s.font(s.small, strong: true, muted: true),
                      ),
                    ),
                    // They can take the focus so that the page scrolls to them.
                    for (final it in recent.take(50))
                      KitTvItem(
                        label:
                            '${displayName(it.name)}, ${it.succeeded ? 'done' : 'failed'}',
                        onOpen: () {},
                        padding: const EdgeInsets.symmetric(
                          horizontal: Space.x3,
                          vertical: Space.x2,
                        ),
                        builder: (s) => Row(
                          children: [
                            _mark(s, failed: it.failed),
                            const SizedBox(width: Space.x3),
                            Expanded(
                              child: Text(
                                displayName(it.name),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: s.font(s.body),
                              ),
                            ),
                            const SizedBox(width: Space.x2),
                            Text(
                              it.failed ? 'Failed' : humanSize(it.size),
                              style: s.font(s.small, muted: true),
                            ),
                          ],
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ),
          const KitTvHint(text: 'OK shows what you can do. Back returns.'),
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

  Widget _mark(KitTvLook s, {required bool failed}) =>
      KitTvTheme.of(context).icon(
        failed ? KitTvIcon.failed : KitTvIcon.succeeded,
        size: 24,
        color: failed ? s.error : s.success,
      );

  static String _state(KitTransfer t, {required bool paused}) {
    if (t.failed.isNotEmpty && !t.isActive) {
      final why = t.failed.first.error;
      return why == null || why.trim().isEmpty
          ? 'The engine gave no reason.'
          : failureReason(why);
    }
    if (!t.isActive) return t.notice ?? t.route ?? '';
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

  Widget _transfer(KitTvLook s, KitTransfer t, {required bool paused}) {
    final progress = t.progress;
    final note = _state(t, paused: paused);
    return Row(
      children: [
        if (t.isActive)
          KitTvTheme.of(
            context,
          ).icon(KitTvIcon.running, size: 24, color: s.accent)
        else if (t.canceled)
          KitTvTheme.of(
            context,
          ).icon(KitTvIcon.canceled, size: 24, color: s.muted)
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
                        ? KitTvName(t.title, look: s, style: s.font(s.name))
                        : Text(
                            t.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: s.font(s.name),
                          ),
                  ),
                  if (t.isActive && progress != null)
                    Text(
                      '${percentOf(progress)}%',
                      style: s.font(s.name, strong: true),
                    ),
                ],
              ),
              if (t.isActive)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: Space.x2),
                  child: TransferLine(
                    value: t.isRunning ? progress : progress ?? 0,
                    color: t.isRunning ? s.accent : s.warning,
                  ),
                ),
              if (t.notice case final notice?)
                Text(
                  notice,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: s.font(s.small),
                )
              else if (note.isNotEmpty)
                KitTvName(note, look: s, style: s.font(s.small, muted: true)),
            ],
          ),
        ),
      ],
    );
  }
}

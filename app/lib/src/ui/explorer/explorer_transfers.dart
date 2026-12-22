import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/models/job.dart';
import '../../state/jobs_controller.dart';
import '../theme/tokens.dart';
import 'explorer_back.dart';
import 'explorer_form.dart';
import 'explorer_style.dart';
import 'explorer_transfers_parts.dart';
import 'explorer_transfers_state.dart';

export 'explorer_transfers_state.dart';

/// "2 transfers, 45%" with a thin bar. Opens [_TransferPanel] above it.
///
/// It never leaves the bar: with nothing to tell it is a plain icon, so the
/// finished transfers stay one click away.
class ExplorerTransferChip extends ConsumerStatefulWidget {
  const ExplorerTransferChip({
    super.key,
    required this.summary,
    required this.barWidth,
    this.short = false,
    this.onShowAll,
  });

  final TransferSummary summary;

  /// Shows [TransferSummary.short].
  final bool short;

  /// Width of the whole status bar, which the panel stays within.
  final double barWidth;

  /// Opens the full transfers list and the recent activity.
  final VoidCallback? onShowAll;

  static const _line = 48.0;

  /// Its width apart from the text.
  static double frameOf(TransferSummary s) =>
      Space.x2 * 2 +
      (_iconOf(s.mood) == null ? 0 : 16) +
      (s.text.isEmpty || _iconOf(s.mood) == null ? 0 : Space.x1) +
      (s.progress == null ? 0 : _line + Space.x2);

  static IconData? _iconOf(TransferMood mood) => switch (mood) {
    TransferMood.quiet => FluentIcons.arrow_swap_20_regular,
    TransferMood.busy => null,
    TransferMood.paused => FluentIcons.pause_20_regular,
    TransferMood.done => FluentIcons.checkmark_circle_20_regular,
    TransferMood.canceled => FluentIcons.dismiss_circle_20_regular,
    TransferMood.failed => FluentIcons.warning_20_filled,
  };

  @override
  ConsumerState<ExplorerTransferChip> createState() =>
      _ExplorerTransferChipState();
}

class _ExplorerTransferChipState extends ConsumerState<ExplorerTransferChip> {
  final _portal = OverlayPortalController();
  final _link = LayerLink();
  final _chipFocus = FocusNode(debugLabel: 'Transfers');
  final _panelFocus = FocusScopeNode(debugLabel: 'Transfers panel');

  @override
  void dispose() {
    ExplorerFloats.instance.remove(_close);
    _chipFocus.dispose();
    _panelFocus.dispose();
    super.dispose();
  }

  void _toggle() {
    if (_portal.isShowing) return _close();
    setState(_portal.show);
    ExplorerFloats.instance.add(_close);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _portal.isShowing) _panelFocus.requestFocus();
    });
  }

  void _close({bool refocus = false}) {
    if (!_portal.isShowing) return;
    setState(_portal.hide);
    ExplorerFloats.instance.remove(_close);
    // On closing, not on opening: what finishes while the panel is open was
    // seen as well.
    ref.read(seenTransfersProvider.notifier).markAll();
    if (refocus) _chipFocus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final s = ExplorerStyle.of(context);
    final sum = widget.summary;
    final icon = ExplorerTransferChip._iconOf(sum.mood);
    final color = switch (sum.mood) {
      TransferMood.quiet || TransferMood.canceled => s.c.textMuted,
      TransferMood.busy => s.c.primary,
      TransferMood.paused => s.c.warning,
      TransferMood.done => s.c.success,
      TransferMood.failed => s.c.error,
    };
    final open = _portal.isShowing;
    final text = widget.short ? sum.short : sum.text;
    return TapRegion(
      groupId: this,
      child: CompositedTransformTarget(
        link: _link,
        child: OverlayPortal(
          controller: _portal,
          overlayChildBuilder: _panel,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _Announcer(summary: sum),
              Tooltip(
                message: open ? 'Hide transfers' : 'Show transfers',
                excludeFromSemantics: true,
                child: MergeSemantics(
                  child: Semantics(
                    expanded: open,
                    label: 'Transfers',
                    child: SizedBox(
                      height: explorerHeight(
                        context,
                        ExplorerSizing.of(context).statusButton,
                      ),
                      child: TextButton(
                        focusNode: _chipFocus,
                        onPressed: _toggle,
                        style: statusButtonStyle(
                          context,
                          s,
                          on: open,
                          padding: const EdgeInsets.symmetric(
                            horizontal: Space.x2,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (icon != null)
                              Icon(icon, size: 16, color: color),
                            if (text.isNotEmpty) ...[
                              if (icon != null) const SizedBox(width: Space.x1),
                              Text(
                                text,
                                maxLines: 1,
                                softWrap: false,
                                style: sum.mood == TransferMood.failed
                                    ? TextStyle(color: s.c.error)
                                    : null,
                              ),
                            ],
                            if (sum.progress case final v?) ...[
                              const SizedBox(width: Space.x2),
                              SizedBox(
                                width: ExplorerTransferChip._line,
                                child: TransferLine(value: v, color: color),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _panel(BuildContext context) {
    final s = ExplorerStyle.of(context);
    // The chip can sit left of the middle of a narrow window, so the panel
    // lines up with it only as far as it stays on screen.
    final width = (widget.barWidth - Space.x4).clamp(0.0, 380.0);
    final chip = this.context.findRenderObject() as RenderBox?;
    final edge = chip == null || !chip.hasSize
        ? 0.0
        : chip.localToGlobal(Offset(chip.size.width, 0)).dx;
    final shift = (width + Space.x2 - edge).clamp(0.0, double.infinity);
    return Align(
      alignment: Alignment.topLeft,
      child: CompositedTransformFollower(
        link: _link,
        showWhenUnlinked: false,
        targetAnchor: Alignment.topRight,
        followerAnchor: Alignment.bottomRight,
        offset: Offset(shift, -Space.x2),
        child: TapRegion(
          groupId: this,
          onTapOutside: (_) => _close(),
          // The panel floats, but the shell is still its parent for keys.
          // Nothing pressed in here may reach it, or Delete would act on the
          // files behind the panel.
          child: Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onKeyEvent: (_, _) => KeyEventResult.skipRemainingHandlers,
            child: Shortcuts(
              shortcuts: WidgetsApp.defaultShortcuts,
              child: CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.escape): () =>
                      _close(refocus: true),
                },
                child: FocusScope(
                  node: _panelFocus,
                  child: Container(
                    width: width,
                    constraints: BoxConstraints(
                      maxHeight: (MediaQuery.sizeOf(context).height - 200)
                          .clamp(140.0, 440.0),
                    ),
                    clipBehavior: Clip.antiAlias,
                    decoration: BoxDecoration(
                      color: s.flyout,
                      borderRadius: BorderRadius.circular(Radii.md),
                      border: Border.all(color: s.c.borderStrong),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x38000000),
                          blurRadius: 24,
                          offset: Offset(0, 8),
                        ),
                      ],
                    ),
                    child: Material(
                      type: MaterialType.transparency,
                      child: Semantics(
                        scopesRoute: true,
                        explicitChildNodes: true,
                        label: 'Transfers',
                        child: _TransferPanel(
                          onShowAll: widget.onShowAll == null
                              ? null
                              : () {
                                  _close();
                                  widget.onShowAll!();
                                },
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The transfers, newest first, one row per user action.
class _TransferPanel extends ConsumerStatefulWidget {
  const _TransferPanel({this.onShowAll});
  final VoidCallback? onShowAll;

  @override
  ConsumerState<_TransferPanel> createState() => _TransferPanelState();
}

class _TransferPanelState extends ConsumerState<_TransferPanel> {
  final _open = <int>{};

  @override
  Widget build(BuildContext context) {
    final s = ExplorerStyle.of(context);
    final all = ref.watch(explorerTransfersProvider);
    final paused = ref.watch(queuePausedProvider);
    // One list entry per line, so a transfer of thousands of items builds only
    // the lines on screen.
    final lines = <(ExplorerTransfer, Job?)>[
      for (final t in all.reversed) ...[
        (t, null),
        if (_open.contains(t.id) && t.jobs.length > 1)
          for (final j in t.jobs) (t, j),
      ],
    ];
    final flat = statusButtonStyle(
      context,
      s,
      padding: const EdgeInsets.symmetric(horizontal: Space.x2),
      height: ExplorerSizing.of(context).touch ? 48 : 28,
    );
    final line = Divider(height: 1, thickness: 1, color: s.c.border);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            Space.x4,
            Space.x2,
            Space.x2,
            Space.x2,
          ),
          // The buttons go below the title when large text needs the room.
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                'Transfers',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: s.c.text,
                ),
              ),
              Wrap(
                children: [
                  // The engine cannot pause what already runs, only hold back
                  // what has not started.
                  if (paused || all.any((t) => t.waiting > 0))
                    Tooltip(
                      message: paused
                          ? 'Start the waiting transfers'
                          : 'Hold back the waiting transfers. '
                                'Running ones finish.',
                      child: TextButton.icon(
                        style: flat,
                        onPressed: ref
                            .read(queuePausedProvider.notifier)
                            .toggle,
                        icon: Icon(
                          paused
                              ? FluentIcons.play_20_regular
                              : FluentIcons.pause_20_regular,
                          size: 16,
                        ),
                        label: Text(paused ? 'Resume queue' : 'Pause queue'),
                      ),
                    ),
                  TextButton(
                    style: flat,
                    onPressed: all.any((t) => t.jobs.any((j) => j.isFinished))
                        ? ref
                              .read(jobsControllerProvider.notifier)
                              .clearFinished
                        : null,
                    child: const Text('Clear finished'),
                  ),
                ],
              ),
            ],
          ),
        ),
        line,
        if (lines.isEmpty)
          Padding(
            padding: const EdgeInsets.all(Space.x4),
            child: Text(
              'No transfers',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: s.c.textMuted),
            ),
          )
        else
          Flexible(
            child: ListView.builder(
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              itemCount: lines.length,
              itemBuilder: (_, i) {
                final (t, job) = lines[i];
                if (job != null) {
                  return TransferItemRow(key: ValueKey(job.id), job: job);
                }
                return Column(
                  key: ValueKey('transfer ${t.id}'),
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (i > 0) line,
                    TransferRow(
                      transfer: t,
                      expanded: _open.contains(t.id),
                      onExpand: () =>
                          setState(() => _open.remove(t.id) || _open.add(t.id)),
                    ),
                  ],
                );
              },
            ),
          ),
        if (widget.onShowAll != null) ...[
          line,
          Padding(
            padding: const EdgeInsets.all(Space.x1),
            child: TextButton(
              style: flat,
              onPressed: widget.onShowAll,
              child: const Text('Show all and recent activity'),
            ),
          ),
        ],
      ],
    );
  }
}

/// Tells a screen reader when transfers end, without reading out every percent
/// on the way.
class _Announcer extends StatelessWidget {
  const _Announcer({required this.summary});
  final TransferSummary summary;

  @override
  Widget build(BuildContext context) {
    final news = switch (summary.mood) {
      TransferMood.done => 'All transfers done',
      TransferMood.canceled => 'Transfers canceled',
      TransferMood.failed => 'Transfers: ${summary.short}',
      _ => null,
    };
    return Semantics(
      container: true,
      liveRegion: news != null,
      label: news,
      // An empty area would be dropped from the accessibility tree.
      child: const SizedBox(width: 1, height: 1),
    );
  }
}

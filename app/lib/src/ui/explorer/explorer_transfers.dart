import 'dart:math';

import '../../state/display_name.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/models/job.dart';
import '../../state/jobs_controller.dart';
import '../layout_kit/transfers.dart';
import '../layout_kit/transfers_open.dart';
import '../theme/tokens.dart';
import 'explorer_command_bar_button.dart';
import 'explorer_form.dart';
import 'explorer_style.dart';
import 'explorer_transfers_parts.dart';

export '../layout_kit/transfers.dart';

/// "Transfers" in the command bar, with a ring that fills and how many there are.
/// [_TransferPanel] opens below it: when it is pressed, and by itself when a
/// transfer starts.
///
/// It never leaves the bar and always has its name where there is room for one,
/// so the transfers are in the same place all the time.
class ExplorerTransfersButton extends ConsumerStatefulWidget {
  const ExplorerTransfersButton({
    super.key,
    required this.width,
    required this.height,
    required this.text,
    this.named = true,
    this.onShowAll,
  });

  static const label = 'Transfers';

  /// The room to keep free beside it, for how far they are.
  static double noteWidth(BuildContext context, TextStyle text) =>
      widthOf(context, '00%', text) + Space.x2;

  /// How much more it takes to say that transfers failed. No button leaves the
  /// bar for that, but names of others do.
  static double failedWidth(BuildContext context, TextStyle text) =>
      widthOf(context, '99 failed', text) - widthOf(context, '00%', text);

  static double widthOf(BuildContext context, String text, TextStyle style) {
    final p = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final width = p.width.ceilToDouble() + 1;
    p.dispose();
    return width;
  }

  /// Of the button without a note. It gets wider for one where there is room.
  final double width;
  final double height;
  final TextStyle text;

  /// Shows [label], and not only the icon.
  final bool named;

  /// Opens the full transfers list and the recent activity.
  final VoidCallback? onShowAll;

  @override
  ConsumerState<ExplorerTransfersButton> createState() =>
      _ExplorerTransfersButtonState();
}

class _ExplorerTransfersButtonState
    extends ConsumerState<ExplorerTransfersButton>
    with KitTransfersAnchor {
  final _button = FocusNode(debugLabel: 'Transfers');
  final _panelFocus = FocusScopeNode(debugLabel: 'Transfers panel');

  @override
  void dispose() {
    _button.dispose();
    _panelFocus.dispose();
    super.dispose();
  }

  @override
  void transfersAsked() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted && transfersPortal.isShowing) _panelFocus.requestFocus();
  });

  void _toggle() => transfersPortal.isShowing
      ? closeTransfers()
      : ref.read(transfersListProvider.notifier).open();

  @override
  Widget build(BuildContext context) {
    followTransfersList();
    final s = ExplorerStyle.of(context);
    final sum = ref.watch(transferSummaryProvider);
    final (icon, color) = switch (sum.mood) {
      TransferMood.failed => (FluentIcons.warning_20_filled, s.c.error),
      TransferMood.paused => (FluentIcons.pause_20_regular, s.c.warning),
      TransferMood.done => (
        FluentIcons.checkmark_circle_20_regular,
        s.c.success,
      ),
      TransferMood.busy => (
        FluentIcons.arrow_bidirectional_up_down_20_regular,
        s.c.primary,
      ),
      _ => (FluentIcons.arrow_bidirectional_up_down_20_regular, s.c.text),
    };
    final open = transfersPortal.isShowing;
    final style = widget.text.copyWith(
      color: sum.mood == TransferMood.failed ? s.c.error : s.c.textMuted,
    );
    return LayoutBuilder(
      builder: (context, box) {
        // The first of them that fits.
        var note = '';
        var noteWidth = 0.0;
        if (widget.named) {
          for (final text in {sum.note, sum.short}) {
            if (sum.note.isEmpty) break;
            final width =
                ExplorerTransfersButton.widthOf(context, text, style) +
                Space.x2;
            // [_Announcer] beside it takes 1.
            if (1 + widget.width + width > box.maxWidth) continue;
            (note, noteWidth) = (text, width);
            break;
          }
        }
        return TapRegion(
          groupId: this,
          child: OverlayPortal.overlayChildLayoutBuilder(
            controller: transfersPortal,
            overlayChildBuilder: _panel,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _Announcer(summary: sum),
                Semantics(
                  expanded: open,
                  child: ExplorerCommandButton(
                    width: widget.width + noteWidth,
                    height: widget.height,
                    text: widget.text,
                    focusNode: _button,
                    icon: _Ring(
                      icon: icon,
                      color: color,
                      progress: sum.progress,
                      track: s.c.borderStrong,
                    ),
                    name: sum.text.isEmpty
                        ? ExplorerTransfersButton.label
                        : '${ExplorerTransfersButton.label}: ${sum.text}',
                    detail: open ? 'Hide transfers' : 'Show transfers',
                    label: widget.named ? ExplorerTransfersButton.label : null,
                    note: note.isEmpty
                        ? null
                        : Text(displayText(note), maxLines: 1, style: style),
                    on: open,
                    press: _toggle,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _panel(BuildContext context, OverlayChildLayoutInfo at) {
    final s = ExplorerStyle.of(context);
    final button = MatrixUtils.transformRect(
      at.childPaintTransform,
      Offset.zero & at.childSize,
    );
    final width = (at.overlaySize.width - Space.x4).clamp(0.0, 380.0);
    final left = (button.right - width).clamp(
      Space.x2,
      max(Space.x2, at.overlaySize.width - width - Space.x2),
    );
    final top = button.bottom + Space.x1;
    // Placed, not a follower of a layer: the tooltips in here have to work out
    // where they are, and Flutter cannot do that through a follower.
    return Stack(
      children: [
        Positioned(
          left: left.toDouble(),
          top: top,
          width: width,
          child: TapRegion(
            groupId: this,
            onTapOutside: (_) => closeTransfers(),
            child: KitTransfersLeave(
              onUse: () {
                if (!_panelFocus.hasFocus) _panelFocus.requestFocus();
              },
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
                      const SingleActivator(LogicalKeyboardKey.escape): () {
                        closeTransfers();
                        _button.requestFocus();
                      },
                    },
                    child: FocusScope(
                      node: _panelFocus,
                      child: Container(
                        constraints: BoxConstraints(
                          maxHeight: (at.overlaySize.height - top - Space.x5)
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
                                      closeTransfers();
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
        ),
      ],
    );
  }
}

/// The icon, inside a ring that fills while there is [progress].
class _Ring extends StatelessWidget {
  const _Ring({
    required this.icon,
    required this.color,
    required this.progress,
    required this.track,
  });
  final IconData icon;
  final Color color;
  final double? progress;
  final Color track;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 18,
    child: progress == null
        ? Icon(icon, size: 18, color: color)
        : Stack(
            alignment: Alignment.center,
            children: [
              Icon(icon, size: 11, color: color),
              Positioned.fill(
                child: CircularProgressIndicator(
                  value: progress,
                  strokeWidth: 2,
                  color: color,
                  backgroundColor: track,
                ),
              ),
            ],
          ),
  );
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
    final all = ref.watch(transfersProvider);
    final paused = ref.watch(queuePausedProvider);
    // One list entry per line, so a transfer of thousands of items builds only
    // the lines on screen.
    final lines = <(KitTransfer, Job?)>[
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
        line,
        KitOpenTransfersSwitch(
          style: TextStyle(fontSize: 12, color: s.c.text),
          accent: s.c.primary,
          height: ExplorerSizing.of(context).touch ? 48 : 34,
          padding: const EdgeInsets.symmetric(horizontal: Space.x3),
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

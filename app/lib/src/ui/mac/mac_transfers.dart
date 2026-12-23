import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../layout_kit/back.dart';
import '../layout_kit/text_size.dart';
import '../layout_kit/transfers.dart';
import '../theme/tokens.dart';
import 'mac_button.dart';
import 'mac_icons.dart';
import 'mac_panels.dart';
import 'mac_style.dart';
import 'mac_transfers_popover.dart';

/// Whether the list under the transfers button is open.
final macTransfersOpenProvider = StateProvider<bool>((_) => false);

/// The transfers in the toolbar: a ring that fills, and below it the list. It
/// never opens by itself, and what failed is marked until it was looked at.
class MacTransfersButton extends ConsumerStatefulWidget {
  const MacTransfersButton({super.key, this.shown = true});

  /// Without room for the button only its list is left, below where it would be.
  final bool shown;

  @override
  ConsumerState<MacTransfersButton> createState() => _MacTransfersButtonState();
}

class _MacTransfersButtonState extends ConsumerState<MacTransfersButton> {
  final _portal = OverlayPortalController();

  @override
  void initState() {
    super.initState();
    // Left open when the toolbar was last there.
    final open = _open;
    scheduleMicrotask(() => open.state = false);
  }

  @override
  void dispose() {
    KitFloats.instance.remove(_close);
    super.dispose();
  }

  late final StateController<bool> _open = ref.read(
    macTransfersOpenProvider.notifier,
  );

  void _toggle() => _open.state = !_open.state;
  void _close() => _open.state = false;

  void _changed(bool open) {
    if (open == _portal.isShowing) return;
    if (open) {
      setState(_portal.show);
      KitFloats.instance.add(_close);
      return;
    }
    setState(_portal.hide);
    KitFloats.instance.remove(_close);
    // On closing: what ends while the list is open was seen as well.
    ref.read(seenTransfersProvider.notifier).markAll();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(macTransfersOpenProvider, (_, open) => _changed(open));
    final s = MacStyle.of(context);
    final sum = ref.watch(transferSummaryProvider);
    final color = switch (sum.mood) {
      TransferMood.failed => s.app.error,
      TransferMood.paused => s.app.warning,
      TransferMood.done => s.app.success,
      _ => s.accent,
    };
    final quiet =
        sum.mood == TransferMood.quiet || sum.mood == TransferMood.canceled;
    return TapRegion(
      groupId: this,
      child: OverlayPortal.overlayChildLayoutBuilder(
        controller: _portal,
        overlayChildBuilder: _popover,
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (!widget.shown)
              SizedBox(height: s.size.capsule)
            else
              MacCapsule(
                children: [
                  MacToolbarButton(
                    glyph: sum.mood == TransferMood.failed
                        ? Glyph.warning
                        : Glyph.transfers,
                    label: 'Transfers',
                    tooltip: sum.text.isEmpty ? null : 'Transfers: ${sum.text}',
                    on: _portal.isShowing,
                    onPressed: _toggle,
                  ),
                ],
              ),
            if (!quiet && widget.shown)
              IgnorePointer(
                child: SizedBox.square(
                  dimension: MacSizes.transferRing,
                  child: CustomPaint(
                    painter: MacRing(
                      // Not measured yet: a ring without a beginning.
                      progress:
                          sum.progress ??
                          (sum.mood == TransferMood.busy ? 0 : 1),
                      color: color,
                      track: s.barLine,
                    ),
                  ),
                ),
              ),
            _News(sum),
          ],
        ),
      ),
    );
  }

  Widget _popover(BuildContext context, OverlayChildLayoutInfo at) {
    final s = MacStyle.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final width = min(
      MacSizes.transfers.width * textScaleOf(context),
      at.overlaySize.width - Space.x4,
    );
    final button = MatrixUtils.transformRect(
      at.childPaintTransform,
      Offset.zero & at.childSize,
    );
    final double left = (button.center.dx - width / 2).clamp(
      Space.x2,
      max(Space.x2, at.overlaySize.width - width - Space.x2),
    );
    final top = button.bottom + Space.x2;
    return Stack(
      children: [
        Positioned(
          left: left,
          top: top,
          width: width,
          child: TapRegion(
            groupId: this,
            onTapOutside: (_) => _close(),
            child: MacOwnKeys(
              onClose: _close,
              child: Container(
                constraints: BoxConstraints(
                  maxHeight: max(
                    120,
                    min(
                      MacSizes.transfers.height,
                      at.overlaySize.height - top - Space.x3,
                    ),
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: s.menu,
                  borderRadius: BorderRadius.circular(MacSizes.menuRadius),
                  border: Border.all(
                    color: Colors.black.withValues(alpha: dark ? .5 : .12),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: dark ? .4 : .2),
                      blurRadius: 24,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: Material(
                  type: MaterialType.transparency,
                  child: Semantics(
                    scopesRoute: true,
                    explicitChildNodes: true,
                    label: 'Transfers',
                    child: MacTransfersPopover(onClose: _close),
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

/// A ring that fills clockwise from the top.
class MacRing extends CustomPainter {
  const MacRing({
    required this.progress,
    required this.color,
    required this.track,
  });

  final double progress;
  final Color color;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    const width = 2.0;
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = width;
    final ring = (Offset.zero & size).deflate(width / 2);
    canvas
      ..drawOval(ring, pen..color = track)
      ..drawArc(ring, -pi / 2, 2 * pi * progress, false, pen..color = color);
  }

  @override
  bool shouldRepaint(MacRing old) =>
      old.progress != progress || old.color != color || old.track != track;
}

/// Tells a screen reader when transfers end, and not every percent on the way.
class _News extends StatelessWidget {
  const _News(this.summary);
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
      // An empty area would be dropped from what a screen reader sees.
      child: const SizedBox(width: 1, height: 1),
    );
  }
}

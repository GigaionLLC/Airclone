import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../overflow_name.dart';
import '../theme/tokens.dart';
import 'transfers.dart';
import 'transfers_open.dart';

/// The list of transfers where there is no room beside the files: a strip that
/// opens by itself under them, and covers nothing. It has what is on its way in
/// a line or two, and the way to the whole list.
///
/// Put it in the column of the shell, above a bar at the bottom. It is empty
/// while [watchTransfersList] says no, or when the user asked for the list: a
/// shell then opens the whole one.
class KitTransfersStrip extends ConsumerWidget {
  const KitTransfersStrip({
    super.key,
    required this.closeIcon,
    this.color,
    this.touch = false,
  });

  final Widget closeIcon;

  /// Behind it; a raised surface when null.
  final Color? color;
  final bool touch;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shown = watchTransfersList(context, ref);
    if (!shown || ref.watch(transfersListProvider) == TransfersShown.asked) {
      return const SizedBox.shrink();
    }
    final c = AircloneTheme.of(context);
    final all = [
      for (final t in ref.watch(transfersProvider).reversed)
        if (!t.isCommand) t,
    ];
    final active = all.where((t) => t.isActive);
    final lines = (active.isEmpty ? all : active).take(2).toList();
    final side = touch ? 48.0 : 32.0;
    final text = TextStyle(fontSize: 13, color: c.text);
    return KitTransfersLeave(
      child: Material(
        key: const ValueKey('transfers-strip'),
        color: color ?? c.surfaceRaised,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: c.borderStrong)),
          ),
          child: Semantics(
            container: true,
            explicitChildNodes: true,
            label: 'Transfers',
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const SizedBox(width: Space.x4),
                    Expanded(
                      child: Text(
                        'Transfers',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                    TextButton(
                      onPressed: ref.read(transfersListProvider.notifier).open,
                      style: TextButton.styleFrom(
                        minimumSize: Size(side, side),
                        visualDensity: VisualDensity.standard,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: const Text('Show all'),
                    ),
                    IconButton(
                      tooltip: 'Hide transfers',
                      onPressed: () => closeTransfersList(ref),
                      constraints: BoxConstraints.tightFor(
                        width: side,
                        height: side,
                      ),
                      padding: EdgeInsets.zero,
                      visualDensity: VisualDensity.standard,
                      style: IconButton.styleFrom(
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      color: c.textMuted,
                      icon: closeIcon,
                    ),
                    const SizedBox(width: Space.x1),
                  ],
                ),
                for (final t in lines) _Line(t, style: text),
                KitOpenTransfersSwitch(
                  style: TextStyle(fontSize: 12, color: c.textMuted),
                  accent: c.primary,
                  height: touch ? 48 : 34,
                  padding: const EdgeInsets.symmetric(horizontal: Space.x3),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.transfer, {required this.style});
  final KitTransfer transfer;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final c = AircloneTheme.of(context);
    final t = transfer;
    final failed = t.failed.isNotEmpty;
    final progress = t.progress;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.x4, 0, Space.x4, Space.x2),
      child: MergeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: t.ofRemote
                      ? OverflowName(
                          t.title,
                          style: failed
                              ? style.copyWith(color: c.error)
                              : style,
                        )
                      : Text(
                          t.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: failed
                              ? style.copyWith(color: c.error)
                              : style,
                        ),
                ),
                if (t.isActive && progress != null)
                  Text('${percentOf(progress)}%', style: style),
              ],
            ),
            if (t.notice case final notice?)
              Text(
                notice,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: style.copyWith(fontSize: 12, color: c.textMuted),
              ),
            if (t.isActive) ...[
              const SizedBox(height: Space.x1),
              ExcludeSemantics(
                child: LinearProgressIndicator(
                  value: progress ?? 0,
                  minHeight: 4,
                  color: c.primary,
                  backgroundColor: c.border,
                  borderRadius: BorderRadius.circular(Radii.full),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

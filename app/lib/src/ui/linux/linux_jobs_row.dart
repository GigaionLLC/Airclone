/// The transfers, in the side bar and, while that is not on the screen, as a
/// button. One of the two is always in sight, also when there is nothing to say,
/// so that everybody knows where they are.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/bandwidth_controller.dart';
import '../../state/engine_controller.dart';
import '../../state/shell_layout.dart';
import '../format.dart';
import '../layout_kit/transfers.dart';
import '../layout_kit/transfers_open.dart';
import '../overflow_name.dart' show widestName;
import 'linux_bubble.dart';
import 'linux_button.dart';
import 'linux_icons.dart';
import 'linux_jobs_bubble.dart';
import 'linux_sidebar_row.dart';
import 'linux_style.dart';

/// What the one line is about, the most urgent first.
enum LinuxJobsMood { engine, failed, running, paused, limit, done, quiet }

/// The one line, and [more] for the tooltip and a screen reader. [progress] is
/// null where there is no ring to fill.
@immutable
class LinuxJobsNews {
  const LinuxJobsNews(
    this.mood,
    this.text, {
    String? more,
    this.progress,
    String? note,
  }) : more = more ?? text,
       note = note ?? text;

  /// Nothing goes on, and nothing did that was not seen.
  static const none = LinuxJobsNews(LinuxJobsMood.quiet, '');

  final LinuxJobsMood mood;
  final String text;
  final String more;
  final double? progress;

  /// What stands behind the name "Transfers".
  final String note;

  Glyph get glyph => switch (mood) {
    LinuxJobsMood.engine => Glyph.warning,
    LinuxJobsMood.failed => Glyph.error,
    LinuxJobsMood.paused => Glyph.pause,
    LinuxJobsMood.done => Glyph.success,
    _ => Glyph.transfers,
  };

  /// Said aloud when it comes, unlike every percent on the way.
  bool get isNews =>
      mood == LinuxJobsMood.engine ||
      mood == LinuxJobsMood.failed ||
      mood == LinuxJobsMood.done;

  @override
  bool operator ==(Object other) =>
      other is LinuxJobsNews &&
      other.mood == mood &&
      other.text == text &&
      other.more == more &&
      other.note == note &&
      other.progress == progress;

  @override
  int get hashCode => Object.hash(mood, text, more, progress, note);
}

/// Null while nothing runs, no failure is unseen, no limit is set and the engine
/// is ready.
final linuxJobsNewsProvider = Provider<LinuxJobsNews?>((ref) {
  final phase = ref.watch(engineControllerProvider.select((e) => e.phase));
  final engine = switch (phase) {
    EnginePhase.ready ||
    EnginePhase.idle ||
    EnginePhase.locating ||
    EnginePhase.starting => null,
    EnginePhase.needsPassword => 'Password needed',
    EnginePhase.notInstalled => 'Engine missing',
    EnginePhase.error => 'Engine error',
    EnginePhase.provisioning => 'Setting up the engine\u2026',
  };
  if (engine != null) {
    return LinuxJobsNews(
      LinuxJobsMood.engine,
      engine,
      note: '',
      more: switch (phase) {
        EnginePhase.needsPassword => 'The engine needs your password',
        EnginePhase.notInstalled => 'The engine is not installed',
        EnginePhase.error => 'The engine does not run',
        _ => 'The engine is starting',
      },
    );
  }
  final rate = ref.watch(bandwidthControllerProvider);
  final limit = rate.isLimited ? 'Limit ${rateLabel(rate.rate)}' : null;
  String and(String text) => limit == null ? text : '$text. $limit';
  final sum = ref.watch(transferSummaryProvider);
  final active = [
    for (final t in ref.watch(transfersProvider))
      if (t.isActive && !t.isCommand) t,
  ];
  return switch (sum.mood) {
    TransferMood.failed => LinuxJobsNews(
      LinuxJobsMood.failed,
      // The failure first: a narrow side bar cuts the rest.
      active.isEmpty ? sum.text : sum.short,
      note: sum.short,
      more: and(sum.text),
      progress: active.isEmpty ? null : sum.progress ?? 0,
    ),
    TransferMood.busy => LinuxJobsNews(
      LinuxJobsMood.running,
      active.length == 1
          ? active.single.title
          : '${active.length} jobs running',
      note: sum.note,
      more: and(sum.text),
      progress: sum.progress ?? 0,
    ),
    TransferMood.paused => LinuxJobsNews(
      LinuxJobsMood.paused,
      sum.text,
      note: sum.short,
      more: and(sum.text),
    ),
    _ when limit != null => LinuxJobsNews(LinuxJobsMood.limit, limit),
    TransferMood.done ||
    TransferMood.canceled => LinuxJobsNews(LinuxJobsMood.done, sum.text),
    TransferMood.quiet => null,
  };
});

/// Its ring, or its sign.
Widget _sign(LinuxStyle s, LinuxJobsNews news, {required Color ink}) {
  final bad =
      news.mood == LinuxJobsMood.engine || news.mood == LinuxJobsMood.failed;
  return SizedBox.square(
    dimension: LinuxSizes.sidebarIcon,
    child: switch (news.progress) {
      final v? => LinuxRing(value: v, color: bad ? s.color.dangerText : null),
      null => LinuxIcon(
        news.glyph,
        size: LinuxSizes.sidebarIcon,
        color: bad ? s.color.dangerText : ink,
      ),
    },
  );
}

/// Tells a screen reader what [_News] says, and nothing in between.
class _Aloud extends StatelessWidget {
  const _Aloud(this.news);
  final LinuxJobsNews news;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    liveRegion: news.isNews,
    label: news.isNews ? news.more : null,
    // An empty area would be dropped from the accessibility tree.
    child: const SizedBox(width: 1, height: 1),
  );
}

/// What the row and the button have in common: the list hangs from them, and also
/// opens by itself when a transfer starts. In a narrow window it does not:
/// `LinuxNarrowShell` has a strip for that.
mixin _HasList<T extends ConsumerStatefulWidget>
    on ConsumerState<T>, KitTransfersAnchor<T> {
  bool get _open => transfersPortal.isShowing;

  void _toggle() {
    final now = ref.read(transfersListProvider);
    // In a narrow window what opened by itself is only the strip.
    now == TransfersShown.asked ||
            now == TransfersShown.byItself && !LinuxScope.read(context).narrow
        ? closeTransfers()
        : ref.read(transfersListProvider.notifier).open();
  }

  /// [child] with the list below it, or [beside] it. [inset] is what of it is not
  /// painted.
  Widget _hung(
    Widget child, {
    bool beside = false,
    EdgeInsets inset = EdgeInsets.zero,
  }) => TapRegion(
    groupId: this,
    child: OverlayPortal.overlayChildLayoutBuilder(
      controller: transfersPortal,
      overlayChildBuilder: (context, at) => LinuxHungBubble(
        anchor: inset.deflateRect(
          MatrixUtils.transformRect(
            at.childPaintTransform,
            Offset.zero & at.childSize,
          ),
        ),
        width: LinuxSizes.jobsBubble,
        label: 'Transfers',
        group: this,
        beside: beside,
        takesKeyboard: ref.read(transfersListProvider) == TransfersShown.asked,
        onClose: closeTransfers,
        child: KitTransfersLeave(
          child: LinuxJobsBubble(
            showAll: () {
              closeTransfers();
              ref.read(jobsDockExpandedProvider.notifier).state = true;
            },
          ),
        ),
      ),
      child: child,
    ),
  );
}

/// At the bottom of the side bar, always there and always with its name.
class LinuxJobsRow extends ConsumerStatefulWidget {
  const LinuxJobsRow({super.key});

  @override
  ConsumerState<LinuxJobsRow> createState() => _LinuxJobsRowState();
}

class _LinuxJobsRowState extends ConsumerState<LinuxJobsRow>
    with KitTransfersAnchor, _HasList {
  @override
  Widget build(BuildContext context) {
    // Over the files the side bar goes away again.
    final hangs = !LinuxScope.of(context).sidebarFloats;
    if (hangs) {
      followTransfersList();
      ref.watch(transfersListProvider);
    }
    final now = ref.watch(linuxJobsNewsProvider) ?? LinuxJobsNews.none;
    final s = LinuxStyle.of(context);
    final row = LinuxSidebarRow(
      glyph: now.glyph,
      icon: _sign(s, now, ink: s.color.sidebarText),
      // Without the engine there are none.
      label: now.mood == LinuxJobsMood.engine ? now.text : 'Transfers',
      note: now.note,
      state: now.more.isEmpty ? null : now.more,
      tooltip: now.more.isEmpty ? 'Transfers' : now.more,
      open: _open,
      onTap: _toggle,
    );
    return Padding(
      padding: const EdgeInsets.only(
        bottom: LinuxSizes.sidebarInset - LinuxSizes.sidebarRowGap / 2,
      ),
      child: Stack(
        children: [
          _Aloud(now),
          hangs
              ? _hung(
                  row,
                  beside: true,
                  inset: const EdgeInsets.symmetric(
                    horizontal: LinuxSizes.sidebarInset,
                    vertical: LinuxSizes.sidebarRowGap / 2,
                  ),
                )
              : row,
        ],
      ),
    );
  }
}

/// The same for the header and for the strip at the bottom, while the side bar is
/// not on the screen. Its name stands beside it where there is [room].
class LinuxJobsButton extends ConsumerStatefulWidget {
  const LinuxJobsButton({super.key, this.room = 0});

  /// How wide it can be.
  final double room;

  @override
  ConsumerState<LinuxJobsButton> createState() => _LinuxJobsButtonState();
}

class _LinuxJobsButtonState extends ConsumerState<LinuxJobsButton>
    with KitTransfersAnchor, _HasList {
  @override
  Widget build(BuildContext context) {
    final hangs = !LinuxScope.of(context).narrow;
    if (hangs) {
      followTransfersList();
      ref.watch(transfersListProvider);
    }
    final now = ref.watch(linuxJobsNewsProvider) ?? LinuxJobsNews.none;
    final s = LinuxStyle.of(context);
    final said = now.more.isEmpty
        ? 'Transfers'
        : now.mood == LinuxJobsMood.engine
        ? now.more
        : 'Transfers: ${now.more}';
    const inset = 10.0;
    const gap = 6.0;
    final named =
        widestName(context, const ['Transfers'], style: s.body) +
        LinuxSizes.sidebarIcon +
        gap +
        2 * inset;
    final button = named <= widget.room
        ? Tooltip(
            message: said,
            excludeFromSemantics: true,
            child: Semantics(
              container: true,
              button: true,
              label: said,
              excludeSemantics: true,
              onTap: _toggle,
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  onTap: _toggle,
                  borderRadius: BorderRadius.circular(LinuxSizes.radius),
                  splashFactory: NoSplash.splashFactory,
                  hoverColor: s.color.hover,
                  focusColor: s.color.hover,
                  child: Ink(
                    height: s.size.button,
                    padding: const EdgeInsets.symmetric(horizontal: inset),
                    decoration: BoxDecoration(
                      color: _open ? s.color.buttonOpen : null,
                      borderRadius: BorderRadius.circular(LinuxSizes.radius),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _sign(s, now, ink: s.color.text),
                        const SizedBox(width: gap),
                        Text('Transfers', maxLines: 1, style: s.body),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          )
        : Stack(
            alignment: Alignment.center,
            children: [
              LinuxButton(
                glyph: now.glyph,
                // The sign stands over it, since it can be a ring.
                iconSize: 0,
                label: said,
                on: _open,
                onPressed: _toggle,
              ),
              IgnorePointer(
                child: ExcludeSemantics(
                  child: _sign(s, now, ink: s.color.text),
                ),
              ),
            ],
          );
    return Stack(
      alignment: Alignment.center,
      children: [_Aloud(now), hangs ? _hung(button) : button],
    );
  }
}

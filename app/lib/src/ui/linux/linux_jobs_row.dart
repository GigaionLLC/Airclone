/// The running jobs, in the side bar and, while that is not on the screen, as a
/// button. One of the two is always in sight: a job, a failure or a limit must
/// never be hidden by the size of the window.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/bandwidth_controller.dart';
import '../../state/engine_controller.dart';
import '../format.dart';
import '../layout_kit/transfers.dart';
import 'linux_button.dart';
import 'linux_icons.dart';
import 'linux_jobs_bubble.dart';
import 'linux_sidebar_row.dart';
import 'linux_style.dart';

/// What the one line is about, the most urgent first.
enum LinuxJobsMood { engine, failed, running, paused, limit, done }

/// The one line, and [more] for the tooltip and a screen reader. [progress] is
/// null where there is no ring to fill.
@immutable
class LinuxJobsNews {
  const LinuxJobsNews(this.mood, this.text, {String? more, this.progress})
    : more = more ?? text;

  final LinuxJobsMood mood;
  final String text;
  final String more;
  final double? progress;

  Glyph get glyph => switch (mood) {
    LinuxJobsMood.engine => Glyph.warning,
    LinuxJobsMood.failed => Glyph.error,
    LinuxJobsMood.paused => Glyph.pause,
    LinuxJobsMood.done => Glyph.success,
    LinuxJobsMood.running || LinuxJobsMood.limit => Glyph.transfers,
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
      other.progress == progress;

  @override
  int get hashCode => Object.hash(mood, text, more, progress);
}

/// Null while nothing runs, no failure is unseen, no limit is set and the engine
/// is ready.
final linuxJobsNewsProvider = Provider<LinuxJobsNews?>((ref) {
  final phase = ref.watch(engineControllerProvider.select((e) => e.phase));
  final engine = switch (phase) {
    EnginePhase.ready => null,
    EnginePhase.needsPassword => 'Password needed',
    EnginePhase.notInstalled => 'Engine missing',
    EnginePhase.error => 'Engine error',
    _ => 'Starting\u2026',
  };
  if (engine != null) {
    return LinuxJobsNews(
      LinuxJobsMood.engine,
      engine,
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
      more: and(sum.text),
      progress: active.isEmpty ? null : sum.progress ?? 0,
    ),
    TransferMood.busy => LinuxJobsNews(
      LinuxJobsMood.running,
      active.length == 1
          ? active.single.title
          : '${active.length} jobs running',
      more: and(sum.text),
      progress: sum.progress ?? 0,
    ),
    TransferMood.paused => LinuxJobsNews(
      LinuxJobsMood.paused,
      sum.text,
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

/// At the bottom of the side bar. Nothing while there is nothing to say.
class LinuxJobsRow extends ConsumerStatefulWidget {
  const LinuxJobsRow({super.key});

  @override
  ConsumerState<LinuxJobsRow> createState() => _LinuxJobsRowState();
}

class _LinuxJobsRowState extends ConsumerState<LinuxJobsRow> {
  bool _open = false;

  Future<void> _show(BuildContext row) async {
    setState(() => _open = true);
    await showLinuxJobs(
      context,
      ref,
      // What is painted of the row.
      anchor: const EdgeInsets.symmetric(
        horizontal: LinuxSizes.sidebarInset,
        vertical: LinuxSizes.sidebarRowGap / 2,
      ).deflateRect(linuxPlaceOf(row)),
      beside: true,
    );
    if (mounted) setState(() => _open = false);
  }

  @override
  Widget build(BuildContext context) {
    final news = ref.watch(linuxJobsNewsProvider);
    if (news == null && !_open) return const SizedBox.shrink();
    // It stays under its bubble, whatever is done in there.
    final now = news ?? const LinuxJobsNews(LinuxJobsMood.done, 'All done');
    final s = LinuxStyle.of(context);
    return Padding(
      padding: const EdgeInsets.only(
        bottom: LinuxSizes.sidebarInset - LinuxSizes.sidebarRowGap / 2,
      ),
      child: Stack(
        children: [
          _Aloud(now),
          Builder(
            builder: (context) => LinuxSidebarRow(
              glyph: now.glyph,
              icon: _sign(s, now, ink: s.color.sidebarText),
              label: now.text,
              state: now.more == now.text ? null : now.more,
              tooltip: now.more,
              open: _open,
              onTap: () => unawaited(_show(context)),
            ),
          ),
        ],
      ),
    );
  }
}

/// The same small, for the header and for the strip at the bottom. Nothing while
/// there is nothing to say.
class LinuxJobsButton extends ConsumerStatefulWidget {
  const LinuxJobsButton({super.key});

  @override
  ConsumerState<LinuxJobsButton> createState() => _LinuxJobsButtonState();
}

class _LinuxJobsButtonState extends ConsumerState<LinuxJobsButton> {
  bool _open = false;

  Future<void> _show(BuildContext button) async {
    setState(() => _open = true);
    await showLinuxJobs(context, ref, anchor: linuxPlaceOf(button));
    if (mounted) setState(() => _open = false);
  }

  @override
  Widget build(BuildContext context) {
    final news = ref.watch(linuxJobsNewsProvider);
    if (news == null && !_open) return const SizedBox.shrink();
    final now = news ?? const LinuxJobsNews(LinuxJobsMood.done, 'All done');
    final s = LinuxStyle.of(context);
    return Stack(
      alignment: Alignment.center,
      children: [
        _Aloud(now),
        Builder(
          builder: (context) => LinuxButton(
            glyph: now.glyph,
            // The sign stands over it, since it can be a ring.
            iconSize: 0,
            label: now.more,
            on: _open,
            onPressed: () => unawaited(_show(context)),
          ),
        ),
        IgnorePointer(
          child: ExcludeSemantics(child: _sign(s, now, ink: s.color.text)),
        ),
      ],
    );
  }
}

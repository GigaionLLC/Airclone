import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// How long one of the app's own animations should take: [normal], or no time
/// at all when the user asked their device for less motion (DESIGN.md rule 5).
///
/// For movement and fades. A progress spinner is not decoration, it says that
/// work is going on, so it keeps turning.
Duration motionDuration(BuildContext context, Duration normal) =>
    MediaQuery.maybeDisableAnimationsOf(context) ?? false
    ? Duration.zero
    : normal;

/// Programmatic scrolling that honours [motionDuration]. A scroll position
/// refuses to animate over zero time, so less motion means jumping there.
extension MotionScroll on ScrollController {
  void glideTo(
    BuildContext context,
    double offset, {
    required Duration duration,
    Curve curve = Curves.easeOut,
  }) {
    final d = motionDuration(context, duration);
    if (d > Duration.zero) {
      animateTo(offset, duration: d, curve: curve);
    } else if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      // Asked for while widgets are being built, when a jump may not move
      // anything on screen; it waits for the end of this frame.
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (hasClients) jumpTo(offset);
      });
    } else {
      jumpTo(offset);
    }
  }
}

/// [MotionScroll] for a pager.
extension MotionPage on PageController {
  void glideToPage(
    BuildContext context,
    int page, {
    required Duration duration,
    Curve curve = Curves.easeOutCubic,
  }) {
    final d = motionDuration(context, duration);
    if (d > Duration.zero) {
      animateToPage(page, duration: d, curve: curve);
    } else {
      jumpToPage(page);
    }
  }
}

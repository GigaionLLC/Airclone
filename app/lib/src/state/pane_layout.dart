import 'dart:math';

import 'package:flutter/widgets.dart' show Axis;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'arranged_layout.dart';

/// Dual-pane layout state: the persisted split *ratio* (how the two panes share
/// the work area), the persisted *orientation* choice, and the phone-only
/// opt-in split toggle. The pure helpers below (clamp/resolve/cycle) are kept
/// free of Riverpod/BuildContext so they can be unit-tested in isolation.

/// The split ratio can never let either pane collapse below this fraction of
/// the work area — dragging the divider is clamped to `[kMinSplitRatio,
/// kMaxSplitRatio]` so both panes always stay usable.
const double kMinSplitRatio = 0.2;
const double kMaxSplitRatio = 0.8;

/// The bottom Transfers / Recent-activity dock can never be dragged shorter
/// than this nor taller than [kMaxJobsDockFraction] of the work area (the file
/// panes must survive).
///
/// The floor is not a taste call: it is the dock's 30px tab strip plus the
/// Transfers panel's own header plus one job row. At the old 90 the panel's
/// header alone did not fit, and dragging the dock to its minimum overflowed
/// it — a debug-mode overflow stripe, and in release a header clipped mid-row.
const double kMinJobsDockHeight = 140;
const double kMaxJobsDockFraction = 0.8;

/// Default dock height — what the dock was fixed at before it became
/// resizable, so an existing install opens looking exactly the same.
const double kDefaultJobsDockHeight = 240;

/// The dock with nothing but its tab strip.
const double kFoldedJobsDockHeight = 31;

/// Clamp a dock height against the [available] work-area height. [available]
/// <= 0 (a first layout pass) leaves the height alone bar the floor. The panes
/// above it [keep] that much: they are what the window is for, and without the
/// room for its least the dock is folded to its tab strip. Pure — unit-tested.
double clampJobsDockHeight(double height, double available, {double keep = 0}) {
  if (keep > 0 && available > 0) {
    final room = available - keep;
    if (room < kMinJobsDockHeight) return kFoldedJobsDockHeight;
    return min(clampJobsDockHeight(height, available), room);
  }
  final max = available > 0
      ? (available * kMaxJobsDockFraction)
      : double.infinity;
  // A viewport too short for even the minimum keeps the dock at that minimum
  // rather than inverting the range (max < min would throw in clamp()).
  if (max <= kMinJobsDockHeight) return kMinJobsDockHeight;
  return height.clamp(kMinJobsDockHeight, max).toDouble();
}

/// The console below the files can never be dragged shorter than this, which is
/// its title, a few lines of output, the preview and the input. The files keep
/// [kMinAboveConsole]. Both are for text of the normal size.
const double kMinConsoleHeight = 168;
const double kMinAboveConsole = 120;
const double kDefaultConsoleHeight = 240;

/// What the console cannot do without, with text [scale] times as large: its
/// title with the folder, one line that says what would run, and the input.
double leastConsole(double scale) => 108 + 28 * scale;

/// The same without that line, and without the edge to drag.
double leastConsoleRows(double scale) => 76 + 15 * scale;

/// What a pane with a console needs: the least of both, some room to drag the
/// edge between them, and what a pane has above its files, which is most in
/// Airclone Style: its toolbar, its tabs and the names of the columns.
double leastPaneWithConsole(double scale) =>
    156 + (kMinConsoleHeight + kMinAboveConsole) * scale;

/// Clamp the height of the console against the [available] height of its pane,
/// with text [scale] times as large. Where there is no room for the least of
/// both, each has half, but the console never less than [leastConsole] while
/// there is that much. Pure — unit-tested.
double clampConsoleHeight(double height, double available, {double scale = 1}) {
  final least = max(kMinConsoleHeight * scale, leastConsole(scale));
  final most = available - kMinAboveConsole * scale;
  if (most < least) {
    return min(max(available / 2, leastConsole(scale)), max(available, 0));
  }
  return height.clamp(least, most).toDouble();
}

/// Below this main-axis width (dp) an *adaptive* split stacks the panes
/// (Column) instead of placing them side-by-side (Row) — a phone in portrait
/// gets a top/bottom split, a wide tablet/desktop gets left/right.
const double kSideBySideBreakpoint = 600;

/// Clamp a raw split ratio so neither pane collapses. Pure — unit-tested.
double clampSplitRatio(double ratio) =>
    ratio.clamp(kMinSplitRatio, kMaxSplitRatio).toDouble();

/// How the two panes are arranged. [adaptive] picks side-by-side vs stacked
/// from the available width; the other two force one layout regardless.
enum PaneSplitOrientation {
  adaptive,
  sideBySide,
  stacked;

  String get label => switch (this) {
    PaneSplitOrientation.adaptive => 'Adaptive',
    PaneSplitOrientation.sideBySide => 'Side by side',
    PaneSplitOrientation.stacked => 'Stacked',
  };
}

/// Resolve an [orientation] + available [width] to a concrete layout axis:
/// [Axis.horizontal] = side-by-side (Row, drag the divider left/right),
/// [Axis.vertical] = stacked (Column, drag the divider up/down). Pure so the
/// width→axis decision is unit-tested without pumping a widget.
Axis resolveSplitAxis(
  PaneSplitOrientation orientation,
  double width, {
  double breakpoint = kSideBySideBreakpoint,
}) => switch (orientation) {
  PaneSplitOrientation.sideBySide => Axis.horizontal,
  PaneSplitOrientation.stacked => Axis.vertical,
  PaneSplitOrientation.adaptive =>
    width >= breakpoint ? Axis.horizontal : Axis.vertical,
};

/// The next orientation in the manual cycle (adaptive → side-by-side →
/// stacked → adaptive), used by the phone's one-button orientation control.
PaneSplitOrientation nextOrientation(PaneSplitOrientation o) => switch (o) {
  PaneSplitOrientation.adaptive => PaneSplitOrientation.sideBySide,
  PaneSplitOrientation.sideBySide => PaneSplitOrientation.stacked,
  PaneSplitOrientation.stacked => PaneSplitOrientation.adaptive,
};

/// Persisted dual-pane split ratio (fraction of the work area given to the
/// first pane — left when side-by-side, top when stacked). Default 0.5 (the
/// old fixed 50/50). Always stored/served clamped so a corrupt/legacy value
/// can never collapse a pane.
class PaneSplitRatio extends Notifier<double> {
  late String _key;

  /// Per key, so a layout that comes back has its size at once.
  final _known = <String, double>{};

  @override
  double build() {
    _key = ref.watch(
      arrangedLayoutProvider.select((l) => sizeKey(l, 'pane_split_ratio')),
    );
    if (_known[_key] case final known?) return known;
    _load(_key);
    return 0.5;
  }

  Future<void> _load(String key) async {
    try {
      final p = await SharedPreferences.getInstance();
      final v = p.getDouble(key);
      // Another layout meanwhile.
      if (key != _key) return;
      if (v != null) state = _known[key] = clampSplitRatio(v);
    } catch (_) {
      // keep default
    }
  }

  /// Set the ratio (clamped), then persist.
  Future<void> set(double v) async {
    final next = clampSplitRatio(v);
    if (next == state) return; // no change — skip the write/notify
    final key = _key;
    state = _known[key] = next;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setDouble(key, next);
    } catch (_) {
      // best-effort
    }
  }
}

/// The split fraction of the first pane (0.2..0.8), persisted across launches.
final paneSplitRatioProvider = NotifierProvider<PaneSplitRatio, double>(
  PaneSplitRatio.new,
);

/// Persisted height (dp) of the bottom Transfers / Recent-activity dock. Stored
/// unclamped-by-viewport (the work area's height isn't known here) — the widget
/// clamps against the live layout via [clampJobsDockHeight] on every build, so
/// a dock dragged tall on a big monitor doesn't swallow a small one.
class JobsDockHeight extends Notifier<double> {
  late String _key;

  /// Per key, so a layout that comes back has its size at once.
  final _known = <String, double>{};

  @override
  double build() {
    _key = ref.watch(
      arrangedLayoutProvider.select((l) => sizeKey(l, 'jobs_dock_height')),
    );
    if (_known[_key] case final known?) return known;
    _load(_key);
    return kDefaultJobsDockHeight;
  }

  Future<void> _load(String key) async {
    try {
      final p = await SharedPreferences.getInstance();
      final v = p.getDouble(key);
      // Another layout meanwhile.
      if (key != _key) return;
      if (v != null && v.isFinite) {
        state = _known[key] = v < kMinJobsDockHeight ? kMinJobsDockHeight : v;
      }
    } catch (_) {
      // keep default
    }
  }

  /// Set the height (floored at [kMinJobsDockHeight]), then persist.
  Future<void> set(double v) async {
    final next = v.isFinite && v > kMinJobsDockHeight ? v : kMinJobsDockHeight;
    if (next == state) return; // no change — skip the write/notify
    final key = _key;
    state = _known[key] = next;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setDouble(key, next);
    } catch (_) {
      // best-effort
    }
  }
}

/// The bottom dock's height in dp, persisted across launches.
final jobsDockHeightProvider = NotifierProvider<JobsDockHeight, double>(
  JobsDockHeight.new,
);

/// Persisted height (dp) of the console below the files, one for all tabs. Like
/// the dock's it is stored as it was dragged, and clamped where it is drawn.
class ConsoleHeight extends Notifier<double> {
  late String _key;

  /// Per key, so a layout that comes back has its size at once.
  final _known = <String, double>{};

  @override
  double build() {
    _key = ref.watch(
      arrangedLayoutProvider.select((l) => sizeKey(l, 'console_height')),
    );
    if (_known[_key] case final known?) return known;
    _load(_key);
    return kDefaultConsoleHeight;
  }

  Future<void> _load(String key) async {
    try {
      final p = await SharedPreferences.getInstance();
      final v = p.getDouble(key);
      // Another layout, or dragged meanwhile.
      if (key != _key || _known[key] != null) return;
      if (v != null && v.isFinite && v > 0) state = _known[key] = v;
    } catch (_) {
      // keep default
    }
  }

  Future<void> set(double v) async {
    if (!v.isFinite || v <= 0 || v == state) return;
    final key = _key;
    state = _known[key] = v;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setDouble(key, v);
    } catch (_) {
      // best-effort
    }
  }
}

final consoleHeightProvider = NotifierProvider<ConsoleHeight, double>(
  ConsoleHeight.new,
);

/// Persisted orientation choice for the dual-pane split (default [adaptive]).
class PaneSplitOrientationController extends Notifier<PaneSplitOrientation> {
  static const _key = 'pane_split_orientation';

  @override
  PaneSplitOrientation build() {
    _load();
    return PaneSplitOrientation.adaptive;
  }

  Future<void> _load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final name = p.getString(_key);
      if (name == null) return;
      state = PaneSplitOrientation.values.firstWhere(
        (o) => o.name == name,
        orElse: () => PaneSplitOrientation.adaptive,
      );
    } catch (_) {
      // keep default
    }
  }

  Future<void> set(PaneSplitOrientation o) async {
    if (o == state) return;
    state = o;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_key, o.name);
    } catch (_) {
      // best-effort
    }
  }

  /// Advance through the manual cycle (adaptive → side-by-side → stacked).
  Future<void> cycle() => set(nextOrientation(state));
}

/// The active dual-pane orientation choice.
final paneSplitOrientationProvider =
    NotifierProvider<PaneSplitOrientationController, PaneSplitOrientation>(
      PaneSplitOrientationController.new,
    );

/// Phone-only opt-in: whether the mobile browser shows a second pane. Session
/// state (default single-pane) — the desktop shell has its own dual-pane
/// toggle ([singlePaneProvider]).
final mobileSplitProvider = StateProvider<bool>((_) => false);

/// Whether the explorer shows a single wide pane (default) or
/// the dual-pane commander. Toggled from the top bar.
final singlePaneProvider = StateProvider<bool>((ref) => true);

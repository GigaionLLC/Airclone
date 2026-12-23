/// Columns side by side, scrolled sideways. This is the only owner of that
/// position: nothing else in the column view scrolls sideways.
library;

import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../theme/motion.dart';
import 'mac_style.dart';

/// Lays out [children], each as wide as [widths] says, and works out from those
/// widths alone what to scroll:
///
/// - When [shown] changes, just as far as it takes to see the last column, and
///   above all the [active] one, where the keyboard is. In view already means
///   that nothing moves.
/// - When there is less room, only if that cuts off the active column.
/// - Never while the user is scrolling, or while [held].
class MacColumnStrip extends StatefulWidget {
  const MacColumnStrip({
    super.key,
    required this.widths,
    required this.children,
    required this.last,
    required this.active,
    required this.shown,
    this.after = 0,
    this.held = false,
    this.start,
    this.onScrolled,
    this.onInView,
  });

  final List<double> widths;
  final List<Widget> children;

  /// The column of the open folder, and the one the keyboard is in. The preview
  /// that can follow them is neither.
  final int last;
  final int active;

  /// What the columns show. A new value is a reason to look where they are.
  final Object shown;

  /// Room to keep free behind the last column for what comes next to it, as far
  /// as there is any.
  final double after;

  /// Something is being dragged.
  final bool held;

  /// Where to begin; null is where the last column can be seen.
  final double? start;
  final ValueChanged<double>? onScrolled;

  /// Which columns can be seen, at least in part. Told after a frame.
  final ValueChanged<Set<int>>? onInView;

  @override
  State<MacColumnStrip> createState() => MacColumnStripState();
}

class MacColumnStripState extends State<MacColumnStrip> {
  late final _scroll = ScrollController(initialScrollOffset: widget.start ?? 0);

  /// The room there was in the last frame.
  double? _room;

  /// The strip is moving by itself, to here.
  double? _going;

  /// So wide that the position can stay when columns at the end go away.
  double _least = 0;
  Set<int>? _inView;

  double get _offset => _scroll.hasClients ? _scroll.offset : 0;
  double get _total => widget.widths.fold(0, (sum, w) => sum + w);

  (double, double) _edges(int column) {
    var from = 0.0;
    for (var i = 0; i < column; i++) {
      from += widget.widths[i];
    }
    return (from, from + widget.widths[column]);
  }

  @override
  void initState() {
    super.initState();
    _least = widget.start ?? 0;
    _scroll.addListener(_scrolled);
    if (widget.start == null) _afterFrame(() => _reveal(jump: true));
  }

  @override
  void didUpdateWidget(MacColumnStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.shown != widget.shown) _afterFrame(_reveal);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _afterFrame(VoidCallback run) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) run();
    });
  }

  void _scrolled() {
    widget.onScrolled?.call(_offset);
    // Room that was kept at the end is let go of as it leaves the view.
    if (_least > _total && _offset < _least - (_room ?? 0)) {
      _afterFrame(() => setState(() {}));
      WidgetsBinding.instance.ensureVisualUpdate();
    }
    _tellInView();
  }

  /// Scrolls by [by] because a drag is at the edge. True when it moved.
  bool scrollBy(double by) {
    if (!_scroll.hasClients) return false;
    final most = math.max(0.0, _total - (_room ?? 0));
    final to = (_offset + by).clamp(0.0, math.max(most, _offset)).toDouble();
    if (to == _offset) return false;
    _scroll.jumpTo(to);
    return true;
  }

  bool get _userScrolls =>
      _going == null &&
      _scroll.hasClients &&
      _scroll.position.isScrollingNotifier.value;

  void _reveal({bool jump = false}) {
    final room = _room;
    if (room == null || !_scroll.hasClients || widget.held || _userScrolls) {
      return;
    }
    final at = _going ?? _offset;
    var to = at;
    void show((double, double) edges) {
      final (from, end) = edges;
      if (end > to + room) to = end - room;
      if (from < to) to = from;
    }

    final (from, end) = _edges(widget.last);
    show((from, end + math.min(widget.after, math.max(0, room - end + from))));
    show(_edges(widget.active));
    if ((to - at).abs() < .5) return;
    // It may be past what the columns fill, where the free room is.
    setState(() => _going = to);
    _afterFrame(() => _go(to, jump: jump));
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _go(double to, {required bool jump}) {
    if (!_scroll.hasClients) return;
    if (widget.held) {
      _going = null;
      return;
    }
    final time = jump ? Duration.zero : motionDuration(context, MacStyle.slide);
    if (time == Duration.zero) {
      _scroll.jumpTo(to);
      _going = null;
      return;
    }
    _scroll.position
        .moveTo(to, duration: time, curve: Curves.easeOutCubic)
        .whenComplete(() {
          if (_going == to) _going = null;
        });
  }

  void _roomChanged(double room) {
    final was = _room;
    _room = room;
    if (was == null || was == room) return;
    final (from, end) = _edges(widget.active);
    final fit = from >= _offset - .5 && end <= _offset + was + .5;
    final cut = end > _offset + room + .5;
    if (fit && cut && !widget.held) {
      _afterFrame(() {
        if (_scroll.hasClients) {
          _scroll.jumpTo(math.min(math.max(0, end - room), from));
        }
      });
    }
  }

  void _tellInView() {
    final tell = widget.onInView;
    final room = _room;
    if (tell == null || room == null) return;
    final seen = <int>{};
    var from = 0.0;
    for (var i = 0; i < widget.widths.length; i++) {
      final end = from + widget.widths[i];
      if (end > _offset + 1 && from < _offset + room - 1) seen.add(i);
      from = end;
    }
    if (setEquals(seen, _inView)) return;
    _inView = seen;
    _afterFrame(() => tell(seen));
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      _roomChanged(box.maxWidth);
      final total = _total;
      // The columns at the end may just have gone. The rest stay where they are.
      final start = _scroll.hasClients ? _offset : widget.start ?? 0;
      _least = math.max(start, _going ?? 0) + box.maxWidth;
      _inView = null;
      _afterFrame(_tellInView);
      return Scrollbar(
        controller: _scroll,
        // Lists inside have their own.
        notificationPredicate: (n) =>
            n.depth == 0 && n.metrics.axis == Axis.horizontal,
        child: SingleChildScrollView(
          controller: _scroll,
          scrollDirection: Axis.horizontal,
          primary: false,
          physics: const ClampingScrollPhysics(),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (i, child) in widget.children.indexed)
                SizedBox(width: widget.widths[i], child: child),
              if (_least > total) SizedBox(width: _least - total),
            ],
          ),
        ),
      );
    },
  );
}

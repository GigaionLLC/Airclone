import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../state/explorer_view.dart';
import '../fixed_pitch_grid.dart';
import '../layout_kit/item_layout.dart';

/// Blank space beside the details rows.
const double explorerDetailsInset = 12;

/// Rows of the Details view, [width] wide with the blank edges.
KitItemLayout explorerRowsLayout(double width, double rowHeight) =>
    KitItemLayout.rows(
      width,
      rowHeight,
      inset: const Offset(explorerDetailsInset, 4),
    );

/// The items of the other flat views. [denseRow] is how high a row of names is,
/// and [tile] an item of Tiles with the gap below it.
/// With [corners] there is room for a button beside the smaller icons. [fill]: see
/// [KitItemLayout.cells]. [text] is how much larger than normal names are: they
/// keep their lines, and icons their size.
KitItemLayout explorerCellsLayout(
  ExplorerView view,
  Size pane, {
  double denseRow = 26,
  double tile = 75,
  bool fill = false,
  bool corners = false,
  double text = 1,
}) {
  final more = math.max(0.0, text - 1);
  // Two lines under an icon, three beside one.
  final under = 2 * 15 * more;
  final beside = math.max(0.0, 3 * 17 * text + 8 - 71);
  final (Size cell, Size gap) = switch (view) {
    ExplorerView.extraLarge => (Size(291, 292 + under), const Size(24, 1)),
    ExplorerView.large => (
      Size(109 * (1 + more * .6), 132 + under),
      const Size(8, 1),
    ),
    ExplorerView.medium => (
      Size((corners ? 125 : 75) * (1 + more * .8), 84 + under),
      const Size(5, 1),
    ),
    ExplorerView.small => (
      Size(310 * (1 + more * .8), denseRow + 17 * more),
      const Size(4, 0),
    ),
    ExplorerView.tiles => (
      Size(254 * (1 + more * .8), tile + beside),
      Size(4, tile < 75 ? 1 : 4),
    ),
    _ => (Size(230 * (1 + more * .8), denseRow + 17 * more), const Size(4, 0)),
  };
  return KitItemLayout.cells(
    pane,
    cell,
    gap: gap,
    fill: fill,
    sideways: view == ExplorerView.list,
  );
}

/// Rows under headings, [head] high each. An item is found by its place among
/// the rows on screen, so those of a folded group have none.
class ExplorerGroupsLayout implements KitItemLayout {
  ExplorerGroupsLayout(
    double width,
    this.rowHeight, {
    required this.head,
    required this.counts,
  }) : _rows = explorerRowsLayout(width, rowHeight) {
    var top = inset.dy;
    var first = 0;
    for (final n in counts) {
      _tops.add(top);
      _firsts.add(first);
      top += head + n * rowHeight;
      first += n;
    }
  }

  final double rowHeight;
  final double head;

  /// How many rows each group shows: none when it is folded.
  final List<int> counts;

  /// The same rows without headings, for how wide they are.
  final KitItemLayout _rows;

  /// Where each heading begins, and the first row after it.
  final _tops = <double>[];
  final _firsts = <int>[];

  @override
  FixedPitchGridGeometry get grid => _rows.grid;
  @override
  Offset get inset => _rows.inset;
  @override
  bool get sideways => false;
  @override
  Axis get axis => Axis.vertical;
  @override
  int get lanes => 1;
  @override
  double get stride => rowHeight;
  @override
  double get lead => inset.dy;
  @override
  double startOf(Rect r) => r.top;
  @override
  double endOf(Rect r) => r.bottom;

  /// The group that row [index] is in.
  int groupOf(int index) {
    for (var g = counts.length - 1; g > 0; g--) {
      if (index >= _firsts[g] && counts[g] > 0) return g;
    }
    return 0;
  }

  int firstOf(int group) => _firsts[group];

  Rect headRect(int group) =>
      _rows.rect(0).topLeft.translate(0, _tops[group] - inset.dy) &
      Size(_rows.rect(0).width, head);

  /// The group whose heading is at [p].
  int? headAt(Offset p) {
    for (var g = 0; g < counts.length; g++) {
      if (headRect(g).contains(p)) return g;
    }
    return null;
  }

  @override
  Rect rect(int index) {
    final g = groupOf(index);
    final row = _rows.rect(0);
    return Rect.fromLTWH(
      row.left,
      _tops[g] + head + (index - _firsts[g]) * rowHeight,
      row.width,
      rowHeight,
    );
  }

  @override
  int? indexAt(Offset p, int count) => inside(p & Size.zero, count).firstOrNull;

  @override
  List<int> inside(Rect box, int count) {
    final row = _rows.rect(0);
    if (box.right < row.left || box.left >= row.right) return const [];
    return [
      for (var g = 0; g < counts.length; g++)
        if (counts[g] > 0)
          for (
            var i = math.max(0, _rowAt(box.top, g));
            i < counts[g] && _top(g, i) <= box.bottom;
            i++
          )
            if (_top(g, i) + rowHeight > box.top) _firsts[g] + i,
    ].where((i) => i < count).toList();
  }

  double _top(int g, int i) => _tops[g] + head + i * rowHeight;
  int _rowAt(double y, int g) => ((y - _top(g, 0)) / rowHeight).floor();

  @override
  int firstAt(double scroll) {
    for (var g = 0; g < counts.length; g++) {
      if (counts[g] == 0) continue;
      final i = math.max(0, _rowAt(scroll + rowHeight / 2, g));
      if (i < counts[g]) return _firsts[g] + i;
    }
    return 0;
  }

  /// Folding a group leaves what is above it in place, and so does this.
  @override
  bool sameLinesAs(KitItemLayout o) =>
      o is ExplorerGroupsLayout && stride == o.stride;
}

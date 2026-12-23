import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../fixed_pitch_grid.dart';

/// Where every item sits in the scrolled area of a view of files. Hit
/// testing, the selection box, the arrow keys and scrolling to an item all use
/// this, so items need not be built to be found.
///
/// Items come in lines along the scroll direction, [lanes] to a line. A line is
/// a row, or in a view that scrolls [sideways], a column.
@immutable
class KitItemLayout {
  const KitItemLayout._(this.grid, this.inset, {this.sideways = false});

  /// One row per item, in a view [width] wide with [inset] blank around the rows.
  factory KitItemLayout.rows(
    double width,
    double rowHeight, {
    Offset inset = Offset.zero,
  }) {
    final room = math.max(1.0, width - 2 * inset.dx);
    return KitItemLayout._(
      FixedPitchGridDelegate(
        columnPitch: room,
        rowPitch: rowHeight,
      ).geometryFor(room),
      inset,
    );
  }

  /// Cells side by side. [cell] is the distance from one to the next, of which
  /// [gap] stays blank between them. With [fill] the columns share the whole
  /// width of the [pane], where the blank space beside them would be much of it.
  ///
  /// [sideways]: from top to bottom, and then the next column. [above] stays
  /// blank besides, for what scrolls away with the items.
  factory KitItemLayout.cells(
    Size pane,
    Size cell, {
    Size gap = Size.zero,
    double inset = 10,
    bool fill = false,
    bool sideways = false,
    double above = 0,
  }) {
    final room = math.max(
      1.0,
      (sideways ? pane.height : pane.width) - 2 * inset,
    );
    final delegate = sideways
        // The same grid lying on its side.
        ? FixedPitchGridDelegate(
            columnPitch: cell.height,
            rowPitch: cell.width,
            columnGap: gap.height,
            rowGap: gap.width,
          )
        : FixedPitchGridDelegate(
            columnPitch: fill
                ? room / math.max(1, room ~/ cell.width)
                : cell.width,
            rowPitch: cell.height,
            columnGap: gap.width,
            rowGap: gap.height,
          );
    return KitItemLayout._(
      delegate.geometryFor(room),
      Offset(inset, inset + above),
      sideways: sideways,
    );
  }

  final FixedPitchGridGeometry grid;

  /// Blank space around the grid.
  final Offset inset;
  final bool sideways;

  Axis get axis => sideways ? Axis.horizontal : Axis.vertical;
  int get lanes => grid.columns;

  /// Distance between the starts of two lines.
  double get stride => grid.delegate.rowPitch;

  /// Blank space before the first line.
  double get lead => sideways ? inset.dx : inset.dy;

  double startOf(Rect r) => sideways ? r.left : r.top;
  double endOf(Rect r) => sideways ? r.right : r.bottom;

  static Rect _turned(Rect r) =>
      Rect.fromLTWH(r.top, r.left, r.height, r.width);

  Rect rect(int index) {
    final r = grid.rectOf(index);
    return (sideways ? _turned(r) : r).shift(inset);
  }

  int? indexAt(Offset p, int count) => inside(p & Size.zero, count).firstOrNull;

  /// The items [box] touches, in display order.
  List<int> inside(Rect box, int count) {
    final b = box.shift(-inset);
    return grid.indexesIn(sideways ? _turned(b) : b, count);
  }

  /// The first item of the line at [scroll].
  int firstAt(double scroll) =>
      math.max(0, ((scroll - lead) / stride + .5).floor()) * lanes;

  /// Whether items sit in other lines than in [o].
  bool sameLinesAs(KitItemLayout o) =>
      sideways == o.sideways && lanes == o.lanes && stride == o.stride;
}

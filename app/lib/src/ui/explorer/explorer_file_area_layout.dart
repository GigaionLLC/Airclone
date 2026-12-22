import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../state/explorer_view.dart';
import '../fixed_pitch_grid.dart';

/// Where every item sits in the scrolled area of one of the flat views. Hit
/// testing, the selection box, the arrow keys and scrolling to an item all use
/// this, so items need not be built to be found.
///
/// Items come in lines along the scroll direction, [lanes] to a line. A line is
/// a row, or in List, which scrolls [sideways], a column.
@immutable
class ExplorerItemLayout {
  const ExplorerItemLayout._(this.grid, this.inset, {this.sideways = false});

  /// One row per item, [width] wide with the blank edges.
  factory ExplorerItemLayout.details(double width, double rowHeight) =>
      ExplorerItemLayout._(
        FixedPitchGridDelegate(
          columnPitch: math.max(1, width - 2 * detailsInset),
          rowPitch: rowHeight,
        ).geometryFor(math.max(1, width - 2 * detailsInset)),
        const Offset(detailsInset, 4),
      );

  /// [denseRow] is how high a row of names is. With [fill] the columns share the
  /// whole width, where the blank space beside them would be much of it. With
  /// [corners] there is room for a button beside the smaller icons.
  factory ExplorerItemLayout.of(
    ExplorerView view,
    Size pane, {
    double denseRow = 26,
    bool fill = false,
    bool corners = false,
  }) {
    // Column pitch, row pitch, and the gaps inside them.
    final (double w, double h, double gapW, double gapH) = switch (view) {
      ExplorerView.extraLarge => (291, 291, 24, 2),
      ExplorerView.large => (109, 131, 8, 2),
      ExplorerView.medium => (corners ? 125 : 75, 83, 5, 2),
      ExplorerView.small => (310, denseRow, 4, 0),
      ExplorerView.tiles => (254, 75, 4, 4),
      _ => (230, denseRow, 4, 0),
    };
    const inset = 10.0;
    if (view != ExplorerView.list) {
      final room = math.max(1.0, pane.width - 2 * inset);
      return ExplorerItemLayout._(
        FixedPitchGridDelegate(
          columnPitch: fill ? room / math.max(1, room ~/ w) : w,
          rowPitch: h,
          columnGap: gapW,
          rowGap: gapH,
        ).geometryFor(room),
        const Offset(inset, inset),
      );
    }
    // The same grid lying on its side.
    return ExplorerItemLayout._(
      FixedPitchGridDelegate(
        columnPitch: h,
        rowPitch: w,
        columnGap: gapH,
        rowGap: gapW,
      ).geometryFor(math.max(1, pane.height - 2 * inset)),
      const Offset(inset, inset),
      sideways: true,
    );
  }

  /// Blank space beside the details rows.
  static const double detailsInset = 12;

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
  bool sameLinesAs(ExplorerItemLayout o) =>
      sideways == o.sideways && lanes == o.lanes && stride == o.stride;
}

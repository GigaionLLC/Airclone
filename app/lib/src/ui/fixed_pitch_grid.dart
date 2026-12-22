import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';

/// A grid whose columns keep their distance: a wider pane gets more columns,
/// not wider ones, and the width left over stays blank at the end side (the
/// right, or the left in a right-to-left layout).
///
/// Sizes come from the caller's design tokens.
class FixedPitchGridDelegate extends SliverGridDelegate {
  const FixedPitchGridDelegate({
    required this.columnPitch,
    required this.rowPitch,
    this.columnGap = 0,
    this.rowGap = 0,
  }) : assert(columnGap >= 0 && columnGap < columnPitch),
       assert(rowGap >= 0 && rowGap < rowPitch);

  /// Distance from the start of one column to the start of the next.
  final double columnPitch;

  /// Distance from the top of one row to the top of the next.
  final double rowPitch;

  /// The part of [columnPitch] that is space between cells.
  final double columnGap;

  /// The part of [rowPitch] that is space between cells.
  final double rowGap;

  /// Where the cells are in a pane [width] wide. Box selection and arrow keys
  /// must use this, so that they agree with what is drawn.
  FixedPitchGridGeometry geometryFor(
    double width, {
    bool rightToLeft = false,
  }) => FixedPitchGridGeometry(
    delegate: this,
    width: width,
    rightToLeft: rightToLeft,
  );

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) =>
      _FixedPitchGridLayout(
        geometryFor(
          constraints.crossAxisExtent,
          rightToLeft: axisDirectionIsReversed(constraints.crossAxisDirection),
        ),
      );

  @override
  bool shouldRelayout(FixedPitchGridDelegate oldDelegate) =>
      this != oldDelegate;

  @override
  bool operator ==(Object other) =>
      other is FixedPitchGridDelegate &&
      other.columnPitch == columnPitch &&
      other.rowPitch == rowPitch &&
      other.columnGap == columnGap &&
      other.rowGap == rowGap;

  @override
  int get hashCode => Object.hash(columnPitch, rowPitch, columnGap, rowGap);
}

/// The cells of a [FixedPitchGridDelegate] at one pane width, for hit testing.
///
/// Positions are relative to the top left of the grid's content: add the scroll
/// offset to a position in the pane, and take off any padding around the grid.
/// A plain list of rows is the same thing with a pitch as wide as the pane.
@immutable
class FixedPitchGridGeometry {
  FixedPitchGridGeometry({
    required this.delegate,
    required this.width,
    this.rightToLeft = false,
  }) : columns = math.max(
         1,
         // A pane exactly n columns wide must not lose one to rounding.
         ((width + precisionErrorTolerance) / delegate.columnPitch).floor(),
       );

  final FixedPitchGridDelegate delegate;
  final double width;
  final bool rightToLeft;

  /// How many cells a full row has. At least one, however narrow the pane.
  final int columns;

  double get cellWidth =>
      math.min(delegate.columnPitch - delegate.columnGap, math.max(0, width));

  double get cellHeight => delegate.rowPitch - delegate.rowGap;

  int rowCount(int itemCount) => (itemCount + columns - 1) ~/ columns;

  /// Height of the whole grid; the gap below the last row does not count.
  double heightOf(int itemCount) => itemCount <= 0
      ? 0
      : rowCount(itemCount) * delegate.rowPitch - delegate.rowGap;

  double _left(int column) {
    final start = column * delegate.columnPitch;
    return rightToLeft ? width - start - cellWidth : start;
  }

  double _top(int row) => row * delegate.rowPitch;

  Rect rectOf(int index) => Rect.fromLTWH(
    _left(index % columns),
    _top(index ~/ columns),
    cellWidth,
    cellHeight,
  );

  /// The item at [position], or null on blank space: a gap, the width left
  /// over, or anywhere past the last item.
  int? indexAt(Offset position, int itemCount) {
    final hits = indexesIn(position & Size.zero, itemCount);
    return hits.isEmpty ? null : hits.first;
  }

  /// The items a box touches, in display order. The box may have been dragged
  /// in any direction and may reach outside the grid.
  ///
  /// Costs only as much as the rows it covers, so it suits every pointer move
  /// in a very long folder, and rows scrolled out of view count too.
  List<int> indexesIn(Rect box, int itemCount) {
    if (itemCount <= 0 || box.hasNaN) return const [];
    final left = math.min(box.left, box.right);
    final right = math.max(box.left, box.right);
    final top = math.min(box.top, box.bottom);
    final bottom = math.max(box.top, box.bottom);
    final height = heightOf(itemCount);
    if (bottom < 0 || top > height) return const [];

    // Cells include their left and top edge but not the others, so a point on
    // the line between two cells is in one of them only.
    bool touches(double start, double size, double from, double to) =>
        from < start + size && (to > start || from == to && from == start);

    final hitColumns = [
      for (var column = 0; column < columns; column++)
        if (touches(_left(column), cellWidth, left, right)) column,
    ];
    if (hitColumns.isEmpty) return const [];

    final hits = <int>[];
    final firstRow = math.max(0, top) ~/ delegate.rowPitch;
    // One row more than the division says, because it can round down to the row
    // before for a point on a row's top edge. The loop checks each row anyway.
    final lastRow = math.min(
      math.min(bottom, height) ~/ delegate.rowPitch + 1,
      rowCount(itemCount) - 1,
    );
    for (var row = firstRow; row <= lastRow; row++) {
      if (!touches(_top(row), cellHeight, top, bottom)) continue;
      for (final column in hitColumns) {
        final index = row * columns + column;
        if (index < itemCount) hits.add(index);
      }
    }
    return hits;
  }
}

/// The framework's own regular layout mirrors a right-to-left grid within the
/// columns only, which would leave the blank width at the start side.
class _FixedPitchGridLayout extends SliverGridLayout {
  const _FixedPitchGridLayout(this.geometry);

  final FixedPitchGridGeometry geometry;

  @override
  int getMinChildIndexForScrollOffset(double scrollOffset) =>
      math.max(0, scrollOffset ~/ geometry.delegate.rowPitch) *
      geometry.columns;

  @override
  int getMaxChildIndexForScrollOffset(double scrollOffset) =>
      math.max(1, (scrollOffset / geometry.delegate.rowPitch).ceil()) *
          geometry.columns -
      1;

  @override
  SliverGridGeometry getGeometryForChildIndex(int index) {
    final cell = geometry.rectOf(index);
    return SliverGridGeometry(
      scrollOffset: cell.top,
      crossAxisOffset: cell.left,
      mainAxisExtent: cell.height,
      crossAxisExtent: cell.width,
    );
  }

  @override
  double computeMaxScrollOffset(int childCount) =>
      geometry.heightOf(childCount);
}

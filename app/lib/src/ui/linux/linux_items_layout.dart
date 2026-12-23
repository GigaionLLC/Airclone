/// Where every item is in the scrolled files. What draws them, the pointer, the
/// box, the arrow keys and scrolling to an item all go by it.
library;

import 'dart:math';

import 'package:flutter/widgets.dart';

import '../fixed_pitch_grid.dart';
import 'linux_style.dart';

@immutable
class LinuxItemsLayout {
  const LinuxItemsLayout._(this.grid, this.start, this.top, this.itemWidth);

  /// As many tiles as fit, and what is left of the width shared out between
  /// them. [tile] is the size of one.
  factory LinuxItemsLayout.grid(
    double width,
    Size tile, {
    bool rightToLeft = false,
  }) {
    final room = max(1.0, width - LinuxSizes.gridSides);
    var columns = max(1, room ~/ (tile.width + LinuxSizes.tileGap));
    // A small phone has two beside each other as well, a little closer.
    if (columns == 1 && room / 2 >= tile.width - LinuxSizes.tileMoreWidth / 2) {
      columns = 2;
    }
    return LinuxItemsLayout._(
      FixedPitchGridDelegate(
        columnPitch: room / columns,
        rowPitch: tile.height + LinuxSizes.tileGap,
        rowGap: LinuxSizes.tileGap,
      ).geometryFor(room, rightToLeft: rightToLeft),
      LinuxSizes.gridSides / 2,
      LinuxSizes.gridTop,
      min(tile.width, room / columns),
    );
  }

  /// One row each, with room at both sides that belongs to nothing.
  factory LinuxItemsLayout.list(
    double width, {
    required double row,
    required double gap,
    required double top,
  }) {
    final room = max(1.0, width - 2 * LinuxSizes.listInset);
    return LinuxItemsLayout._(
      FixedPitchGridDelegate(
        columnPitch: room,
        rowPitch: row + gap,
        rowGap: gap,
      ).geometryFor(room),
      LinuxSizes.listInset,
      top,
      room,
    );
  }

  final FixedPitchGridGeometry grid;

  /// Blank at both sides, and above the first line.
  final double start;
  final double top;

  /// An item stands in the middle of its column.
  final double itemWidth;

  int get columns => grid.columns;
  double get stride => grid.delegate.rowPitch;
  double get itemHeight => grid.cellHeight;

  Rect rect(int index) {
    final cell = grid.rectOf(index).translate(start, top);
    final side = (cell.width - itemWidth) / 2;
    return side <= 0
        ? cell
        : Rect.fromLTRB(
            cell.left + side,
            cell.top,
            cell.right - side,
            cell.bottom,
          );
  }

  int? indexAt(Offset p, int count) {
    final i = grid.indexAt(p.translate(-start, -top), count);
    return i != null && rect(i).contains(p) ? i : null;
  }

  /// The items [box] touches, in reading order.
  List<int> inside(Rect box, int count) {
    final cells = grid.indexesIn(box.translate(-start, -top), count);
    if (grid.cellWidth <= itemWidth) return cells;
    // Only the columns decide, and they are the same in every line.
    final hit = {
      for (var c = 0; c < columns; c++)
        if (rect(c) case final r when box.left < r.right && box.right > r.left)
          c,
    };
    return [
      for (final i in cells)
        if (hit.contains(i % columns)) i,
    ];
  }

  /// The first item of the line at [scroll].
  int firstAt(double scroll) =>
      max(0, ((scroll - top) / stride + .5).floor()) * columns;

  bool sameLinesAs(LinuxItemsLayout o) =>
      columns == o.columns && stride == o.stride;
}

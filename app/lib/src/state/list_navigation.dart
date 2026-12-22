/// Where the arrow, Home, End and Page keys go in a list or a grid of files.
library;

import 'dart:math' as math;

enum ListMove { up, down, left, right, home, end, pageUp, pageDown }

/// Works out the row a movement key goes to.
///
/// It keeps one thing between keys: the column Up and Down are travelling in.
/// Passing through a last row that is too short for that column must not lose
/// it. The memory drops itself as soon as the current row, the number of rows or
/// the number of columns is not what the last move left, so a click on another
/// row, a refresh or a resized window needs no call here.
class ListNavigator {
  int? _landedOn;
  int _count = 0;
  int _columns = 1;
  int _column = 0;

  /// The row [move] goes to from [current], or null when the list is empty.
  /// Movement stops at the ends; it never wraps from last to first.
  ///
  /// Without a current row, End goes to the last one and any other key to the
  /// first.
  ///
  /// Leave [columns] null for a list, where Left and Right do nothing (a tree
  /// folds and unfolds with them). In a grid they step through the items in
  /// reading order, on to the next or previous line, and [rightToLeft] swaps
  /// them. [pageRows] is how many whole rows fit on screen.
  int? move(
    ListMove move, {
    required int? current,
    required int count,
    int? columns,
    int pageRows = 1,
    bool rightToLeft = false,
  }) {
    if (count <= 0) return null;
    final cols = math.max(1, columns ?? 1);
    if (current == null || current < 0) {
      return _land(move == ListMove.end ? count - 1 : 0, cols);
    }
    final from = math.min(current, count - 1);
    if (from != _landedOn || count != _count || cols != _columns) {
      _land(from, cols);
    }
    _count = count;

    final page = math.max(1, pageRows);
    final forward = rightToLeft ? ListMove.left : ListMove.right;
    switch (move) {
      case ListMove.home:
        return _land(0, cols);
      case ListMove.end:
        return _land(count - 1, cols);
      case ListMove.left:
      case ListMove.right:
        if (columns == null) return from;
        final to = move == forward ? from + 1 : from - 1;
        return _land(to.clamp(0, count - 1), cols);
      case ListMove.up:
        return _moveRows(from, -1, count);
      case ListMove.down:
        return _moveRows(from, 1, count);
      case ListMove.pageUp:
        return _moveRows(from, -page, count);
      case ListMove.pageDown:
        return _moveRows(from, page, count);
    }
  }

  int _land(int index, int columns) {
    _columns = columns;
    _column = index % columns;
    return _landedOn = index;
  }

  int _moveRows(int from, int rows, int count) {
    final row = from ~/ _columns;
    final lastRow = (count - 1) ~/ _columns;
    final target = (row + rows).clamp(0, lastRow);
    if (target == row) return from;
    // Below the last item of a short row there is nothing: take that item.
    return _landedOn = math.min(target * _columns + _column, count - 1);
  }
}

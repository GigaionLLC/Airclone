import 'package:flutter/widgets.dart';

import '../../state/explorer_view.dart';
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
/// [KitItemLayout.cells].
KitItemLayout explorerCellsLayout(
  ExplorerView view,
  Size pane, {
  double denseRow = 26,
  double tile = 75,
  bool fill = false,
  bool corners = false,
}) {
  final (Size cell, Size gap) = switch (view) {
    ExplorerView.extraLarge => (const Size(291, 291), const Size(24, 2)),
    ExplorerView.large => (const Size(109, 131), const Size(8, 2)),
    ExplorerView.medium => (Size(corners ? 125 : 75, 83), const Size(5, 2)),
    ExplorerView.small => (Size(310, denseRow), const Size(4, 0)),
    ExplorerView.tiles ||
    ExplorerView.content => (Size(254, tile), Size(4, tile < 75 ? 1 : 4)),
    _ => (Size(230, denseRow), const Size(4, 0)),
  };
  return KitItemLayout.cells(
    pane,
    cell,
    gap: gap,
    fill: fill,
    sideways: view == ExplorerView.list,
  );
}

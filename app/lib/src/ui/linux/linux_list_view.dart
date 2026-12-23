/// The measures of the list: which columns fit, and how high a row is.
library;

import 'dart:math';

import 'package:flutter/widgets.dart';

import '../../state/linux_options.dart';
import '../layout_kit/text_size.dart';
import 'linux_grid_view.dart' show linuxNameLine;
import 'linux_style.dart';

@immutable
class LinuxListFit {
  const LinuxListFit._({
    required this.columns,
    required this.below,
    required this.icon,
    required this.row,
    required this.arrows,
    this.menu = 0,
  });

  /// What fits into [width] of the columns that are chosen. In a narrow place
  /// Size and Modified stand small under the name instead, and in [results] the
  /// folder does. A search asks for no dates, so a result has none.
  factory LinuxListFit.of(
    BuildContext context,
    double width,
    LinuxOptions options, {
    required double icon,
    bool results = false,
    bool arrows = false,
    double menu = 0,
  }) {
    final scale = textScaleOf(context);
    final chosen = [
      for (final c in LinuxColumn.values)
        if (options.columns.contains(c) &&
            !(results && c == LinuxColumn.modified))
          c,
    ];
    final narrow = width < LinuxSizes.listNarrow * scale;
    final columns = narrow ? <LinuxColumn>[] : [...chosen];
    double left() =>
        width -
        2 * LinuxSizes.listInset -
        menu -
        columns.fold(0.0, (sum, c) => sum + _wide(c) * scale);
    for (final c in const [
      LinuxColumn.type,
      LinuxColumn.modified,
      LinuxColumn.size,
    ]) {
      if (left() < _leastName * scale) columns.remove(c);
    }
    final below = [
      if (narrow)
        for (final c in chosen)
          if (c != LinuxColumn.type) c,
    ];
    // A name and a small line under it.
    final two = linuxNameLine(context) * 1.85 + 4;
    final one = LinuxStyle.of(context).size.listRow(icon);
    return LinuxListFit._(
      columns: {for (final c in columns) c: _wide(c) * scale},
      below: below,
      icon: icon,
      row: results || below.isNotEmpty ? max(one, two) : one,
      arrows: arrows,
      menu: menu,
    );
  }

  static double _wide(LinuxColumn c) => switch (c) {
    LinuxColumn.size => LinuxSizes.listSizeColumn,
    LinuxColumn.type => LinuxSizes.listTypeColumn,
    LinuxColumn.modified => LinuxSizes.listModifiedColumn,
  };

  /// What a name keeps beside its columns.
  static const double _leastName = 200;

  /// The columns beside the name in their order, and how wide they are.
  final Map<LinuxColumn, double> columns;

  /// What stands under the name instead.
  final List<LinuxColumn> below;
  final double icon;

  /// The height of a row.
  final double row;

  /// Folders open in place, so everything makes room for their arrows.
  final bool arrows;

  /// How wide the button for the menu of a row is, at its end. 0: there is none.
  final double menu;

  double get gap => LinuxSizes.listGap(icon);

  /// From the start of a row to its arrow, its icon and its name.
  double arrowAt(int depth) =>
      LinuxSizes.listIconStart + depth * LinuxSizes.indent;
  double iconAt(int depth) => arrowAt(depth) + (arrows ? LinuxSizes.arrow : 0);
  double nameAt(int depth) => iconAt(depth) + icon + LinuxSizes.listNameGap;
}

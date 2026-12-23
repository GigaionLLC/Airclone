/// The measures of the grid: how large a tile is, for the size of its icon.
library;

import 'dart:math';

import 'package:flutter/widgets.dart';

import '../../state/linux_options.dart';
import 'linux_style.dart';

/// Every line of tiles has room for [LinuxSizes.tileRowLines] lines of a name and
/// all [captions]. One line more shows on the tile that is selected.
Size linuxTileSize(
  BuildContext context,
  double icon, {
  required int captions,
}) => Size(
  icon + LinuxSizes.tileMoreWidth,
  icon +
      3 * LinuxSizes.tileGap +
      linuxNameLine(context) * (LinuxSizes.tileRowLines + captions),
);

/// The height of one line of a name, at the text size of the system.
double linuxNameLine(BuildContext context) => max(
  LinuxSizes.nameLine,
  MediaQuery.textScalerOf(context).scale(LinuxSizes.nameLine),
);

/// What stands under the names. A line that no tile can fill is left out: a
/// search asks for no dates.
List<LinuxCaption> linuxCaptions(LinuxOptions o, {required bool results}) => [
  for (final c in o.captions)
    if (!results || c != LinuxCaption.modified) c,
];

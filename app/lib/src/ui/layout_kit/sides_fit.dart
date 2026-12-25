/// How the two sides of a split stand in the room the files have. One rule for
/// every layout.
library;

import 'dart:ui';

import '../../state/pane_layout.dart' show kMinAboveConsole, kMinConsoleHeight;

/// How two sides are shown.
enum SidesFit {
  /// Left and right.
  beside,

  /// One above the other.
  stacked,

  /// Only the one in use, with both names above it to change.
  oneAtATime,

  /// Not at all: a split does not start.
  no;

  /// Both are on the screen.
  bool get both => this == beside || this == stacked;

  /// A tab can be split here.
  bool get splits => this != no;
}

/// The least width of a side with text [textScale] times as large. A finger
/// needs a little more than a mouse.
double leastSideWidth({required bool touch, required double textScale}) =>
    (touch ? 300 : 280) * (1 + textScale) / 2;

/// The heights that decide whether two sides can stand one above the other, with
/// the text as large as it is.
typedef SideHeights = ({double head, double titles, double row});

/// The least height of a side: its head, the titles of its columns and three
/// rows, or its [console] with some files over it.
double leastSideHeight(
  SideHeights h, {
  required bool console,
  required double textScale,
}) =>
    h.head +
    (console
        ? (kMinConsoleHeight + kMinAboveConsole) * textScale
        : h.titles + 3 * h.row);

/// The line between the sides.
const double kSidesLine = 1;

/// A window that went under a limit has to grow this much past it, so that an
/// edge dragged around the limit does not flicker between two arrangements.
const double kSidesMargin = 24;

/// Pure. [area] is what the files have, and [spareWidth] what the panes beside
/// them can still give up. [last] is the answer before this one.
SidesFit sidesFit({
  required Size area,
  required double textScale,
  required bool touch,
  required bool split,
  required SideHeights heights,
  bool tv = false,
  bool consoleA = false,
  bool consoleB = false,
  double spareWidth = 0,
  SidesFit? last,
}) {
  // From the sofa a list needs the whole width.
  if (tv) return SidesFit.oneAtATime;
  double limit(double least, SidesFit fit) =>
      least + (last == null || last == fit ? 0 : kSidesMargin);

  final width = 2 * leastSideWidth(touch: touch, textScale: textScale);
  if (area.width + spareWidth >= limit(width + kSidesLine, SidesFit.beside)) {
    return SidesFit.beside;
  }
  final height =
      leastSideHeight(heights, console: consoleA, textScale: textScale) +
      leastSideHeight(heights, console: consoleB, textScale: textScale);
  // One that stands side by side and gets narrow is stacked without waiting.
  final from = last == SidesFit.beside ? null : last;
  if (area.height >=
      height +
          kSidesLine +
          (from == null || from == SidesFit.stacked ? 0 : kSidesMargin)) {
    return SidesFit.stacked;
  }
  return split ? SidesFit.oneAtATime : SidesFit.no;
}

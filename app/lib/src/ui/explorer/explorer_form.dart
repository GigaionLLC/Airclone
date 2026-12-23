/// Which arrangement the Explorer layout takes, and how big things are in it.
library;

import 'package:flutter/widgets.dart';

import '../layout_kit/fit.dart';

export '../layout_kit/fit.dart' show KitFit, KitForm;

typedef ExplorerForm = KitForm;
typedef ExplorerFit = KitFit;

extension ExplorerFitSizing on KitFit {
  ExplorerSizing get sizing => form == ExplorerForm.tv
      ? ExplorerSizing.tv
      : touch
      ? ExplorerSizing.finger
      : ExplorerSizing.mouse;
}

/// How big the regions make their rows, buttons and bars. The heights are for
/// the normal text size; see `scaledHeight`.
///
/// Read it with [of]. Without a scope above, as when one region is shown alone,
/// it is [mouse].
@immutable
class ExplorerSizing {
  const ExplorerSizing({
    required this.touch,
    required this.button,
    required this.smallButton,
    required this.row,
    this.textRow = 32,
    required this.placeRow,
    required this.denseRow,
    this.tile = 75,
    required this.menuRow,
    required this.tabStrip,
    required this.narrowestTab,
    required this.navRow,
    required this.field,
    required this.chevron,
    required this.commandBar,
    required this.commandButton,
    required this.commandWidth,
    required this.statusBar,
    required this.statusButton,
    required this.columnTitles,
    required this.grip,
  });

  static const mouse = ExplorerSizing(
    touch: false,
    button: 32,
    smallButton: 24,
    row: 32,
    placeRow: 32,
    denseRow: 26,
    menuRow: 28,
    tabStrip: 42,
    narrowestTab: 100,
    navRow: 48,
    field: 32,
    chevron: 20,
    commandBar: 48,
    commandButton: 34,
    commandWidth: 38,
    statusBar: 30,
    statusButton: 22,
    columnTitles: 32,
    grip: 7,
  );

  /// [mouse] with the option for a compact view on: everything in lists stands
  /// closer together, and the bars stay as they are.
  static const compactMouse = ExplorerSizing(
    touch: false,
    button: 32,
    smallButton: 24,
    row: 21,
    textRow: 21,
    placeRow: 24,
    denseRow: 21,
    tile: 57,
    menuRow: 28,
    tabStrip: 42,
    narrowestTab: 100,
    navRow: 48,
    field: 32,
    chevron: 20,
    commandBar: 48,
    commandButton: 34,
    commandWidth: 38,
    statusBar: 30,
    statusButton: 22,
    columnTitles: 26,
    grip: 7,
  );

  /// Nothing to press is smaller than 48.
  static const touching = 48.0;

  static const finger = ExplorerSizing(
    touch: true,
    button: touching,
    smallButton: touching,
    row: touching,
    placeRow: touching,
    denseRow: touching,
    menuRow: 44, // and 4 between rows, which count too
    tabStrip: 56,
    narrowestTab: 168,
    navRow: 56,
    field: touching,
    chevron: touching,
    commandBar: 56,
    commandButton: touching,
    commandWidth: touching,
    statusBar: 49, // with the line above it
    statusButton: touching,
    columnTitles: touching,
    grip: 24,
  );

  /// Seen from across a room, and stepped through with a remote control.
  static const tv = ExplorerSizing(
    touch: false,
    button: 56,
    smallButton: 48,
    row: 56,
    placeRow: 56,
    denseRow: 48,
    menuRow: 52,
    tabStrip: 56,
    narrowestTab: 168,
    navRow: 64,
    field: 48,
    chevron: 48,
    commandBar: 64,
    commandButton: 56,
    commandWidth: 56,
    statusBar: 40,
    statusButton: 36,
    columnTitles: 48,
    grip: 7,
  );

  /// Fingers are what it is used with: no selection box, no drag along the
  /// tabs, a long press for menus.
  final bool touch;

  /// A square button of a bar.
  final double button;

  /// A button inside something else: a tab, the address, the search.
  final double smallButton;

  /// A row of the files with their columns.
  final double row;

  /// How high its text makes it at the normal text size. Large text makes a row
  /// as many times higher than this.
  final double textRow;

  /// A row of the navigation pane.
  final double placeRow;

  /// A row of the views that show many names at once.
  final double denseRow;

  /// An item of Tiles, with the gap below it.
  final double tile;
  final double menuRow;
  final double tabStrip;
  final double narrowestTab;

  /// The bar with the address.
  final double navRow;
  final double field;

  /// How wide the arrow between two folders of the address is.
  final double chevron;
  final double commandBar;
  final double commandButton;

  /// Of a command without words.
  final double commandWidth;
  final double statusBar;
  final double statusButton;

  /// The titles over the columns, and over the groups of This PC.
  final double columnTitles;

  /// How wide a line that can be dragged is to the pointer.
  final double grip;

  static ExplorerSizing of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ExplorerFormScope>()?.sizing ??
      mouse;
}

/// The [ExplorerFit] of the window, for everything in the layout.
///
/// Menus are drawn over the window rather than in it, so they bring a scope of
/// their own along.
class ExplorerFormScope extends InheritedWidget {
  const ExplorerFormScope({
    super.key,
    required this.fit,
    this.compact = false,
    required super.child,
  });
  final ExplorerFit fit;

  /// The compact view is on. It is for a mouse only.
  final bool compact;

  ExplorerSizing get sizing =>
      compact && identical(fit.sizing, ExplorerSizing.mouse)
      ? ExplorerSizing.compactMouse
      : fit.sizing;

  static const _alone = ExplorerFit(
    form: ExplorerForm.wide,
    touch: false,
    short: false,
    docksNav: true,
    splits: true,
  );

  static ExplorerFit of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ExplorerFormScope>()?.fit ??
      _alone;

  /// The same without being rebuilt when it changes, for an event handler.
  static ExplorerFit read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<ExplorerFormScope>()?.fit ?? _alone;

  @override
  bool updateShouldNotify(ExplorerFormScope old) =>
      fit != old.fit || compact != old.compact;
}

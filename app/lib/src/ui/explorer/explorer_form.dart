/// Which arrangement the Explorer layout takes, and how big things are in it.
library;

import 'package:flutter/widgets.dart';

import '../../state/device_form.dart';

/// The arrangements of the Explorer layout.
enum ExplorerForm {
  /// Everything side by side, for a mouse.
  wide,

  /// One main area; the side panes come over it. Smaller windows and tablets.
  medium,

  /// One column with a bar at the bottom. Phones, and any very narrow window.
  compact,

  /// A television with a remote control.
  tv,
}

/// The room and the input there are, and what follows from them.
///
/// Everything a shell or a region asks about size comes from here or from
/// [ExplorerSizing]; none of them compares the window's width itself.
@immutable
class ExplorerFit {
  const ExplorerFit({
    required this.form,
    required this.touch,
    required this.short,
    required this.docksNav,
    required this.splits,
    this.roomy = true,
    this.broad = true,
  });

  final ExplorerForm form;

  /// Fingers are what it is used with now. A tablet stops being touch while a
  /// mouse is attached.
  final bool touch;

  /// So low that everything above the files has to share one row, and there is
  /// no status bar.
  final bool short;

  /// The navigation pane stands beside the files instead of coming over them.
  final bool docksNav;

  /// There is room for two panes. A tab that is split stays so without it, and
  /// shows one side at a time.
  final bool splits;

  /// What [fit] remembers of the width, for the next time.
  final bool roomy;
  final bool broad;

  static const double roomyWidth = 600;
  static const double splitWidth = 840;
  static const double broadWidth = 960;
  static const double tallHeight = 480;

  /// A window that went under a limit has to grow this much past it, so that an
  /// edge dragged around the limit does not flicker between two arrangements.
  static const double margin = 24;

  /// Pure. [window] is in logical pixels, after the interface zoom. [last] is
  /// the answer before this one, and counts only for resizing: another device or
  /// another input starts afresh.
  static ExplorerFit of({
    required DeviceForm device,
    required Size window,
    required bool touch,
    ExplorerFit? last,
  }) {
    // Minimised, or not laid out yet: not a measurement.
    if (window.isEmpty && last != null) return last;
    final same =
        last != null &&
        last.touch == touch &&
        (last.form == ExplorerForm.tv) == (device == DeviceForm.tv);
    bool reaches(double size, double limit, bool Function(ExplorerFit) was) =>
        size >= limit + (same && !was(last) ? margin : 0);

    final roomy = reaches(window.width, roomyWidth, (l) => l.roomy);
    final broad = reaches(window.width, broadWidth, (l) => l.broad);
    final wideOrMedium = touch || !broad
        ? ExplorerForm.medium
        : ExplorerForm.wide;
    final form = switch (device) {
      DeviceForm.tv => ExplorerForm.tv,
      // Turned on its side a phone is wide, but not high enough for more.
      DeviceForm.phone => ExplorerForm.compact,
      _ => roomy ? wideOrMedium : ExplorerForm.compact,
    };
    final large = form == ExplorerForm.wide || form == ExplorerForm.medium;
    return ExplorerFit(
      form: form,
      touch: touch && form != ExplorerForm.tv,
      short:
          form != ExplorerForm.tv &&
          !reaches(window.height, tallHeight, (l) => !l.short),
      docksNav: large && broad,
      splits: large && reaches(window.width, splitWidth, (l) => l.splits),
      roomy: roomy,
      broad: broad,
    );
  }

  ExplorerSizing get sizing => form == ExplorerForm.tv
      ? ExplorerSizing.tv
      : touch
      ? ExplorerSizing.finger
      : ExplorerSizing.mouse;

  @override
  bool operator ==(Object other) =>
      other is ExplorerFit &&
      other.form == form &&
      other.touch == touch &&
      other.short == short &&
      other.docksNav == docksNav &&
      other.splits == splits &&
      other.roomy == roomy &&
      other.broad == broad;

  @override
  int get hashCode =>
      Object.hash(form, touch, short, docksNav, splits, roomy, broad);

  @override
  String toString() =>
      'ExplorerFit(${form.name}${touch ? ', touch' : ''}'
      '${short ? ', short' : ''}${docksNav ? ', docks' : ''}'
      '${splits ? ', splits' : ''})';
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

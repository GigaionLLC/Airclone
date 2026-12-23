/// Every size, color and delay of the macOS Style layout. Nothing else in
/// `ui/mac/` holds one, so a correction is one edit here.
///
/// The values are measured from pictures, or decided where the comment says so.
/// "Unseen" marks one nobody has measured yet.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../state/host_platform.dart';
import '../layout_kit/text_size.dart';
import '../theme/tokens.dart';

/// What the window is used with, which decides how large things are.
enum MacInput { mouse, touch, tv }

/// What everything below it needs to know to paint itself. `MacShell` puts one
/// around the window, and `MacContent` another around each pane.
class MacScope extends InheritedWidget {
  const MacScope({
    super.key,
    this.windowActive = true,
    this.listActive = true,
    this.input = MacInput.mouse,
    this.compact = false,
    required super.child,
  });

  /// The window has the focus of the system.
  final bool windowActive;

  /// This pane is the one commands act on.
  final bool listActive;
  final MacInput input;

  /// One narrow column, as on a phone.
  final bool compact;

  static const _normal = MacScope(child: SizedBox());

  static MacScope of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MacScope>() ?? _normal;

  /// Without following it, for a callback.
  static MacScope read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<MacScope>() ?? _normal;

  @override
  bool updateShouldNotify(MacScope old) =>
      old.windowActive != windowActive ||
      old.listActive != listActive ||
      old.input != input ||
      old.compact != compact;
}

/// The heights here already follow the text size of the system. Nothing may be
/// cut off at 200%.
@immutable
class MacSizes {
  const MacSizes._(this._tall, this._wide, this.input);
  final double Function(double base) _tall;

  /// For widths that a name has to fit in.
  final double Function(double base) _wide;
  final MacInput input;

  double _by(double mouse, double touch, double tv) => _tall(switch (input) {
    MacInput.mouse => mouse,
    MacInput.touch => touch,
    MacInput.tv => tv,
  });

  /// The least that a finger hits, as the systems have it.
  static double get finger =>
      defaultTargetPlatform == TargetPlatform.android ? 48 : 44;

  // The toolbar.
  double get toolbar => _by(52, 60, 52);

  /// Its edge is not a part of the buttons in it.
  double get capsule => _by(36, finger + 2, 56);
  double get selectedView => _by(28, finger, 48);
  static const double selectedViewWidth = 34;
  static const double selectedViewInset = 5;
  static const double toolbarGap = 8;
  static const double titleGap = 12;
  static const double backForwardWidth = 74;
  static const double viewsWidth = 161;
  static const double groupWidth = 47;
  static const double shareWidth = 112;
  static const double searchWidth = 326;
  static const double toolbarIcon = 19;

  // The side bar.
  double get sidebarRow => _by(32, finger, 56);

  /// Remotes have longer names than folders, so wider than measured (160).
  static const double sidebarWidth = 200;
  static const double sidebarMinWidth = 160;

  /// The widest it gets without being dragged.
  static const double sidebarMostByItself = 300;
  static const double sidebarMaxWidth = 460;
  static const double sidebarInset = 10;

  /// What it always leaves in sight of the files while it is over them.
  static const double beside = 56;
  static const double sidebarRadius = 8;
  static const double sidebarIcon = 18;

  /// From the edge of the side bar: the middle of the icons, and the texts.
  static const double sidebarIconCenter = 28;
  static const double sidebarText = 45;
  static const double sectionText = 15;

  /// A title is this far below the last row and above the next, centers.
  static const double sectionAbove = 40;
  static const double sectionBelow = 24;

  // The list.
  double get listRow => _by(20, finger, 56);
  double get listHeader => _by(28, finger, 28);
  static const double listHeaderGap = 5;
  static const double listInset = 10;
  static const double listRadius = 8;
  static const double listIcon = 16;
  static const double listIndent = 15;
  static const double arrowIcon = 13;

  /// The room of the arrow, which files keep empty.
  static const double arrowRoom = 16;

  // Its columns, which nobody has measured: ours.
  static const double nameColumnLeast = 180;
  static const double whereColumn = 200;
  static const double dateColumn = 182;
  static const double sizeColumn = 80;
  static const double kindColumn = 130;
  static const double listColumnLeast = 48;
  static const double listColumnMost = 1200;
  static const double listCellPadding = 6;
  static const double sortIcon = 10;

  // Icons.
  static const double iconBox = 64;
  double get iconLabelLine => _tall(16);
  static const Size iconCell = Size(128, 116);
  static const double iconSquareMore = 4;
  static const double iconSquareRadius = 7;
  double get pill => _tall(18);
  static const double pillRadius = 5;
  static const double pillPadding = 5;
  static const double pillGap = 2;

  /// The picture at a tile width of the pane, whose normal one is [iconBox].
  static double iconAt(double gridSize) => gridSize - 48;

  /// From one icon of size [icon] to the next: [iconCell] at the normal size.
  Size iconCellFor(double icon) => Size(
    icon + _wide(64),
    icon + 2 * iconSquareMore + pillGap + 2 * iconLabelLine + 10,
  );

  // Columns.
  double get columnRow => _by(22, finger, 56);
  static const double columnInset = 10;
  static const double columnRadius = 6;
  double get columnWidth => _wide(200);
  static const double columnMinWidth = 150;
  static const double columnArrowFromLine = 20;

  // The gallery.
  double get strip => _tall(105);
  double get stripStep => _wide(95);
  static const double stripSquare = 52;
  static const double stripRadius = 5;
  static const double stripArt = 44;
  double get stripPill => _tall(17);

  // The preview pane.
  static const double preview = 240;
  static const double previewMinWidth = 240;

  /// The facts spread no wider where the preview is the last column.
  static const double previewFacts = 420;
  double get fact => _by(23, finger, 23);
  double get previewActions => _tall(70);

  // The rest.
  double get bar => _by(28, finger + 1, 48);

  /// The slider for the size of the icons, at the end of the status bar.
  static const double iconSlider = 110;
  double get tabTrack => _by(28, finger, 48);
  double get tabPill => _by(22, 36, 40);
  double get menuRow => _by(24, finger, 56);
  static const double menuRowInset = 5;
  static const double menuRowRadius = 8;
  static const double menuRadius = 13;
  static const double menuPadding = 5;
  static const double menuTextInset = 16;
  static const double menuSeparator = 11;
  static const double menuIcon = 16;
  static const double windowRadius = 16;

  // Get Info, which nobody has measured: ours.
  double get info => _wide(270);
  static const double infoIcon = 48;

  /// Where the first panel is, from the right and the top, and how far the next
  /// is from it.
  static const Offset infoPlace = Offset(40, 64);
  static const double infoStep = 24;
  static const double infoLeast = 160;
  double get infoRow => _tall(17);

  // Quick Look and the transfers under their button: ours too.
  /// The row on top of Quick Look and Get Info, which moves them.
  double get panelBar => _by(36, 48, 56);
  static const double quickLookMost = .8;
  static const Size quickLookLeast = Size(320, 260);

  /// Around a card, and until the size of a film is known.
  static const Size quickLookCard = Size(460, 340);
  static const double quickLookFilm = 960;
  static const double lookIcon = 128;
  double get factLabel => _wide(84);
  static const Size transfers = Size(340, 460);
  static const double transferRing = 27;
  static const double transferBar = 4;

  /// How wide the place is where an edge can be dragged.
  double get grip => input == MacInput.mouse ? 8 : 24;

  /// Around the ringed row of a menu.
  static const double ring = 2;

  // One narrow column, which nobody has measured: ours.
  static const double compactArt = 40;
  static const double compactIcon = 24;
  static const double compactInset = 16;

  /// Texts there, before the size of the system: held in a hand, small ones
  /// cannot be read.
  static const double compactName = 16;
  static const double compactFact = 13;
  static const double compactTitle = 28;

  /// Large titles grow no further than this with the text of the system.
  static const double compactTitleScale = 1.4;
  static const double compactCard = 12;
  static const double sheetRadius = 14;
  static const double sheetWidth = 640;
  static const double compactRow = 60;
  double get compactPlace => _tall(finger + 4);
  double get compactBar => _tall(finger);

  /// From one icon of size [icon] to the next, closer than [iconCellFor]: three
  /// beside each other on a phone, and two with text of twice the size.
  Size compactCellFor(double icon, {double textScale = 1}) =>
      Size(icon + 40 * textScale, iconCellFor(icon).height);
}

/// Read it with [MacStyle.of], which follows light and dark, a high-contrast
/// theme, and the focus of the window and of the pane.
@immutable
class MacStyle {
  const MacStyle._({
    required this.size,
    required this.app,
    required this.content,
    required this.stripe,
    required this.toolbar,
    required this.line,
    required this.capsule,
    required this.capsuleEdge,
    required this.capsuleFloats,
    required this.selectedView,
    required this.tabTrack,
    required this.tabPill,
    required this.glyph,
    required this.glyphOff,
    required this.title,
    required this.sidebar,
    required this.sidebarSelection,
    required this.sidebarText,
    required this.sidebarSelectedText,
    required this.sectionTitle,
    required this.favoriteIcon,
    required this.locationIcon,
    required this.name,
    required this.detail,
    required this.selection,
    required this.onSelection,
    required this.onSelectionQuiet,
    required this.openPath,
    required this.onOpenPath,
    required this.iconSquare,
    required this.stripSquare,
    required this.preview,
    required this.previewLabel,
    required this.previewValue,
    required this.bar,
    required this.barLine,
    required this.barText,
    required this.menu,
    required this.menuLine,
    required this.menuHighlight,
    required this.accent,
  });

  /// How long something is held over a folder, a tab or a place before it opens.
  static const hoverOpen = Duration(milliseconds: 700);

  /// How long the keyboard rests on something before it is listed or loaded.
  static const keyWait = Duration(milliseconds: 200);

  /// How long columns take to slide into view. An estimate.
  static const slide = Duration(milliseconds: 220);

  final MacSizes size;

  /// The app's own colors, for errors and warnings.
  final AircloneColors app;

  final Color content;
  final Color stripe;
  final Color toolbar;

  /// Under the toolbar, below the header of a list and between columns.
  final Color line;
  final Color capsule;
  final Color capsuleEdge;

  /// The capsules have a soft shadow. They lie flat in a window behind another.
  final bool capsuleFloats;
  final Color selectedView;

  /// Behind the tabs, and the one in front.
  final Color tabTrack;
  final Color tabPill;
  final Color glyph;
  final Color glyphOff;
  final Color title;

  final Color sidebar;
  final Color sidebarSelection;
  final Color sidebarText;
  final Color sidebarSelectedText;
  final Color sectionTitle;
  final Color favoriteIcon;
  final Color locationIcon;

  /// The name of a file, and everything beside it.
  final Color name;
  final Color detail;

  /// Behind selected rows and names: blue only in the active pane of the active
  /// window.
  final Color selection;
  final Color onSelection;
  final Color onSelectionQuiet;

  /// The row in an earlier column that leads to the open folder. Never blue.
  final Color openPath;
  final Color onOpenPath;

  /// Behind the picture of a selected item, in icons and in the gallery.
  final Color iconSquare;
  final Color stripSquare;

  final Color preview;
  final Color previewLabel;
  final Color previewValue;

  /// The path bar and the status bar.
  final Color bar;
  final Color barLine;
  final Color barText;

  final Color menu;
  final Color menuLine;
  final Color menuHighlight;

  /// The ring around a right-clicked row, a drop, the frame of the keyboard.
  final Color accent;

  /// The sizes are for a font that looks larger than the one of Windows. An
  /// estimate, until somebody has compared the two.
  static final double fontFactor = HostPlatform.isWindows ? 1.04 : 1;

  /// Read from further away than a mouse is used from.
  static const double touchText = 1.12;

  /// A text of the measured [size]. The font is that of the app.
  TextStyle text(
    double size, {
    Color? color,
    FontWeight weight = FontWeight.w400,
  }) => TextStyle(
    fontSize:
        size * fontFactor * (this.size.input == MacInput.touch ? touchText : 1),
    color: color ?? name,
    fontWeight: weight,
  );

  TextStyle get titleText => text(15, color: title, weight: FontWeight.w600);
  TextStyle get rowText => text(13);
  TextStyle get smallText => text(11, color: barText);
  TextStyle get sectionText =>
      text(11, color: sectionTitle, weight: FontWeight.w600);

  static MacStyle of(BuildContext context) {
    final scope = MacScope.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final on = scope.windowActive;
    final blue = on && scope.listActive;
    final contrast = MediaQuery.maybeHighContrastOf(context) ?? false;

    Color pick(int light, int lightOff, int inDark, int darkOff) => Color(
      dark
          ? on
                ? inDark
                : darkOff
          : on
          ? light
          : lightOff,
    );
    Color either(int light, int inDark) => Color(dark ? inDark : light);

    final content = either(0xFFFFFFFF, 0xFF1E1E1E);
    final toolbar = pick(0xFFFFFFFF, 0xFFFFFFFF, 0xFF252525, 0xFF272727);
    final capsule = pick(0xFFFCFCFC, 0xFFF0F0F0, 0xFF323233, 0xFF2F2F2F);
    final sidebar = pick(0xFFEDEDED, 0xFFF2F2F2, 0xFF252628, 0xFF252525);
    final sidebarSelection = pick(
      0xFFE2E2E2,
      0xFFE8E8E8,
      0xFF464649,
      0xFF343434,
    );
    // The preview in dark is unseen: that of the side bar, as it is in light.
    final preview = sidebar;
    final bar = pick(0xFFFEFEFE, 0xFFFEFEFE, 0xFF282828, 0xFF272727);
    final openPath = either(0xFFDCDCDD, 0xFF464646);
    final name = pick(0xFF252525, 0xFF252525, 0xFFE4E4E5, 0xFFDFDFE0);
    // The blue in dark is unseen.
    final selection = blue ? either(0xFF0064E1, 0xFF0059D1) : openPath;

    /// [text] as measured, or dark or light enough where that was asked for.
    Color readable(Color text, Color behind) =>
        contrast ? macReadable(text, behind) : text;

    return MacStyle._(
      size: MacSizes._(
        (base) => scaledHeight(context, base),
        (base) => base * textScaleOf(context),
        scope.input,
      ),
      app: AircloneTheme.of(context),
      content: content,
      stripe: either(0xFFF4F5F5, 0xFF292929),
      toolbar: toolbar,
      line: either(0xFFF1F1F1, 0xFF3F3F3F),
      capsule: capsule,
      // In dark a capsule behind has no edge: its own color.
      capsuleEdge: pick(0xFFDCDCDC, 0xFFD7D6D5, 0xFF5C5F68, 0xFF2F2F2F),
      capsuleFloats: on,
      selectedView: pick(0xFFE5E5E6, 0xFFDCDCDD, 0xFF49494A, 0xFF3F3F3F),
      // The tabs are unseen here, only in another program and by eye.
      tabTrack: pick(0xFFE9E9EA, 0xFFF0F0F0, 0xFF303031, 0xFF2A2A2A),
      tabPill: pick(0xFFFFFFFF, 0xFFFFFFFF, 0xFF535355, 0xFF3F3F3F),
      // The glyphs in dark are unseen: the colors of the texts there.
      glyph: readable(
        pick(0xFF000000, 0xFFA3A4A6, 0xFFE4E4E5, 0xFF949598),
        capsule,
      ),
      // Must stay paler than the others, so a contrast theme keeps it.
      glyphOff: either(0xFFB0B0B0, 0xFF6A6A6C),
      title: readable(
        pick(0xFF4C4C4D, 0xFFB6B6B6, 0xFFE4E4E5, 0xFF999A9D),
        toolbar,
      ),
      sidebar: sidebar,
      sidebarSelection: sidebarSelection,
      sidebarText: readable(
        pick(0xFF1A1A1A, 0xFF747175, 0xFFFEFEFF, 0xFF999A9D),
        sidebar,
      ),
      sidebarSelectedText: readable(
        pick(0xFF1A1A1A, 0xFF666465, 0xFFFEFEFF, 0xFF999A9D),
        sidebarSelection,
      ),
      sectionTitle: readable(
        pick(0xFF7F7F7F, 0xFFA3A4A6, 0xFF7D8088, 0xFF5C5C5C),
        sidebar,
      ),
      favoriteIcon: pick(0xFF0070F5, 0xFF817F81, 0xFF009BFC, 0xFF949598),
      // In dark unseen.
      locationIcon: pick(0xFF7C7C81, 0xFF817F81, 0xFF9A9A9F, 0xFF949598),
      name: name,
      detail: readable(
        pick(0xFF7B797B, 0xFF7B797B, 0xFFA3A4A7, 0xFF999A9D),
        content,
      ),
      selection: selection,
      onSelection: blue ? Colors.white : name,
      onSelectionQuiet: blue
          ? (contrast ? Colors.white : const Color(0xCCFFFFFF))
          : name,
      openPath: openPath,
      onOpenPath: name,
      // Both in dark are unseen.
      iconSquare: dark ? const Color(0x24FFFFFF) : const Color(0xFFE6E6E6),
      stripSquare: dark ? const Color(0x24FFFFFF) : const Color(0xFFBDBDBD),
      preview: preview,
      previewLabel: readable(
        pick(0xFF616161, 0xFFA3A4A6, 0xFFA3A4A7, 0xFF999A9D),
        preview,
      ),
      previewValue: either(0xFF3B3B3B, 0xFFE4E4E5),
      bar: bar,
      barLine: either(0xFFDCDCDD, 0xFF3F3F3F),
      barText: readable(
        pick(0xFF7F7F7F, 0xFFB6B6B6, 0xFFA8A9AD, 0xFFA3A4A7),
        bar,
      ),
      // The menu in dark is unseen.
      menu: either(0xFFF9F9F9, 0xFF2C2C2E),
      menuLine: dark ? const Color(0x1FFFFFFF) : const Color(0xFFE3E3E3),
      menuHighlight: either(0xFF037AFF, 0xFF0A7CFF),
      accent: either(0xFF0064E1, 0xFF0A7CFF),
    );
  }
}

/// [text], darker or lighter until it reads well on [behind]: 4.5 to 1.
Color macReadable(Color text, Color behind) {
  final end = behind.computeLuminance() > .179 ? Colors.black : Colors.white;
  for (var step = 0.0; step < 1; step += .05) {
    final tried = Color.lerp(text, end, step)!;
    if (macContrast(tried, behind) >= 4.5) return tried;
  }
  return end;
}

/// How well two colors tell apart, from 1 to 21.
double macContrast(Color a, Color b) {
  final (x, y) = (a.computeLuminance(), b.computeLuminance());
  return x > y ? (x + .05) / (y + .05) : (y + .05) / (x + .05);
}

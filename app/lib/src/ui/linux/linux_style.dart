/// Every size, color and delay of the Linux Style layout. Nothing else in
/// `ui/linux/` holds one, so a correction is one edit here.
///
/// The values are measured. "Darker" and "lighter" mark the ones that differ on
/// purpose, because they were too pale to read; "ours" what nobody has measured.
library;

import 'package:flutter/material.dart';

import '../../state/host_platform.dart';
import '../layout_kit/text_size.dart';

/// What the window is used with, which decides how large things are.
enum LinuxInput { mouse, touch, tv }

/// What everything below it needs to know to paint itself. `LinuxShell` puts one
/// around the window.
class LinuxScope extends InheritedWidget {
  const LinuxScope({
    super.key,
    this.windowActive = true,
    this.sidebarFloats = false,
    this.input = LinuxInput.mouse,
    this.narrow = false,
    this.sheets = false,
    required super.child,
  });

  /// The window has the focus of the system. Without it only the strips on top
  /// and the side bar turn pale; the selection keeps its color.
  final bool windowActive;

  /// The side bar lies over the files instead of beside them.
  final bool sidebarFloats;
  final LinuxInput input;

  /// `LinuxForm.narrow`.
  final bool narrow;

  /// Menus, bubbles and small windows come up from the bottom: `LinuxFit.sheets`.
  final bool sheets;

  static const _normal = LinuxScope(child: SizedBox());

  static LinuxScope of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LinuxScope>() ?? _normal;

  /// Without following it, for a callback.
  static LinuxScope read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<LinuxScope>() ?? _normal;

  @override
  bool updateShouldNotify(LinuxScope old) =>
      old.windowActive != windowActive ||
      old.sidebarFloats != sidebarFloats ||
      old.input != input ||
      old.narrow != narrow ||
      old.sheets != sheets;
}

/// The heights here already follow the text size of the system. Nothing may be
/// cut off at 200%.
@immutable
class LinuxSizes {
  const LinuxSizes._(this._tall, this.input);
  final double Function(double base) _tall;
  final LinuxInput input;

  /// The same for what is opened from a window that is used with [input], but is
  /// outside of its [LinuxScope]: menus and dialogs.
  LinuxSizes forInput(LinuxInput input) => LinuxSizes._(_tall, input);

  double _by(double mouse, double touch, double tv) => _tall(switch (input) {
    LinuxInput.mouse => mouse,
    LinuxInput.touch => touch,
    LinuxInput.tv => tv,
  });

  // The strips on top, and the one at the bottom of a narrow window.
  double get strip => _by(46, 56, 64);
  double get button => _by(34, 48, 56);
  static const double stripInset = 6;
  static const double stripIcon = 16;

  /// From the start of the files: the middle of Back and of Forward, and where
  /// the path field begins.
  static const double backCenter = 23;
  static const double forwardCenter = 63;
  static const double pathStart = 86;
  static const double pathText = 14;
  static const double folderMenuWidth = 36;
  static const double searchWidth = 34;
  static const double viewWidth = 33;
  static const double viewArrowWidth = 24;

  /// The least a finger needs, whatever the text size.
  static const double finger = 48;

  /// The empty part before the buttons of the window.
  static const double stripGrip = 24;

  /// What is on the strip, in a window that is not in front.
  static const double stripOff = .6;

  /// How far a path that does not fit fades out at an edge. Ours.
  static const double pathFade = 24;

  /// A folder offered while a path is typed.
  double get suggestion => _by(28, 48, 56);

  /// Wider than this the search field has words for how far it looks, and
  /// narrower than the second only what cannot be done without. Ours.
  static const double searchWords = 400;
  static const double searchLeast = 220;

  // A narrow window. All of it is ours.

  /// From the edge of the window, where a finger pulls the side bar out.
  static const double swipeEdge = 28;

  /// What the side bar always leaves in sight of the files, to press on.
  static const double besideSidebar = 48;

  /// A sheet is never wider, and leaves this above it to press on.
  static const double sheet = 640;
  static const double aboveSheet = 40;

  /// The button with the menu of a row.
  static const double rowMenu = 36;

  /// Two cards of tabs beside each other, and more where they would be wider.
  static const double tabCard = 260;
  static const double tabPicture = 120;

  /// The word under an icon grows no further than this.
  static const double wordScale = 1.3;

  // The side bar. Its width is in `LinuxFit`.
  double get sidebarRow => _by(36, 48, 56);
  static const double sidebarRowGap = 2;
  static const double sidebarInset = 6;
  static const double sidebarIcon = 16;
  static const double sidebarIconStart = 20;
  static const double sidebarText = 44;

  /// Between the strip on top and the first row.
  static const double sidebarTop = 6;

  /// Above and below the line between two groups.
  static const double groupGap = 6;

  // Tabs.
  double get tabStrip => _by(40, 56, 64);
  double get tab => _by(34, 48, 56);
  static const double tabGap = 4;
  static const double tabInset = 6;

  /// Narrower than this they scroll. Ours.
  static const double tabLeast = 96;

  // The grid. A tile is wider and higher than its icon by these two; the height
  // has one line of the name in it.
  static const double tileMoreWidth = 48;
  double get tileMoreHeight => _tall(36);
  double get tileNameLine => _tall(18);

  /// From one line of a name to the next, at the normal text size.
  static const double nameLine = 18;
  static const int tileNameLines = 3;

  /// Every row has room for this many, until rows are as high as their tiles.
  static const int tileRowLines = 2;
  static const double tileGap = 6;

  /// Kept free at the sides together, before tiles are counted.
  static const double gridSides = 36;
  static const double gridTop = 18;

  // The list.
  double get listHeader => _by(28, 48, 56);

  /// From below the strip to the first row.
  double get listTop => _by(46, 66, 74);
  static const double listInset = 24;

  /// The first heading of the places, below the sentence over an empty side.
  static const double underNote = 46;
  static const double listIconStart = 6;
  static const double listNameGap = 6;
  static const double listSizeColumn = 84;
  static const double listModifiedColumn = 188;
  static const double listTypeColumn = 140;

  /// From the end of a row to its date, and to one in full, which is longer.
  static const double listDateEnd = 54;
  static const double listFullDateEnd = 12;

  /// Below the last file, so that the pill covers none.
  double get filesEnd => pill + 3 * pillInset;

  /// Below this width of the files Size and Modified stand under the name. Ours.
  static const double listNarrow = 560;
  static const double arrow = 16;
  static const double indent = 20;

  /// The height of a row with icons of [icon].
  double listRow(double icon) => _by(
    icon + (icon < 24 ? 8 : 12),
    icon < 36 ? 48 : icon + 12,
    icon < 44 ? 56 : icon + 12,
  );

  /// Between two rows.
  static double listGap(double icon) => icon < 24 ? 4 : 8;

  // What floats.
  double get pill => _tall(28);
  static const double pillInset = 4;
  static const double pillPadding = 12;
  double get menuRow => _by(32, 48, 56);
  static const double menuPadding = 6;
  static const double menuInset = 6;
  static const double menuText = 18;
  static const double menuRadio = 18;
  static const double menuRadioText = 40;

  /// From a button to what opens at it; the arrow of a bubble fills it.
  static const double floatGap = 12;
  static const double renameBubble = 340;
  static const double jobsBubble = 400;
  static const double bubbleInset = 27;
  double get jobsRow => _by(36, 48, 56);

  // Dialogs.
  static const double properties = 480;
  static const double question = 372;
  static const double dialogInset = 24;
  static const double propertiesPicture = 96;

  /// Between a small window and the edges of the window it lies in. Ours.
  static const double dialogMargin = 24;

  /// The round button that closes one.
  static const double closeButton = 24;

  /// From the edge of a small window to its cards, and from there to the text.
  static const double cardInset = 17;
  static const double cardPadding = 14;
  static const double switchWidth = 46;
  static const double switchHeight = 26;
  static const double pattern = 378;

  /// The choice of columns or captions. Ours.
  static const double choices = 420;

  /// The preview: its part of the window, and at most this. Ours.
  static const double previewShare = .86;
  static const Size preview = Size(1100, 860);
  double get dialogButton => _by(44, 48, 56);
  double get field => _by(34, 48, 56);
  double get cardRow => _by(54, 56, 60);

  /// The message at the bottom.
  double get message => _tall(46);
  static const double messageInset = 24;

  /// Of the message in a window: it fits in the narrowest one, and beside the
  /// side bar in the others.
  static const double messageWidth = 340;

  /// In the middle of an empty folder.
  static const double pageIcon = 128;

  // Corners.
  static const double radius = 9;
  static const double cardRadius = 12;
  static const double dialogRadius = 15;

  static const double frame = 2;
  static const double dropFrame = 1;

  /// Kept clear at the edges of a television.
  static const double tvInset = 48;

  /// How wide the place is where an edge can be dragged.
  double get grip => input == LinuxInput.mouse ? 8 : 24;
}

/// The colors of one theme. See [LinuxStyle].
@immutable
class LinuxColors {
  const LinuxColors({
    required this.content,
    required this.sidebar,
    required this.sidebarOff,
    required this.sidebarOver,
    required this.edge,
    required this.groupLine,
    required this.text,
    required this.sidebarText,
    required this.second,
    required this.off,
    required this.offIcon,
    required this.field,
    required this.fieldOff,
    required this.sidebarHover,
    required this.sidebarOpen,
    required this.hover,
    required this.selected,
    required this.selectedHover,
    required this.pressed,
    required this.buttonOpen,
    required this.tabHover,
    required this.fileFrame,
    required this.frame,
    required this.dropFrame,
    required this.boxFill,
    required this.boxLine,
    required this.menu,
    required this.menuHover,
    required this.menuLine,
    required this.dialog,
    required this.card,
    required this.cardLine,
    required this.shade,
    required this.accent,
    required this.accentButton,
    required this.accentButtonOff,
    required this.button,
    required this.danger,
    required this.dangerText,
    required this.warning,
    required this.warningFrame,
    required this.message,
    required this.messageButton,
    required this.tooltip,
    required this.scrollBar,
    required this.scrollTrack,
  });

  /// Behind the files.
  final Color content;

  final Color sidebar;

  /// The same in a window that is not in front, and where it lies over the files.
  final Color sidebarOff;
  final Color sidebarOver;

  /// Between the side bar and the files.
  final Color edge;
  final Color groupLine;

  final Color text;
  final Color sidebarText;

  /// Sizes, dates, parents in the path, column titles and shortcuts. Darker in
  /// light, lighter in dark: at least 4.5 to 1, on a selected row too.
  final Color second;

  /// A row of a menu and an icon that cannot be used now.
  final Color off;
  final Color offIcon;

  /// The path field, the search field, the tab in front and the pill.
  final Color field;
  final Color fieldOff;

  final Color sidebarHover;
  final Color sidebarOpen;

  /// A file under the pointer, selected, and both. Grey, never the accent.
  final Color hover;
  final Color selected;
  final Color selectedHover;

  /// A button that is held, or whose menu is open; and the view button, which is
  /// two.
  final Color pressed;
  final Color buttonOpen;
  final Color tabHover;

  /// Around the file, and around the button, field or row, with the keyboard on
  /// it. Darker in light, lighter in dark: 3 to 1, also on a selected file.
  final Color fileFrame;
  final Color frame;

  /// Around a folder that would take the files.
  final Color dropFrame;
  final Color boxFill;
  final Color boxLine;

  /// Menus and bubbles.
  final Color menu;
  final Color menuHover;
  final Color menuLine;

  final Color dialog;
  final Color card;
  final Color cardLine;

  /// Over everything behind a dialog.
  final Color shade;

  /// Bars, marks and tints.
  final Color accent;

  /// Behind white text. Darker.
  final Color accentButton;
  final Color accentButtonOff;

  /// Any other button of a dialog, and one that deletes.
  final Color button;
  final Color danger;
  final Color dangerText;

  /// A name that is taken.
  final Color warning;
  final Color warningFrame;

  /// The message at the bottom, and its button; both with white text.
  final Color message;
  final Color messageButton;
  final Color tooltip;
  final Color scrollBar;
  final Color scrollTrack;

  static const light = LinuxColors(
    content: Color(0xFFFFFFFF),
    sidebar: Color(0xFFEBEBED),
    sidebarOff: Color(0xFFF2F2F4),
    sidebarOver: Color(0xFFFAFAFB),
    edge: Color(0xFFDADADC),
    groupLine: Color(0xFFCECED1),
    text: Color(0xFF333338),
    sidebarText: Color(0xFF2F2F34),
    second: Color(0xFF636368),
    off: Color(0xFF99999B),
    offIcon: Color(0xFFC2C2C3),
    field: Color(0xFFEBEBEB),
    fieldOff: Color(0xFFF5F5F5),
    sidebarHover: Color(0xFFDEDEE0),
    sidebarOpen: Color(0xFFD9D9DA),
    hover: Color(0xFFF7F7F7),
    selected: Color(0xFFE4E4E4),
    selectedHover: Color(0xFFDDDDDD),
    pressed: Color(0xFFD9D9D9),
    buttonOpen: Color(0xFFF1F1F1),
    tabHover: Color(0xFFF1F1F1),
    fileFrame: Color(0xFF767676),
    frame: Color(0xFF3584E4),
    dropFrame: Color(0xFF959595),
    boxFill: Color(0xFFE0E0E0),
    boxLine: Color(0xFF636363),
    menu: Color(0xFFFFFFFF),
    menuHover: Color(0xFFEBEBEB),
    menuLine: Color(0xFFE0E0E1),
    dialog: Color(0xFFFAFAFB),
    card: Color(0xFFFFFFFF),
    cardLine: Color(0xFFEDEDED),
    shade: Color(0x24000000),
    accent: Color(0xFF3584E4),
    accentButton: Color(0xFF2A72CF),
    accentButtonOff: Color(0xFF99C1F1),
    button: Color(0xFFE6E6E7),
    danger: Color(0xFFF2D5D6),
    dangerText: Color(0xFFC30000),
    warning: Color(0xFF915603),
    warningFrame: Color(0xFFC7A97F),
    message: Color(0xFF505053),
    messageButton: Color(0xFF626265),
    tooltip: Color(0xFF2F2F34),
    scrollBar: Color(0xFFD6D6D7),
    scrollTrack: Color(0xFFEBEBEB),
  );

  static const dark = LinuxColors(
    content: Color(0xFF1D1D20),
    sidebar: Color(0xFF2E2E32),
    sidebarOff: Color(0xFF28282C),
    sidebarOver: Color(0xFF222226),
    edge: Color(0xFF1D1D22),
    groupLine: Color(0xFF4D4D51),
    text: Color(0xFFFFFFFF),
    sidebarText: Color(0xFFFFFFFF),
    second: Color(0xFFA8A8AA),
    off: Color(0xFF9B9B9D),
    offIcon: Color(0xFF606062),
    field: Color(0xFF343437),
    fieldOff: Color(0xFF29292B),
    sidebarHover: Color(0xFF3D3D40),
    sidebarOpen: Color(0xFF434347),
    hover: Color(0xFF262629),
    selected: Color(0xFF3B3B3D),
    selectedHover: Color(0xFF444446),
    pressed: Color(0xFF49494B),
    buttonOpen: Color(0xFF2D2D30),
    tabHover: Color(0xFF2D2D30),
    fileFrame: Color(0xFF9A9A9B),
    frame: Color(0xFF5A82B6),
    dropFrame: Color(0xFF959595),
    boxFill: Color(0xFF404043),
    boxLine: Color(0xFFCECECE),
    menu: Color(0xFF36363A),
    menuHover: Color(0xFF4A4A4E),
    menuLine: Color(0xFF545457),
    dialog: Color(0xFF222226),
    card: Color(0xFF333337),
    cardLine: Color(0xFF212125),
    shade: Color(0x80000000),
    accent: Color(0xFF3584E4),
    accentButton: Color(0xFF2A72CF),
    accentButtonOff: Color(0xFF355D8F),
    button: Color(0xFF39393C),
    danger: Color(0xFF5D4446),
    dangerText: Color(0xFFFFA8A2),
    warning: Color(0xFFFCC051),
    warningFrame: Color(0xFF987A44),
    message: Color(0xFF505053),
    messageButton: Color(0xFF626265),
    tooltip: Color(0xFF09090F),
    scrollBar: Color(0xFF4A4A4D),
    scrollTrack: Color(0xFF343437),
  );

  /// In a contrast theme: two colors, and lines where there were only shades.
  /// Ours.
  LinuxColors get contrast {
    final ink = text.computeLuminance() > .5
        ? const Color(0xFFFFFFFF)
        : const Color(0xFF000000);
    final paper = text.computeLuminance() > .5
        ? const Color(0xFF000000)
        : const Color(0xFFFFFFFF);
    return LinuxColors(
      content: paper,
      sidebar: paper,
      sidebarOff: paper,
      sidebarOver: paper,
      edge: ink,
      groupLine: ink,
      text: ink,
      sidebarText: ink,
      second: ink,
      off: second,
      offIcon: second,
      field: paper,
      fieldOff: paper,
      sidebarHover: sidebarHover,
      sidebarOpen: sidebarOpen,
      hover: hover,
      selected: selected,
      selectedHover: selectedHover,
      pressed: pressed,
      buttonOpen: buttonOpen,
      tabHover: tabHover,
      fileFrame: ink,
      frame: ink,
      dropFrame: ink,
      boxFill: boxFill,
      boxLine: ink,
      menu: paper,
      menuHover: menuHover,
      menuLine: ink,
      dialog: paper,
      card: paper,
      cardLine: ink,
      shade: shade,
      accent: ink,
      accentButton: ink == const Color(0xFF000000)
          ? const Color(0xFF000000)
          : const Color(0xFF1C4F96),
      accentButtonOff: accentButtonOff,
      button: button,
      danger: danger,
      dangerText: ink,
      warning: ink,
      warningFrame: ink,
      message: const Color(0xFF000000),
      messageButton: const Color(0xFF333333),
      tooltip: const Color(0xFF000000),
      scrollBar: ink,
      scrollTrack: paper,
    );
  }
}

/// Read it with [LinuxStyle.of], which follows light and dark, a high-contrast
/// theme and the focus of the window.
@immutable
class LinuxStyle {
  const LinuxStyle._({
    required this.size,
    required this.color,
    required this.isDark,
    required this.windowActive,
    required this.sidebar,
    required this.field,
    required this.strip,
    required this.lines,
  });

  final LinuxSizes size;
  final LinuxColors color;
  final bool isDark;
  final bool windowActive;

  /// Behind the places, whether the window is in front or not.
  final Color sidebar;

  /// Behind the path, likewise.
  final Color field;

  /// What the strip above the files is painted in.
  final Color strip;

  /// Around what is only a shade otherwise, in a contrast theme.
  final bool lines;

  /// How long files are held over a folder, a tab or a place before it opens. On
  /// a remote every opening is a listing.
  static Duration hoverOpen({required bool local}) =>
      Duration(milliseconds: local ? 500 : 1000);

  /// How long the keyboard rests on something before it is loaded.
  static const keyWait = Duration(milliseconds: 200);

  /// How long a message stays.
  static const messageTime = Duration(seconds: 5);

  /// How long something takes to fade or slide. Ours. Pass it through
  /// `motionDuration`.
  static const fade = Duration(milliseconds: 150);

  /// The sizes of the text, in points of a font of 11.
  static const double textSize = 14.67;
  static const double smallSize = 12;
  static const double titleSize = 20;
  static const double pageTitleSize = 27;

  /// The font of the system, and what stands in for it where there is none. None
  /// of them comes with the app. The web page brings its own.
  static final List<String> fonts = HostPlatform.isLinux
      ? const [
          'Adwaita Sans',
          'Cantarell',
          'Ubuntu',
          'Noto Sans',
          'DejaVu Sans',
        ]
      : HostPlatform.isWindows
      ? const ['Segoe UI']
      : HostPlatform.isMacOS || HostPlatform.isIOS
      ? const ['.AppleSystemUIFont']
      : const ['Roboto'];

  TextStyle text({double size = textSize, Color? color, bool bold = false}) =>
      TextStyle(
        fontSize: size,
        color: color ?? this.color.text,
        fontWeight: bold ? FontWeight.w700 : FontWeight.w400,
      );

  /// Names, rows, menus.
  TextStyle get body => text();
  TextStyle get title => text(bold: true);

  /// Sizes, dates, parents in the path.
  TextStyle get second => text(color: color.second);
  TextStyle get columnTitle =>
      text(size: smallSize, color: color.second, bold: true);
  TextStyle get caption => text(size: smallSize, color: color.second);

  /// On top of properties and of the rename bubble, and in an empty folder.
  TextStyle get bigTitle => text(size: titleSize, bold: true);
  TextStyle get pageTitle => text(size: pageTitleSize, bold: true);

  /// The shadow of a menu, a bubble or a card. Ours.
  List<BoxShadow> get shadow => [
    BoxShadow(
      color: Colors.black.withValues(alpha: isDark ? .45 : .18),
      blurRadius: 14,
      offset: const Offset(0, 4),
    ),
  ];

  /// The fainter one around a card in a small window. Ours.
  List<BoxShadow> get cardShadow => const [
    BoxShadow(color: Color(0x1F000000), blurRadius: 3, offset: Offset(0, 1)),
  ];

  static LinuxStyle of(BuildContext context) {
    final scope = LinuxScope.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final contrast = MediaQuery.maybeHighContrastOf(context) ?? false;
    final plain = dark ? LinuxColors.dark : LinuxColors.light;
    final c = contrast ? plain.contrast : plain;
    final on = scope.windowActive;
    return LinuxStyle._(
      size: LinuxSizes._((base) => scaledHeight(context, base), scope.input),
      color: c,
      isDark: dark,
      windowActive: on,
      sidebar: scope.sidebarFloats
          ? c.sidebarOver
          : on
          ? c.sidebar
          : c.sidebarOff,
      field: on ? c.field : c.fieldOff,
      strip: c.content,
      lines: contrast,
    );
  }
}

/// How well two colors tell apart, from 1 to 21.
double linuxContrast(Color a, Color b) {
  final (x, y) = (a.computeLuminance(), b.computeLuminance());
  return x > y ? (x + .05) / (y + .05) : (y + .05) / (x + .05);
}

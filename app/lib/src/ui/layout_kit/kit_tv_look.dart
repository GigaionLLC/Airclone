/// What a layout brings to the television form, which itself is the same in every
/// layout: a rail on the left, one page beside it, and a remote control.
///
/// A layout extends [KitTvStyle] and shows `KitTvApp` with it. Colors, letters,
/// icons, words, the order of the places and the menus are its own. What the
/// arrows, OK and Back do is not.
library;

import 'dart:math';

import 'package:airclone_rc/airclone_rc.dart' show RcloneFile;
import 'package:flutter/material.dart';

import '../../state/browser_controller.dart' show BrowserState;
import '../../state/side_bar_order.dart';
import '../overflow_name.dart';
import '../theme/tokens.dart';
import '../tv.dart' show TvOwnText;
import 'facts.dart' show KitFact;
import 'kit_tv_details.dart';
import 'kit_tv_menus.dart';
import 'kit_tv_views.dart';
import 'places.dart';
import 'side_order.dart';

/// Every icon the form shows, apart from those of places, files and commands.
enum KitTvIcon {
  home,
  transfers,
  settings,
  more,
  search,
  paste,
  split,
  otherSide,

  /// Ends a selection.
  clear,
  tryAgain,
  signIn,
  failedFolder,
  ticked,
  unticked,
  addRemote,
  quickConnect,

  // In a menu.
  chosen,
  submenu,
  viewMenu,
  tabsMenu,
  folderMenu,
  selectMenu,
  infoMenu,
  cancelMenu,
  retryMenu,
  closeMenu,

  // On the page of the transfers.
  play,
  pause,
  clearFinished,
  running,
  succeeded,
  failed,
  canceled,
}

/// The places there are, in groups.
enum KitTvGroup {
  favorites(SideBarGroup.pins),
  disks(SideBarGroup.computer),
  remotes(SideBarGroup.clouds);

  const KitTvGroup(this.inSide);
  final SideBarGroup inSide;
}

/// Everything the form says itself. These are the words of Windows Style; what
/// commands are called is up to [KitTvMenus].
@immutable
class KitTvWords {
  const KitTvWords({
    this.home = 'This TV',
    this.transfers = 'Transfers',
    this.settings = 'Settings',
    this.more = 'More',
    this.search = 'Search',
    this.paste = 'Paste',
    this.otherSide = 'Other side',
    this.closeSide = 'Close this side',
    this.actions = 'Actions',
    this.clear = 'Clear',
    this.addRemote = 'Add a remote',
    this.quickConnect = 'Quick Connect',
    this.remotesFailed = 'Could not load. Retry',
    this.tryAgain = 'Try again',
    this.signInAgain = 'Sign in again',
    this.view = 'View',
    this.asRows = 'Rows',
    this.asPictures = 'Pictures',
    this.tabs = 'Tabs',
    this.thisFolder = 'This folder',
    this.select = 'Select',
    this.unselect = 'Unselect',
    this.info = 'Properties',
    this.done = 'Done',
    this.pauseQueue = 'Pause queue',
    this.resumeQueue = 'Resume queue',
    this.clearFinished = 'Clear finished',
    this.recent = 'Recently completed',
    this.noTransfers = 'No transfers',
    this.cancelAll = 'Cancel all of it',
  });

  /// The page a tab starts on.
  final String home;
  final String transfers;
  final String settings;
  final String more;
  final String search;
  final String paste;
  final String otherSide;
  final String closeSide;
  final String actions;
  final String clear;
  final String addRemote;
  final String quickConnect;
  final String remotesFailed;
  final String tryAgain;
  final String signInAgain;
  final String view;
  final String asRows;
  final String asPictures;
  final String tabs;
  final String thisFolder;
  final String select;
  final String unselect;
  final String info;
  final String done;
  final String pauseQueue;
  final String resumeQueue;
  final String clearFinished;
  final String recent;
  final String noTransfers;
  final String cancelAll;
}

/// The colors, letters and shapes, for light or dark.
@immutable
class KitTvLook {
  const KitTvLook({
    required this.text,
    required this.muted,
    required this.accent,
    required this.error,
    required this.success,
    required this.warning,
    required this.line,
    required this.strongLine,
    required this.rail,
    required this.page,
    required this.menu,
    required this.focus,
    required this.selected,
    this._quietFocus,
    this.onFocus,
    this.card,
    this.cardLine,
    this.cardShadow = const [],
    this.title = 24,
    this.name = 17,
    this.body = 16,
    this.button = 15,
    this.pictureName = 15,
    this.menuTitle = 18,
    this.small = 14,
    this.least,
    this.radius = Radii.md,
    this.cardRadius = Radii.md,
    this.menuRadius = 0,
    this.menuShadow = const [],
    this.menuIcons = true,
    this.railWidth = 208,
    this.otherText = 1.25,
    this.tileWidth = 200,
    this.fitsTiles = false,
  });

  final Color text;
  final Color muted;
  final Color accent;
  final Color error;
  final Color success;
  final Color warning;

  /// Between the parts of the rail, and stronger, in a menu and around a card.
  final Color line;
  final Color strongLine;

  final Color rail;
  final Color page;
  final Color menu;

  /// Behind what has the focus. The ring around it is that of the whole app.
  final Color focus;

  /// The same behind a picture. Null is [focus].
  final Color? _quietFocus;
  Color get quietFocus => _quietFocus ?? focus;

  /// Where one is, on the rail, and what was picked.
  final Color selected;

  /// What stands on [focus], where that needs other colors. Null leaves them.
  final KitTvLook? onFocus;

  /// Behind the tiles of the start page. Null: nothing, until one has the focus.
  final Color? card;
  final Color? cardLine;
  final List<BoxShadow> cardShadow;

  // How large letters are, for someone on a couch.
  final double title;

  /// Of a file in a row, and of a transfer.
  final double name;

  /// Of a place, and in a menu.
  final double body;
  final double button;
  final double pictureName;
  final double menuTitle;
  final double small;

  /// A long name gets a little smaller before it takes another line, but not
  /// smaller than this. Null leaves that to [OverflowName].
  final double? least;

  final double radius;
  final double cardRadius;

  /// Above 0 a menu floats, clear of the edges of the screen. Otherwise it
  /// stands at the right one.
  final double menuRadius;
  final List<BoxShadow> menuShadow;

  /// Whether the rows of a menu have icons.
  final bool menuIcons;
  final double railWidth;

  /// The least a tile of the start page is wide.
  final double tileWidth;

  /// Whether a picture among the files gets lower where a whole one does not fit,
  /// which is with very large letters while a transfer runs.
  final bool fitsTiles;

  /// What the letters grow to in the parts that are made for a desk, such as the
  /// settings.
  final double otherText;

  TextStyle font(double size, {bool strong = false, bool muted = false}) =>
      TextStyle(
        fontSize: size,
        fontWeight: strong ? FontWeight.w600 : FontWeight.w400,
        color: muted ? this.muted : text,
      );

  static KitTvLook of(BuildContext context) =>
      KitTvTheme.of(context).look(context);

  /// The same with the colors of what has the focus.
  KitTvLook get focused => onFocus ?? this;
}

/// What a layout gives the form. One constant for each layout; what depends on
/// light and dark is in [look].
abstract class KitTvStyle {
  const KitTvStyle();

  KitTvLook look(BuildContext context);
  KitTvWords get words => const KitTvWords();
  KitTvMenus get menus;
  KitTvViews get views => const KitTvViews();

  /// The groups of the start page, in order, and what each is called. The one
  /// with the remotes always has a tile to add one.
  List<(KitTvGroup, String)> get homeGroups;

  /// The same for the rail. A group left out is on the start page only, and one
  /// without a name has a line above it.
  List<(KitTvGroup, String)> get railGroups;

  /// The rail as a side bar, which it is here. The names are for a menu.
  KitSide get side => KitSide(
    groups: {
      for (final (group, title) in railGroups)
        group.inSide: title.isEmpty
            ? homeGroups.firstWhere((g) => g.$1 == group).$2
            : title,
    },
    pinTo: '',
    emptyPins: false,
  );

  /// Without [size] or [color] they come from the [IconTheme].
  Widget icon(KitTvIcon icon, {double? size, Color? color});
  Widget placeIcon(KitPlace place, double size, KitTvLook s);
  Widget fileIcon(RcloneFile file, double size);

  /// The thumbnail of [file] in the folder [s] shows, or else its icon.
  Widget picture(BrowserState s, RcloneFile file, double size);

  /// How full a disk or a remote is, from 0 to 1.
  Widget storageBar(KitTvLook s, double share) => KitTvStorageBar(s, share);

  /// Empty when there is none.
  String date(BuildContext context, DateTime? time);

  /// [f] in the words of the layout.
  KitFact fact(KitFact f) => f;

  /// What `SidePane.details` shows, over the files.
  Widget details(BuildContext context) => const KitTvDetails();
}

/// Around the form, and around each menu: those are pages of their own.
class KitTvTheme extends StatelessWidget {
  const KitTvTheme({super.key, required this.style, required this.child});
  final KitTvStyle style;
  final Widget child;

  static KitTvStyle of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_Theme>()!.style;

  /// Without following it, for a callback.
  static KitTvStyle read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_Theme>()!.style;

  @override
  Widget build(BuildContext context) => _Theme(
    style: style,
    child: TvOwnText(child: child),
  );
}

class _Theme extends InheritedWidget {
  const _Theme({required this.style, required super.child});
  final KitTvStyle style;

  @override
  bool updateShouldNotify(_Theme old) => old.style != style;
}

/// Parts shared with the other forms, whose letters are made for a desk.
/// [by] is what the letters grow to at least, not what a larger text size of the
/// system is multiplied with.
class KitTvLarger extends StatelessWidget {
  const KitTvLarger({super.key, required this.by, required this.child});
  final double by;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final now = MediaQuery.textScalerOf(context).scale(14);
    return MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(max(now / 14, by))),
      child: child,
    );
  }
}

/// The name of a remote or a place, whole.
class KitTvName extends StatelessWidget {
  const KitTvName(
    this.text, {
    super.key,
    required this.look,
    required this.style,
    this.rowHeight = 0,
  });
  final String text;
  final KitTvLook look;
  final TextStyle style;
  final double rowHeight;

  @override
  Widget build(BuildContext context) {
    final least = look.least;
    final size = style.fontSize!;
    return OverflowName(
      text,
      style: style,
      overflowStyle: least == null
          ? null
          : TextStyle(
              fontSize: min(size, max(least, OverflowName.smallerSize(size))),
            ),
      rowHeight: rowHeight,
    );
  }
}

/// How full a disk or a remote is, as a rounded line.
class KitTvStorageBar extends StatelessWidget {
  const KitTvStorageBar(this.look, this.share, {super.key});
  final KitTvLook look;
  final double share;

  @override
  Widget build(BuildContext context) => Container(
    height: 6,
    decoration: BoxDecoration(
      color: look.muted.withValues(alpha: .3),
      borderRadius: BorderRadius.circular(Radii.full),
    ),
    alignment: Alignment.centerLeft,
    child: FractionallySizedBox(
      widthFactor: share.clamp(0, 1).toDouble(),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: share >= .9 ? look.error : look.accent,
          borderRadius: BorderRadius.circular(Radii.full),
        ),
        child: const SizedBox.expand(),
      ),
    ),
  );
}

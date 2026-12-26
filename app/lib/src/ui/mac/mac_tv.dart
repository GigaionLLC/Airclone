/// The macOS Style layout on a television. The Finder has no such form: the
/// arrangement is the shared one of `ui/layout_kit/kit_tv_*.dart`, and the
/// colors, shapes, icons, words and menus are of this layout.
library;

import 'dart:math';

import 'package:airclone_rc/airclone_rc.dart' show RcloneFile;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/app_layout.dart';
import '../../state/browser_controller.dart';
import '../../state/device_form.dart';
import '../commands/app_commands.dart';
import '../layout_kit/facts.dart' show KitFact;
import '../layout_kit/kit_tv_app.dart';
import '../layout_kit/kit_tv_look.dart';
import '../layout_kit/kit_tv_menus.dart';
import '../layout_kit/menu_panel.dart'
    show KitMenuEntry, KitMenuItem, KitMenuSeparator;
import '../layout_kit/places.dart';
import '../layout_kit/service_logo.dart';
import '../layout_kit/text_size.dart';
import '../layouts/layout_session.dart';
import 'mac_icons.dart';
import 'mac_item.dart';
import 'mac_menus.dart';
import 'mac_style.dart';

/// The layout on a television, and [child] on everything else.
class MacTvOr extends ConsumerWidget {
  const MacTvOr({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ref.watch(deviceFormProvider) != DeviceForm.tv
      ? child
      : KitTvApp(
          style: const MacTvStyle(),
          ready: ref.watch(layoutSessionProvider(AppLayout.mac)),
        );
}

class MacTvStyle extends KitTvStyle {
  const MacTvStyle();

  /// No letter is smaller than this from across the room.
  static const double _least = 16;

  /// The smallest letters of the shared pages and questions are 11 at a desk.
  static const double otherText = _least / 11;

  @override
  KitTvLook look(BuildContext context) {
    final s = MacStyle.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    KitTvLook with_({
      required Color text,
      required Color muted,
      required Color accent,
      required Color error,
      required Color success,
      required Color warning,
      KitTvLook? onFocus,
    }) => KitTvLook(
      text: text,
      muted: muted,
      accent: accent,
      error: error,
      success: success,
      warning: warning,
      onFocus: onFocus,
      line: s.barLine,
      strongLine: s.menuLine,
      rail: s.sidebar,
      page: s.content,
      menu: s.menu,
      focus: s.selection,
      quietFocus: s.iconSquare,
      selected: s.sidebarSelection,
      card: s.stripe,
      cardLine: s.line,
      title: 26,
      name: 18,
      body: 17,
      button: 16,
      pictureName: 16,
      menuTitle: 19,
      small: _least,
      least: _least,
      radius: MacSizes.sidebarRadius,
      cardRadius: 10,
      menuRadius: MacSizes.windowRadius,
      menuShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: dark ? .5 : .25),
          blurRadius: 32,
          offset: const Offset(0, 10),
        ),
      ],
      railWidth: 224 * min(textScaleOf(context), 1.25),
      otherText: otherText,
      // A word of large letters still fits beside the icon.
      tileWidth: 200 * min(textScaleOf(context), 1.5),
      fitsTiles: true,
    );
    // The side bar is the darkest of what is light, and the lightest in dark is
    // the menu.
    Color readable(Color color) =>
        macReadable(color, dark ? s.menu : s.sidebar);
    return with_(
      text: s.name,
      muted: readable(s.detail),
      accent: s.favoriteIcon,
      error: readable(s.app.error),
      success: readable(s.app.success),
      warning: readable(s.app.warning),
      // White on the blue of a selection, whatever it says.
      onFocus: with_(
        text: Colors.white,
        muted: Colors.white.withValues(alpha: .92),
        accent: Colors.white,
        error: Colors.white,
        success: Colors.white,
        warning: Colors.white,
      ),
    );
  }

  @override
  KitTvWords get words => const KitTvWords(
    otherSide: 'Other Side',
    closeSide: 'Close This Side',
    addRemote: 'Add Remote\u2026',
    quickConnect: 'Quick Connect\u2026',
    remotesFailed: 'Could Not Load. Try Again',
    tryAgain: 'Try Again',
    signInAgain: 'Sign In Again\u2026',
    asRows: 'as List',
    asPictures: 'as Icons',
    thisFolder: 'This Folder',
    unselect: 'Deselect',
    info: 'Get Info',
    pauseQueue: 'Pause Queue',
    resumeQueue: 'Resume Queue',
    clearFinished: 'Clear Finished',
    recent: 'Recently Completed',
    noTransfers: 'No Transfers',
    cancelAll: 'Cancel All',
  );

  @override
  KitTvMenus get menus => const _Menus();

  /// As on the start page and in the side bar of a window.
  @override
  List<(KitTvGroup, String)> get homeGroups => const [
    (KitTvGroup.remotes, 'Cloud'),
    (KitTvGroup.disks, 'Locations'),
    (KitTvGroup.favorites, 'Favorites'),
  ];
  @override
  List<(KitTvGroup, String)> get railGroups => const [
    (KitTvGroup.favorites, 'Favorites'),
    (KitTvGroup.remotes, 'Cloud'),
    (KitTvGroup.disks, 'Locations'),
  ];

  @override
  Widget icon(KitTvIcon icon, {double? size, Color? color}) => MacIcon(
    switch (icon) {
      KitTvIcon.home => Glyph.computer,
      KitTvIcon.transfers => Glyph.transfers,
      KitTvIcon.settings => Glyph.settings,
      KitTvIcon.more => Glyph.more,
      KitTvIcon.search => Glyph.search,
      KitTvIcon.paste => Glyph.paste,
      KitTvIcon.split => Glyph.splitView,
      KitTvIcon.otherSide => Glyph.openInOtherPane,
      KitTvIcon.clear || KitTvIcon.cancelMenu => Glyph.close,
      KitTvIcon.tryAgain || KitTvIcon.retryMenu => Glyph.refresh,
      KitTvIcon.signIn => Glyph.signIn,
      KitTvIcon.failedFolder => Glyph.cloudOff,
      KitTvIcon.ticked => Glyph.successFilled,
      KitTvIcon.unticked => Glyph.unticked,
      KitTvIcon.addRemote => Glyph.addRemote,
      KitTvIcon.quickConnect => Glyph.bolt,
      KitTvIcon.chosen => Glyph.check,
      KitTvIcon.submenu => Glyph.chevronRight,
      KitTvIcon.viewMenu => Glyph.viewIcons,
      KitTvIcon.tabsMenu => Glyph.duplicateTab,
      KitTvIcon.folderMenu => Glyph.folder,
      KitTvIcon.selectMenu => Glyph.success,
      KitTvIcon.infoMenu => Glyph.info,
      KitTvIcon.closeMenu => Glyph.arrowLeft,
      KitTvIcon.play => Glyph.play,
      KitTvIcon.pause => Glyph.pause,
      KitTvIcon.clearFinished => Glyph.cleanUp,
      KitTvIcon.running => Glyph.sync,
      KitTvIcon.succeeded => Glyph.success,
      KitTvIcon.failed => Glyph.error,
      KitTvIcon.canceled => Glyph.canceled,
    },
    size: size,
    color: color,
  );

  @override
  Widget placeIcon(KitPlace place, double size, KitTvLook s) => ServiceLogo(
    place.remote,
    path: place.path,
    child: MacIcon(
      macPlaceGlyph(place),
      size: size,
      color: place.kind == KitPlaceKind.drive ? s.muted : s.accent,
    ),
  );

  @override
  Widget fileIcon(RcloneFile file, double size) =>
      MacFileIcon(file: file, size: size);

  @override
  Widget picture(BrowserState s, RcloneFile file, double size) => MacItemArt(
    remote: s.remote!,
    folder: s.path,
    file: file,
    size: size,
    largestIcon: 72,
    cloudMark: false,
  );

  @override
  String date(BuildContext context, DateTime? time) =>
      time == null ? '' : macDate(context, time);

  @override
  KitFact fact(KitFact f) => KitFact(
    switch (f.label) {
      'Type' => 'Kind',
      'Location' => 'Where',
      'Date modified' => 'Modified',
      'Space used' => 'Used',
      'Space free' => 'Free',
      'Total size' => 'Total Size',
      'Stored on' => 'Stored On',
      final label => label,
    },
    f.value == 'File folder' ? 'Folder' : f.value,
    isPath: f.isPath,
    note: f.note,
  );
}

/// The order of the menus of a window (`mac_menus.dart`), without what floats
/// over the files.
class _Menus extends KitTvMenus {
  const _Menus();

  static const _line = KitMenuSeparator();

  @override
  KitTvStyle get style => const MacTvStyle();

  @override
  String label(AppCommand c, CommandScope s) => switch (c.id) {
    'properties' => 'Get Info',
    'search' => 'Search This Folder',
    'copyTo' => 'Copy To',
    'moveTo' => 'Move To',
    // The title of the menu says what.
    'copy' => 'Copy',
    'compress' => 'Compress\u2026',
    'setSyncSource' => 'Set as Sync Source',
    'refresh' => 'Reload',
    _ => macCommandLabel(c, s),
  };

  /// More of them than in a window: they are read from across the room.
  @override
  Widget? art(AppCommand c, CommandScope s) => switch (kitTvGlyph(c, s)) {
    final glyph? => MacIcon(glyph),
    null => null,
  };

  static final _new = AppCommand(
    id: 'new',
    label: (_) => 'Add',
    children: (_) => [
      [AppCommands.uploadFile, AppCommands.uploadUrl],
      [
        AppCommands.addRemote,
        AppCommands.quickConnect,
        AppCommands.importRemotes,
        AppCommands.encryptRemote,
        AppCommands.addLocation,
      ],
    ],
  );

  @override
  List<KitMenuEntry> folder(CommandScope s, {VoidCallback? onSearch}) => [
    ...rows(s, [
      if (s.remote != null) [AppCommands.newFolder],
      [AppCommands.paste, AppCommands.moveHere, AppCommands.undo],
    ]),
    _line,
    if (s.remote != null) ...[
      if (onSearch != null) search(s, onSearch),
      view(s),
    ],
    ...rows(s, [
      if (s.remote != null) [AppCommands.sort, AppCommands.refresh],
      [AppCommands.up, AppCommands.forward],
      [AppCommands.properties, AppCommands.pin, AppCommands.copyPath],
      [AppCommands.selectAll, AppCommands.invertSelection],
      [AppCommands.sync, AppCommands.setSyncSource, AppCommands.syncToHere],
      [_new],
    ]),
    tabs(s),
    ...sides(s),
    _line,
    ...rows(s, KitTvMenus.tools),
  ];

  @override
  List<KitMenuEntry> item(CommandScope s, KitTvItemActs acts) {
    final more = rows(s, [
      [
        AppCommands.download,
        AppCommands.extractHere,
        AppCommands.extractTo,
        AppCommands.listArchive,
      ],
      [
        AppCommands.checksums,
        AppCommands.showThumbnail,
        AppCommands.copyPath,
        AppCommands.reveal,
      ],
      [AppCommands.sync, AppCommands.setSyncSource, AppCommands.syncToHere],
    ]);
    return [
      ...rows(s, [
        [
          AppCommands.openItem,
          AppCommands.openNewTab,
          AppCommands.openOtherPane,
          AppCommands.openExternal,
          AppCommands.showInFolder,
        ],
        [AppCommands.delete],
      ]),
      _line,
      if (s.files.length == 1) details(acts),
      ...rows(s, [
        [
          AppCommands.rename,
          AppCommands.calculateFolder,
          AppCommands.compress,
          AppCommands.duplicate,
        ],
        [
          AppCommands.copy,
          AppCommands.cut,
          AppCommands.pasteInto,
          AppCommands.copyTo,
          AppCommands.moveTo,
          if (s.split) ...[AppCommands.copyToOther, AppCommands.moveToOther],
        ],
      ]),
      _line,
      ...select(acts),
      ...rows(s, [
        [
          // Where both lead to the same link, once is enough.
          if (!AppCommands.publicLink.applies(s)) AppCommands.share,
          AppCommands.publicLink,
          AppCommands.pin,
        ],
      ]),
      _line,
      KitMenuItem(
        label: style.words.more,
        art: style.icon(KitTvIcon.more),
        children: () => more,
      ),
      thisFolder(s, acts),
    ];
  }

  /// Get Info of a place is a window of its own, and its tile says how full it
  /// is.
  @override
  List<KitMenuEntry> place(CommandScope s) => rows(s, [
    for (final group in macMenuGroups(MacMenu.place))
      [
        for (final c in group)
          if (c.id != 'mac.placeInfo') c,
      ],
  ]);
}

/// The Linux Style layout on a television. Its file manager has no such form: the
/// arrangement is the shared one of `ui/layout_kit/kit_tv_*.dart`, and the
/// colors, shapes, icons, words and menus are of this layout.
///
/// It stands on nothing else in `ui/linux/`, and is not in `linux_spec.dart` yet.
library;

import 'dart:math';

import 'package:airclone_rc/airclone_rc.dart' show RcloneFile;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/app_layout.dart';
import '../../state/browser_controller.dart';
import '../../state/device_form.dart';
import '../../state/local_locations.dart';
import '../../state/system_dates.dart';
import '../commands/app_commands.dart';
import '../explorer/explorer_item_art.dart';
import '../file_icon.dart' show FileKind, kindOf;
import '../icons/app_art.dart';
import '../icons/app_glyph.dart';
import '../layout_kit/kit_tv_app.dart';
import '../layout_kit/kit_tv_look.dart';
import '../layout_kit/kit_tv_menus.dart';
import '../layout_kit/menu_panel.dart'
    show KitMenuEntry, KitMenuItem, KitMenuSeparator;
import '../layout_kit/places.dart';
import '../layout_kit/service_logo.dart';
import '../layout_kit/text_size.dart';
import '../layouts/layout_session.dart';
import '../theme/tokens.dart';

/// How heavy the lines of the icons are.
const _lines = GlyphStyle.bold;

/// The layout on a television, and [child] on everything else.
class LinuxTvOr extends ConsumerWidget {
  const LinuxTvOr({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ref.watch(deviceFormProvider) != DeviceForm.tv
      ? child
      : KitTvApp(
          style: const LinuxTvStyle(),
          ready: ref.watch(layoutSessionProvider(AppLayout.linux)),
        );
}

class LinuxTvStyle extends KitTvStyle {
  const LinuxTvStyle();

  /// No letter is smaller than this from across the room.
  static const double _least = 16;

  /// The smallest letters of the shared pages and questions are 11 at a desk.
  static const double otherText = _least / 11;

  @override
  KitTvLook look(BuildContext context) {
    final c = AircloneTheme.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    // What has the focus is a shade darker and gets the ring of the app, in the
    // blue of this layout.
    return KitTvLook(
      text: c.text,
      muted: c.textMuted,
      // The one for text: the other is too pale on white.
      accent: dark ? c.primary : c.primaryHover,
      error: Color.lerp(c.error, c.text, .2)!,
      success: Color.lerp(c.success, c.text, dark ? 0 : .3)!,
      warning: c.warning,
      line: c.border,
      strongLine: c.border,
      rail: dark ? c.surfaceRaised : c.surfaceSunken,
      page: c.surface,
      menu: c.surfaceRaised,
      focus: c.text.withValues(alpha: .08),
      selected: c.text.withValues(alpha: .12),
      card: c.surfaceRaised,
      cardLine: c.border,
      title: 24,
      name: 18,
      body: 17,
      button: 16,
      pictureName: 16,
      menuTitle: 18,
      small: _least,
      least: _least,
      radius: 9,
      cardRadius: 12,
      menuRadius: 15,
      menuShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: dark ? .5 : .2),
          blurRadius: 24,
          offset: const Offset(0, 6),
        ),
      ],
      // They are words only there.
      menuIcons: false,
      railWidth: 224 * min(textScaleOf(context), 1.25),
      otherText: otherText,
      tileWidth: 200 * min(textScaleOf(context), 1.5),
      fitsTiles: true,
    );
  }

  @override
  KitTvWords get words => const KitTvWords(
    home: 'All locations',
    asRows: 'List',
    asPictures: 'Grid',
  );

  @override
  KitTvMenus get menus => const _Menus();

  @override
  List<(KitTvGroup, String)> get homeGroups => const [
    (KitTvGroup.remotes, 'Remotes'),
    (KitTvGroup.disks, 'This TV'),
    (KitTvGroup.favorites, 'Bookmarks'),
  ];

  /// A flat list there, with a line between the groups.
  @override
  List<(KitTvGroup, String)> get railGroups => const [
    (KitTvGroup.favorites, ''),
    (KitTvGroup.remotes, ''),
    (KitTvGroup.disks, ''),
  ];

  @override
  Widget icon(KitTvIcon icon, {double? size, Color? color}) => AppGlyph(
    switch (icon) {
      KitTvIcon.home => Glyph.network,
      KitTvIcon.transfers => Glyph.transfers,
      KitTvIcon.settings => Glyph.settings,
      KitTvIcon.more => Glyph.moreVertical,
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
    style: _lines,
  );

  /// In the color of the text, as everything in that side bar.
  @override
  Widget placeIcon(KitPlace place, double size, KitTvLook s) => ServiceLogo(
    place.remote,
    path: place.path,
    child: AppGlyph(
      switch (place.localKind) {
        _ when place.path.isNotEmpty => Glyph.folder,
        _ when !place.remote.isLocal => Glyph.cloud,
        LocalKind.home => Glyph.home,
        LocalKind.desktop => Glyph.desktop,
        LocalKind.documents => Glyph.document,
        LocalKind.downloads => Glyph.download,
        LocalKind.pictures => Glyph.image,
        LocalKind.videos => Glyph.video,
        LocalKind.music => Glyph.audio,
        LocalKind.root => Glyph.computer,
        LocalKind.device => Glyph.phone,
        LocalKind.folder => Glyph.folder,
        LocalKind.drive || null => Glyph.drive,
      },
      size: size,
      color: s.text,
      style: _lines,
    ),
  );

  @override
  Widget fileIcon(RcloneFile file, double size) => AppArt(
    switch (kindOf(file)) {
      FileKind.folder => Art.folder,
      FileKind.image => Art.image,
      FileKind.video => Art.video,
      FileKind.audio => Art.audio,
      FileKind.archive => Art.archive,
      FileKind.code => Art.code,
      FileKind.pdf || FileKind.document => Art.document,
      FileKind.generic => Art.unknown,
    },
    size: size,
    style: _lines,
  );

  @override
  Widget picture(BrowserState s, RcloneFile file, double size) =>
      ExplorerItemArt(
        state: s,
        file: file,
        size: size,
        largestIcon: 72,
        cloudMark: false,
        iconOf: (size) => fileIcon(file, size),
      );

  @override
  String date(BuildContext context, DateTime? time) => time == null
      ? ''
      : systemDateTime(
          time.toLocal(),
          locale: View.of(context).platformDispatcher.locale,
          use24: MediaQuery.alwaysUse24HourFormatOf(context),
        );
}

/// The order of the menus there: what opens, the clipboard, the name, what sends
/// it elsewhere, then the delete and last the properties.
class _Menus extends KitTvMenus {
  const _Menus();

  static const _line = KitMenuSeparator();

  @override
  KitTvStyle get style => const LinuxTvStyle();

  @override
  String label(AppCommand c, CommandScope s) => switch (c.id) {
    // The dots are for the question, which only a trash does not need.
    'delete' when s.binName == null => 'Delete\u2026',
    'rename' => 'Rename\u2026',
    _ => c.label(s),
  };

  @override
  List<KitMenuEntry> folder(CommandScope s, {VoidCallback? onSearch}) => [
    ...rows(s, [
      [AppCommands.newMenu],
      [AppCommands.paste, AppCommands.moveHere, AppCommands.undo],
    ]),
    _line,
    if (s.remote != null) ...[
      if (onSearch != null) search(s, onSearch),
      view(s),
    ],
    ...rows(s, [
      if (s.remote != null) [AppCommands.sort, AppCommands.refresh],
      [
        AppCommands.up,
        AppCommands.forward,
        AppCommands.pin,
        AppCommands.copyPath,
      ],
      [AppCommands.selectAll, AppCommands.invertSelection],
      [AppCommands.sync, AppCommands.setSyncSource, AppCommands.syncToHere],
    ]),
    _line,
    tabs(s),
    ...sides(s),
    _line,
    ...rows(s, KitTvMenus.tools),
    _line,
    ...rows(s, [
      [AppCommands.properties],
    ]),
  ];

  @override
  List<KitMenuEntry> item(CommandScope s, KitTvItemActs acts) {
    final more = rows(s, [
      [
        AppCommands.pin,
        AppCommands.copyPath,
        AppCommands.checksums,
        AppCommands.showThumbnail,
        AppCommands.reveal,
      ],
      [AppCommands.sync, AppCommands.setSyncSource, AppCommands.syncToHere],
    ]);
    return [
      if (acts.open case final open?)
        KitMenuItem(label: AppCommands.open.label(s), onSelected: open),
      ...rows(s, [
        [
          AppCommands.openNewTab,
          AppCommands.openOtherPane,
          AppCommands.openExternal,
          AppCommands.showInFolder,
        ],
      ]),
      _line,
      ...select(acts),
      ...rows(s, [
        [
          AppCommands.cut,
          AppCommands.copy,
          AppCommands.pasteInto,
          AppCommands.moveTo,
          AppCommands.copyTo,
          if (s.split) ...[AppCommands.moveToOther, AppCommands.copyToOther],
        ],
        [
          AppCommands.rename,
          AppCommands.calculateFolder,
          AppCommands.duplicate,
          AppCommands.compress,
          AppCommands.extractHere,
          AppCommands.extractTo,
          AppCommands.listArchive,
        ],
        [
          // Where both lead to the same link, once is enough.
          if (!AppCommands.publicLink.applies(s)) AppCommands.share,
          AppCommands.publicLink,
          AppCommands.download,
        ],
      ]),
      _line,
      KitMenuItem(label: style.words.more, children: () => more),
      thisFolder(s, acts),
      _line,
      ...rows(s, [
        [AppCommands.delete],
      ]),
      _line,
      if (s.files.length == 1) details(acts),
    ];
  }
}

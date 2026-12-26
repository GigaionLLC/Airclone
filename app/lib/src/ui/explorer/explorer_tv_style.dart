/// How the television form looks in Windows Style, and what is in its menus. The
/// form itself is in `ui/layout_kit/kit_tv_*.dart`.
library;

import 'package:airclone_rc/airclone_rc.dart' show RcloneFile;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../../state/explorer_view.dart';
import '../commands/app_commands.dart';
import '../icons/app_glyph.dart';
import '../layout_kit/kit_tv_look.dart';
import '../layout_kit/kit_tv_menus.dart';
import '../layout_kit/kit_tv_views.dart';
import '../layout_kit/menu_panel.dart' show KitMenuEntry;
import '../layout_kit/places.dart';
import 'explorer_command_icons.dart' show kExplorerGlyphStyle;
import 'explorer_details_pane.dart';
import 'explorer_file_area_details.dart' show explorerDate;
import 'explorer_icons.dart';
import 'explorer_item_art.dart';
import 'explorer_menu_commands.dart' show explorerMenuRows;
import 'explorer_nav_pane_row.dart' show explorerIconOf;
import 'explorer_style.dart';
import 'explorer_this_pc.dart' show ExplorerPcGroup;
import 'explorer_this_pc_tile.dart' show ExplorerStorageBar;

class ExplorerTvStyle extends KitTvStyle {
  const ExplorerTvStyle();

  @override
  KitTvLook look(BuildContext context) {
    final s = ExplorerStyle.of(context);
    return KitTvLook(
      text: s.c.text,
      muted: s.c.textMuted,
      accent: s.c.primary,
      error: s.c.error,
      success: s.c.success,
      warning: s.c.warning,
      line: s.c.border,
      strongLine: s.c.borderStrong,
      rail: s.strip,
      page: s.content,
      menu: s.flyout,
      focus: s.itemHover,
      selected: s.itemSelected,
    );
  }

  @override
  KitTvMenus get menus => const _Menus();
  @override
  KitTvViews get views => const _Views();

  @override
  List<(KitTvGroup, String)> get homeGroups => [
    (KitTvGroup.favorites, ExplorerPcGroup.folders.title),
    (KitTvGroup.disks, ExplorerPcGroup.drives.title),
    (KitTvGroup.remotes, ExplorerPcGroup.cloud.title),
  ];

  @override
  List<(KitTvGroup, String)> get railGroups => const [
    (KitTvGroup.favorites, 'Folders'),
    (KitTvGroup.remotes, 'Cloud'),
  ];

  @override
  Widget icon(KitTvIcon icon, {double? size, Color? color}) => switch (icon) {
    KitTvIcon.split => AppGlyph(
      Glyph.splitView,
      size: size,
      color: color,
      style: kExplorerGlyphStyle,
    ),
    KitTvIcon.otherSide => AppGlyph(
      Glyph.openInOtherPane,
      size: size,
      color: color,
      style: kExplorerGlyphStyle,
    ),
    _ => _icon(icon, size, color),
  };

  static Widget _icon(KitTvIcon icon, double? size, Color? color) => Icon(
    switch (icon) {
      KitTvIcon.split => FluentIcons.desktop_24_regular,
      KitTvIcon.home => FluentIcons.tv_24_regular,
      KitTvIcon.transfers ||
      KitTvIcon.otherSide => FluentIcons.arrow_swap_24_regular,
      KitTvIcon.settings => FluentIcons.settings_24_regular,
      KitTvIcon.more => FluentIcons.more_horizontal_24_regular,
      KitTvIcon.search => FluentIcons.search_24_regular,
      KitTvIcon.paste => FluentIcons.clipboard_paste_24_regular,
      KitTvIcon.clear => FluentIcons.dismiss_24_regular,
      KitTvIcon.tryAgain => FluentIcons.arrow_clockwise_24_regular,
      KitTvIcon.signIn => FluentIcons.person_key_20_regular,
      KitTvIcon.failedFolder => FluentIcons.cloud_dismiss_48_regular,
      KitTvIcon.ticked => FluentIcons.checkbox_checked_24_filled,
      KitTvIcon.unticked => FluentIcons.checkbox_unchecked_24_regular,
      KitTvIcon.addRemote => FluentIcons.add_circle_32_regular,
      KitTvIcon.quickConnect => FluentIcons.flash_32_regular,
      KitTvIcon.chosen => FluentIcons.checkmark_24_filled,
      KitTvIcon.submenu => FluentIcons.chevron_right_20_regular,
      KitTvIcon.viewMenu => FluentIcons.grid_20_regular,
      KitTvIcon.tabsMenu => FluentIcons.tab_desktop_20_regular,
      KitTvIcon.folderMenu => FluentIcons.folder_20_regular,
      KitTvIcon.selectMenu => FluentIcons.checkbox_checked_20_regular,
      KitTvIcon.infoMenu => FluentIcons.info_20_regular,
      KitTvIcon.cancelMenu => FluentIcons.dismiss_20_regular,
      KitTvIcon.retryMenu => FluentIcons.arrow_clockwise_20_regular,
      KitTvIcon.closeMenu => FluentIcons.arrow_left_20_regular,
      KitTvIcon.play => FluentIcons.play_24_regular,
      KitTvIcon.pause => FluentIcons.pause_24_regular,
      KitTvIcon.clearFinished => FluentIcons.broom_24_regular,
      KitTvIcon.running => FluentIcons.arrow_sync_24_regular,
      KitTvIcon.succeeded => FluentIcons.checkmark_circle_24_regular,
      KitTvIcon.failed => FluentIcons.error_circle_24_regular,
      KitTvIcon.canceled => FluentIcons.dismiss_circle_24_regular,
    },
    size: size,
    color: color,
  );

  @override
  Widget placeIcon(KitPlace place, double size, KitTvLook s) =>
      explorerIconOf(place, size);

  @override
  Widget fileIcon(RcloneFile file, double size) =>
      ExplorerFileIcon(file: file, size: size);

  @override
  Widget picture(BrowserState s, RcloneFile file, double size) =>
      ExplorerItemArt(
        state: s,
        file: file,
        size: size,
        largestIcon: 72,
        cloudMark: false,
      );

  @override
  Widget storageBar(KitTvLook s, double share) =>
      ExplorerStorageBar(share: share);

  @override
  String date(BuildContext context, DateTime? time) =>
      explorerDate(context, time);

  @override
  Widget details(BuildContext context) => const KitTvLarger(
    by: 1.2,
    child: ExplorerDetailsPane(width: 380, resizable: false),
  );
}

class _Menus extends KitTvMenus {
  const _Menus();

  @override
  KitTvStyle get style => const ExplorerTvStyle();

  @override
  List<KitMenuEntry> rows(CommandScope s, List<List<AppCommand>> groups) =>
      explorerMenuRows(s, groups);
}

/// The views of this layout that look like one of the two there are here keep
/// being what they are.
class _Views extends KitTvViews {
  const _Views();

  static bool _isPictures(ExplorerView view) => switch (view) {
    ExplorerView.extraLarge ||
    ExplorerView.large ||
    ExplorerView.medium ||
    ExplorerView.small ||
    ExplorerView.gallery => true,
    _ => false,
  };

  @override
  bool pictures(WidgetRef ref, BrowserState s) =>
      _isPictures(ref.read(explorerViewProvider.notifier).viewOf(s));

  @override
  void choose(WidgetRef ref, int pane, {required bool pictures}) => ref
      .read(explorerViewProvider.notifier)
      .choose(pane, pictures ? ExplorerView.large : ExplorerView.details);

  @override
  void fit(WidgetRef ref, int pane) {
    final views = ref.read(explorerViewProvider.notifier)..fit(pane);
    final s = ref.read(paneProvider(pane));
    final view = views.viewOf(s);
    if (view.isFlat || s.remote == null) return;
    choose(ref, pane, pictures: _isPictures(view));
  }

  @override
  void follow(
    WidgetRef ref,
    int pane,
    BrowserState? was,
    BrowserState now, {
    required bool sameTab,
  }) => ref
      .read(explorerViewProvider.notifier)
      .follow(pane, was, now, sameTab: sameTab);

  @override
  List<RcloneFile> order(WidgetRef ref, BrowserState s) => explorerOrder(
    s.visibleEntries,
    key: s.sortKey,
    folderBytes: (file) => s.folderBytesAt(s.path, file),
    ascending: s.ascending,
    byType: ref.read(explorerViewProvider.notifier).byTypeIn(s),
  );

  @override
  void watch(WidgetRef ref) => ref.watch(explorerViewProvider);
}

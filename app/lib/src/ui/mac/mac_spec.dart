/// What the rest of the app knows about the macOS Style layout.
library;

import 'package:flutter/material.dart';

import '../../state/app_layout.dart';
import '../../state/device_form.dart';
import '../commands/more_commands.dart';
import '../layout_kit/bottom_bar.dart';
import '../layout_kit/text_size.dart';
import '../layouts/layout_page.dart';
import '../layouts/layout_session.dart';
import '../layouts/layout_spec.dart';
import '../settings_screen.dart' show TitleBarSettingsRow;
import '../layout_kit/explorer_places_row.dart';
import '../theme/tokens.dart';
import 'mac_enter_hint.dart';
import 'mac_file_area.dart';
import 'mac_info.dart';
import 'mac_keys.dart';
import 'mac_path_bar.dart';
import 'mac_quick_look.dart';
import 'mac_region.dart';
import 'mac_shell.dart';
import 'mac_style.dart';
import 'mac_tv.dart';

final macSpec = LayoutSpec(
  keys: macKeys,
  pageColors: (context) {
    final style = MacStyle.of(context);
    return (background: style.content, bar: style.toolbar, text: style.name);
  },
  shell: () => const KitMessages(
    child: LayoutPage(child: MacTvOr(child: MacShell())),
  ),
  forms: DeviceForm.values.toSet(),
  windowTabs: true,
  // Hidden files have the command with the number (`extras`). It does not obey
  // the other three yet.
  parts: LayoutPart.values.toSet().difference(const {
    LayoutPart.hiddenItems,
    LayoutPart.extensions,
    LayoutPart.checkBoxes,
    LayoutPart.compact,
  }),
  extras: {MoreCommands.hiddenItems.id},
  settings: const [
    TitleBarSettingsRow(),
    ExplorerPlacesSettingsRow(),
    MacEnterSettingsRow(),
  ],
  enter: (ref, {required keepTabs}) =>
      ref.read(layoutSessionProvider(AppLayout.mac).notifier).enter(),
  leave: (ref, {required keepTabs}) {
    arrangeViews(ref, narrow: false);
    ref
        .read(layoutSessionProvider(AppLayout.mac).notifier)
        .leave(keepTabs: keepTabs);
  },
  theme: _theme,
  titleBar: macTitleBar,
  tvText: MacTvStyle.otherText,
  isSolid: true,
  namesBin: true,
  upToHomeFolder: true,
  newestFirst: true,
  sortsByType: true,
  renamesInPlace: macRenamesInPlace,
  newFolder: macNewFolder,
  showInfo: showMacInfo,
  goToFolder: macGoToFolder,
  quickLook: showMacQuickLook,
  goToRegion: macGoToRegion,
  sidebarName: 'Sidebar',
  sidebarWidth: MacSizes.sidebarWidth,
  favoritesName: 'Favorites',
);

/// Messages float above the path bar, which says where one is. For fingers every
/// question and page has buttons as large as those are.
ThemeData _theme(ThemeData base, DeviceForm form) =>
    _touched(form, base).copyWith(
      snackBarTheme: base.snackBarTheme.copyWith(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(MacSizes.menuRadius),
        ),
        insetPadding: const EdgeInsets.fromLTRB(
          Space.x4,
          Space.x2,
          Space.x4,
          2 * 28 + Space.x3,
        ),
      ),
    );

ThemeData _touched(DeviceForm form, ThemeData base) =>
    form == DeviceForm.phone || form == DeviceForm.tablet
    ? base.copyWith(
        visualDensity: VisualDensity.standard,
        materialTapTargetSize: MaterialTapTargetSize.padded,
      )
    : base;

/// As high and as colored as the toolbar.
final macTitleBar = TitleBarLook(
  height: (context) => scaledHeight(context, 52),
  color: (context) => MacStyle.of(context).toolbar,
  holdsTabs: false,
);

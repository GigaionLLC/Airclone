/// What the rest of the app knows about the macOS Style layout.
library;

import 'package:flutter/material.dart';

import '../../state/app_layout.dart';
import '../../state/device_form.dart';
import '../layout_kit/bottom_bar.dart';
import '../layout_kit/text_size.dart';
import '../layouts/layout_page.dart';
import '../layouts/layout_session.dart';
import '../layouts/layout_spec.dart';
import '../settings_screen.dart' show TitleBarSettingsRow;
import 'mac_enter_hint.dart';
import 'mac_file_area.dart';
import 'mac_info.dart';
import 'mac_keys.dart';
import 'mac_path_bar.dart';
import 'mac_quick_look.dart';
import 'mac_region.dart';
import 'mac_shell.dart';
import 'mac_style.dart';

final macSpec = LayoutSpec(
  keys: macKeys,
  shell: () => const KitMessages(child: LayoutPage(child: MacShell())),
  forms: const {
    DeviceForm.desktop,
    DeviceForm.web,
    DeviceForm.phone,
    DeviceForm.tablet,
  },
  windowTabs: true,
  // It does not obey these four yet.
  parts: LayoutPart.values.toSet().difference(const {
    LayoutPart.hiddenItems,
    LayoutPart.extensions,
    LayoutPart.checkBoxes,
    LayoutPart.compact,
  }),
  settings: const [TitleBarSettingsRow(), MacEnterSettingsRow()],
  enter: (ref, {required keepTabs}) =>
      ref.read(layoutSessionProvider(AppLayout.mac).notifier).enter(),
  leave: (ref, {required keepTabs}) {
    arrangeViews(ref, narrow: false);
    ref
        .read(layoutSessionProvider(AppLayout.mac).notifier)
        .leave(keepTabs: keepTabs);
  },
  // Every question and page: its buttons are as large as a finger.
  theme: (base, form) => form == DeviceForm.phone || form == DeviceForm.tablet
      ? base.copyWith(
          visualDensity: VisualDensity.standard,
          materialTapTargetSize: MaterialTapTargetSize.padded,
        )
      : base,
  titleBar: macTitleBar,
  isSolid: true,
  namesBin: true,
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

/// As high and as colored as the toolbar.
final macTitleBar = TitleBarLook(
  height: (context) => scaledHeight(context, 52),
  color: (context) => MacStyle.of(context).toolbar,
  holdsTabs: false,
);

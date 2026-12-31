/// What the rest of the app knows about the Linux Style layout.
library;

import '../../state/app_layout.dart';
import '../../state/device_form.dart';
import '../commands/app_commands.dart';
import '../layout_kit/explorer_places_row.dart';
import '../layout_kit/text_size.dart';
import '../layouts/layout_page.dart';
import '../layouts/layout_session.dart';
import '../layouts/layout_spec.dart';
import '../settings_screen.dart' show TitleBarSettingsRow;
import 'linux_captions_dialog.dart';
import 'linux_columns_dialog.dart';
import 'linux_file_area.dart';
import 'linux_keys.dart';
import 'linux_menus.dart';
import 'linux_message.dart';
import 'linux_pattern_dialog.dart';
import 'linux_preview.dart';
import 'linux_properties.dart';
import 'linux_region.dart';
import 'linux_shell.dart';
import 'linux_style.dart';
import 'linux_tab_overview.dart';
import 'linux_tv.dart';

final linuxSpec = LayoutSpec(
  keys: linuxKeys,
  pageColors: (context) {
    final style = LinuxStyle.of(context);
    return (
      background: style.color.content,
      bar: style.color.content,
      text: style.color.text,
    );
  },
  shell: () => const LayoutPage(child: LinuxTvOr(child: LinuxShell())),
  forms: const {
    DeviceForm.desktop,
    DeviceForm.web,
    DeviceForm.tablet,
    DeviceForm.phone,
    DeviceForm.tv,
  },
  windowTabs: true,
  parts: const {
    LayoutPart.iconView,
    LayoutPart.foldingList,
    LayoutPart.regions,
  },
  extras: MoreCommands.allIds,
  namesBin: true,
  settings: const [TitleBarSettingsRow(), ExplorerPlacesSettingsRow()],
  enter: (ref, {required keepTabs}) =>
      ref.read(layoutSessionProvider(AppLayout.linux).notifier).enter(),
  leave: (ref, {required keepTabs}) => ref
      .read(layoutSessionProvider(AppLayout.linux).notifier)
      .leave(keepTabs: keepTabs),
  theme: linuxTheme,
  messageWidth: (form) => switch (form) {
    DeviceForm.phone || DeviceForm.tv => null,
    _ => LinuxSizes.messageWidth,
  },
  titleBar: linuxTitleBar,
  tvText: LinuxTvStyle.otherText,
  isSolid: true,
  iconSteps: linuxIconSteps,
  renamesInPlace: linuxRenamesInPlace,
  showInfo: showLinuxProperties,
  infoName: 'Properties',
  // There is one field for both.
  goToFolder: (s) => AppCommands.editAddress.call(s),
  quickLook: showLinuxPreview,
  opensArchives: true,
  goToRegion: linuxGoToRegion,
  folderMenu: showLinuxFolderMenu,
  selectPattern: showLinuxPattern,
  chooseColumns: showLinuxColumns,
  chooseCaptions: showLinuxCaptions,
  tabOverview: showLinuxTabOverview,
  newTabShowsFolder: true,
  tabsOpenBehind: true,
  sidebarName: 'Sidebar',
  // As wide as the window says: `LinuxFit.sidebar`.
  sidebarWidth: 0,
  favoritesName: 'Bookmarks',
);

/// The grid has five sizes and the list three; each view keeps its own.
const linuxIconSteps = (
  grid: SizeSteps([48, 64, 96, 168, 256], normal: 96),
  list: SizeSteps([16, 32, 64], normal: 32),
);

/// As high as the strips on top, and the color of the one the buttons of the
/// window stand on.
final linuxTitleBar = TitleBarLook(
  height: (context) => scaledHeight(context, 46),
  color: (context) => LinuxStyle.of(context).strip,
);

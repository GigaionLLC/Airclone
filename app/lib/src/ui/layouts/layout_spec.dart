/// What the rest of the app knows about each layout: one [LayoutSpec] per
/// [AppLayout], in [layoutSpecs]. Ask this rather than which layout it is.
///
/// How far a layout is proven per device is `state/app_layout.dart`.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/app_layout.dart';
import '../../state/build_flavor.dart';
import '../../state/device_form.dart';
import '../commands/app_commands.dart' show CommandScope;
import '../commands/layout_keys.dart';
import '../explorer/explorer_spec.dart';
import '../linux/linux_spec.dart';
import '../mac/mac_spec.dart';

/// Parts not every layout has. The commands for them exist only where they are.
enum LayoutPart {
  previewPane,
  pathBar,
  statusBar,
  columnView,
  iconView,
  galleryView,

  /// A list whose folders fold open in place, instead of a list and a tree. Say
  /// it to `listFoldsIn` (`state/arranged_layout.dart`) too.
  foldingList,

  /// Keys that go from one part of the window to the next.
  regions,

  // The switches of `state/layout_options.dart` that its files obey.
  hiddenItems,
  extensions,
  checkBoxes,
  compact,
}

/// How a layout draws the title bar of a Windows window while that is ours to
/// draw (`state/title_bar.dart`). It must match the row that stands in it.
class TitleBarLook {
  const TitleBarLook({
    required this.height,
    required this.color,
    this.holdsTabs = true,
  });
  final double Function(BuildContext context) height;
  final Color Function(BuildContext context) color;

  /// It is the row of the tabs that stands in it, and not the toolbar.
  final bool holdsTabs;
}

/// The sizes a view steps through, smallest first.
@immutable
class SizeSteps {
  const SizeSteps(this.all, {required this.normal});
  final List<double> all;
  final double normal;

  /// The one a view of [size] is drawn in.
  double nearest(double size) =>
      all.reduce((a, b) => (b - size).abs() < (a - size).abs() ? b : a);
}

/// Something done when the window is arranged for a layout, or for another one
/// instead. With [keepTabs] both have window tabs, which stay as they are.
typedef LayoutChange = void Function(WidgetRef ref, {required bool keepTabs});

@immutable
class LayoutSpec {
  const LayoutSpec({
    required this.keys,
    required this.pageColors,
    this.shell,
    this.forms = const {},
    this.windowTabs = false,
    this.parts = const {},
    this.settings = const [],
    this.enter,
    this.leave,
    this.theme,
    this.messageWidth,
    this.titleBar,
    this.tvText,
    this.isSolid = false,
    this.namesBin = false,
    this.explorerViews = false,
    this.newestFirst = false,
    this.sortsByType = false,
    this.renamesInPlace,
    this.newFolder,
    this.showInfo,
    this.goToFolder,
    this.quickLook,
    this.opensArchives = false,
    this.upToHomeFolder = false,
    this.goToRegion,
    this.extras = const {},
    this.iconSteps,
    this.folderMenu,
    this.selectPattern,
    this.chooseColumns,
    this.chooseCaptions,
    this.tabOverview,
    this.newTabShowsFolder = false,
    this.tabsOpenBehind = false,
    this.infoName = 'Get info',
    this.sidebarName = 'Navigation pane',
    this.sidebarWidth = 240,
    this.favoritesName = 'Quick access',
  });

  final LayoutKeys keys;

  /// The colours of a page that all layouts share, such as Settings on a
  /// window too narrow for the dialog: its background, its bar and its text.
  final ({Color background, Color bar, Color text}) Function(
    BuildContext context,
  )
  pageColors;

  /// The whole home screen. Null is Airclone's own, in `HomeScreen`.
  final Widget Function()? shell;

  /// The devices [shell] has an arrangement for. On any other the window is
  /// arranged as Airclone, keys and tabs included.
  final Set<DeviceForm> forms;

  /// The window has one row of tabs, rather than each pane its own.
  final bool windowTabs;
  final Set<LayoutPart> parts;

  /// Its own rows in Settings, below the choice of layout.
  final List<Widget> settings;

  final LayoutChange? enter;
  final LayoutChange? leave;

  /// What it changes about the theme of the whole app.
  final ThemeData Function(ThemeData base, DeviceForm form)? theme;

  /// How wide a message at the bottom is, where it is not as wide as the window.
  /// Not in [theme]: that fades from one layout to the other, and halfway a width
  /// without the floating behavior is an error.
  final double? Function(DeviceForm form)? messageWidth;

  /// Null while no row of it stands in the title bar.
  final TitleBarLook? titleBar;

  /// How large the letters of questions and pages that all layouts share are on a
  /// television, at least; 1 is as at a desk. Null leaves them.
  final double? tvText;

  /// Nothing behind the window shows through it.
  final bool isSolid;

  /// Its menus say "Move to Trash" where that is what a delete does. Otherwise
  /// they say "Delete" everywhere, as Windows does.
  final bool namesBin;

  /// It shows files in the views of `state/explorer_view.dart`, which can also
  /// sort by type.
  final bool explorerViews;

  /// Sorting by date or size starts with the newest or largest.
  final bool newestFirst;

  /// Its views can show files in the order `SortKey.type`.
  final bool sortsByType;

  /// Whether its file area edits the name of the selected entry where it is,
  /// when asked with `askExplorerFiles`. Null: never.
  final bool Function(CommandScope s)? renamesInPlace;

  /// Makes a folder in the open one. Null asks for its name first.
  final void Function(CommandScope s)? newFolder;

  /// Get info. Null opens the details pane.
  final void Function(CommandScope s)? showInfo;

  /// Go to folder. Null asks in a dialog.
  final void Function(CommandScope s)? goToFolder;

  /// Looks at what is selected, folders and several items included. Null opens
  /// the preview, which is for one file.
  final void Function(CommandScope s)? quickLook;

  /// Opening an archive shows what is in it, rather than its preview.
  final bool opensArchives;

  /// Up from the top of a folder in the user's own one, such as Documents, goes
  /// to the folder it is in, rather than to the start page.
  final bool upToHomeFolder;

  /// Puts the keyboard in the next part of the window; for [LayoutPart.regions].
  final void Function(CommandScope s, {required bool back})? goToRegion;

  /// The commands of `commands/more_commands.dart` it has, by id.
  final Set<String> extras;

  /// The sizes of its icons, in the grid and in the list.
  final ({SizeSteps grid, SizeSteps list})? iconSteps;

  /// What only some layouts have; a command without its hook is not there.
  final void Function(CommandScope s)? folderMenu;
  final void Function(CommandScope s)? selectPattern;
  final void Function(CommandScope s)? chooseColumns;
  final void Function(CommandScope s)? chooseCaptions;
  final void Function(CommandScope s)? tabOverview;

  /// A new tab shows the open folder rather than the start page.
  final bool newTabShowsFolder;

  /// Folders opened in a new tab do not come to the front.
  final bool tabsOpenBehind;

  /// What [showInfo] is called.
  final String infoName;

  /// What menus call these two.
  final String sidebarName;

  /// Until the user makes it another one.
  final double sidebarWidth;
  final String favoritesName;
}

/// Each beside its shell. Leaves out what this build does not contain.
final Map<AppLayout, LayoutSpec> layoutSpecs = {
  AppLayout.explorer: explorerSpec,
  // The condition is a constant, so a build without it has none of its code.
  if (kMacLayoutInBuild) AppLayout.mac: macSpec,
  AppLayout.linux: linuxSpec,
};

LayoutSpec layoutSpec(AppLayout layout) =>
    layoutSpecs[layout] ?? layoutSpecs[AppLayout.explorer]!;

/// How the window is arranged on [form] when [layout] is chosen.
AppLayout arrangementOf(AppLayout layout, DeviceForm form) =>
    layoutSpec(layout).forms.contains(form) ? layout : AppLayout.explorer;

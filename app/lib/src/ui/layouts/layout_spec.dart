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
import '../commands/app_commands.dart';
import '../commands/layout_keys.dart';
import '../explorer/explorer_form.dart';
import '../explorer/explorer_messages.dart';
import '../explorer/explorer_session.dart';
import '../explorer/explorer_shell.dart';
import '../explorer/explorer_style.dart';
import '../explorer/explorer_theme.dart';
import '../layout_kit/text_size.dart';
import '../linux/linux_shell.dart';
import '../mac/mac_shell.dart';
import '../settings_screen.dart' show TitleBarSettingsRow;
import 'layout_page.dart';
import 'layout_session.dart';

/// Parts not every layout has. The commands for them exist only where they are.
enum LayoutPart { previewPane, pathBar, statusBar, columnView, iconView }

/// How a layout draws the title bar of a Windows window while that is ours to
/// draw (`state/title_bar.dart`). It must match the row that stands in it.
class TitleBarLook {
  const TitleBarLook({required this.height, required this.color});
  final double Function(BuildContext context) height;
  final Color Function(BuildContext context) color;
}

/// Something done when the window is arranged for a layout, or for another one
/// instead. With [keepTabs] both have window tabs, which stay as they are.
typedef LayoutChange = void Function(WidgetRef ref, {required bool keepTabs});

@immutable
class LayoutSpec {
  const LayoutSpec({
    required this.keys,
    this.shell,
    this.forms = const {},
    this.windowTabs = false,
    this.parts = const {},
    this.settings = const [],
    this.enter,
    this.leave,
    this.theme,
    this.titleBar,
    this.isSolid = false,
    this.explorerViews = false,
    this.renamesInPlace,
    this.showInfo,
    this.goToFolder,
    this.sidebarName = 'Navigation pane',
    this.favoritesName = 'Quick access',
  });

  final LayoutKeys keys;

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

  /// Null while no row of it stands in the title bar.
  final TitleBarLook? titleBar;

  /// Nothing behind the window shows through it.
  final bool isSolid;

  /// It shows files in the views of `state/explorer_view.dart`, which can also
  /// sort by type.
  final bool explorerViews;

  /// Whether its file area edits the name of the selected entry where it is,
  /// when asked with `askExplorerFiles`. Null: never.
  final bool Function(CommandScope s)? renamesInPlace;

  /// Get info. Null opens the details pane.
  final void Function(CommandScope s)? showInfo;

  /// Go to folder. Null asks in a dialog.
  final void Function(CommandScope s)? goToFolder;

  /// What menus call these two.
  final String sidebarName;
  final String favoritesName;
}

/// Leaves out what this build does not contain.
final Map<AppLayout, LayoutSpec> layoutSpecs = {
  AppLayout.airclone: LayoutSpec(keys: aircloneKeys),
  AppLayout.explorer: LayoutSpec(
    keys: explorerKeys,
    shell: () =>
        const ExplorerMessages(child: LayoutPage(child: ExplorerShell())),
    forms: DeviceForm.values.toSet(),
    windowTabs: true,
    settings: const [TitleBarSettingsRow()],
    enter: (ref, {required keepTabs}) =>
        ref.read(explorerSessionProvider.notifier).enter(),
    leave: (ref, {required keepTabs}) =>
        ref.read(explorerSessionProvider.notifier).leave(keepTabs: keepTabs),
    // A television has sizes of its own for all of this.
    theme: (base, form) => form == DeviceForm.tv
        ? base
        : explorerTheme(
            base,
            touch: form == DeviceForm.phone || form == DeviceForm.tablet,
          ),
    titleBar: explorerTitleBar,
    isSolid: true,
    explorerViews: true,
    renamesInPlace: explorerRenamesInPlace,
  ),
  // The condition is a constant, so an Apple store build has none of its code.
  if (kMacLayoutInBuild)
    AppLayout.mac: LayoutSpec(
      keys: macKeys,
      shell: () => const LayoutPage(child: MacShell()),
      forms: const {DeviceForm.desktop, DeviceForm.web},
      windowTabs: true,
      parts: const {LayoutPart.iconView, LayoutPart.columnView},
      enter: (ref, {required keepTabs}) =>
          ref.read(layoutSessionProvider(AppLayout.mac).notifier).enter(),
      leave: (ref, {required keepTabs}) => ref
          .read(layoutSessionProvider(AppLayout.mac).notifier)
          .leave(keepTabs: keepTabs),
      sidebarName: 'Sidebar',
      favoritesName: 'Favorites',
    ),
  AppLayout.linux: LayoutSpec(
    keys: linuxKeys,
    shell: () => const LayoutPage(child: LinuxShell()),
    forms: const {DeviceForm.desktop, DeviceForm.web},
    windowTabs: true,
    parts: const {LayoutPart.iconView},
    enter: (ref, {required keepTabs}) =>
        ref.read(layoutSessionProvider(AppLayout.linux).notifier).enter(),
    leave: (ref, {required keepTabs}) => ref
        .read(layoutSessionProvider(AppLayout.linux).notifier)
        .leave(keepTabs: keepTabs),
    sidebarName: 'Sidebar',
    favoritesName: 'Bookmarks',
  ),
};

LayoutSpec layoutSpec(AppLayout layout) =>
    layoutSpecs[layout] ?? layoutSpecs[AppLayout.airclone]!;

/// How the window is arranged on [form] when [layout] is chosen.
AppLayout arrangementOf(AppLayout layout, DeviceForm form) =>
    layoutSpec(layout).forms.contains(form) ? layout : AppLayout.airclone;

/// As high and as colored as the row of tabs there.
final explorerTitleBar = TitleBarLook(
  height: (context) => scaledHeight(context, ExplorerSizing.mouse.tabStrip),
  color: (context) => ExplorerStyle.of(context).strip,
);

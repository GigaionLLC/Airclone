/// The layout the window is arranged for, for everything that works differently
/// per layout: keys, commands, tabs, remembered views and sizes.
///
/// Not the same as the chosen layout (`app_layout.dart`): one that has no form
/// for this device yet leaves the window arranged as Airclone. It changes just
/// after the frame that shows the new layout, together with the tabs.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_layout.dart';
import 'linux_options.dart';

/// Written by `arrangeWindow` (`ui/layouts/layout_session.dart`) and nothing
/// else. Explorer is the fallback before the first arrangement, so every reader
/// has a layout with a shell.
final arrangedLayoutProvider = StateProvider<AppLayout>(
  (_) => AppLayout.explorer,
);

/// False until the window has been arranged once. This is the explicit "not
/// arranged yet" state: with Explorer as the fallback layout, `from == to`
/// would otherwise skip Explorer's first enter (window tabs and session).
final arrangedLayoutReadyProvider = StateProvider<bool>((_) => false);

/// Layouts with the same scope share the view remembered for each remote.
/// Explorer shares Airclone's and keeps its own choice on top of it
/// (`explorer_view.dart`); every later layout has a memory of its own, so a
/// view picked there never shows up here.
String viewScopeOf(AppLayout layout) => switch (layout) {
  AppLayout.explorer => '',
  _ => layout.name,
};

/// The window has a form that is too narrow for some views of its layout, such as
/// the columns. Written by `arrangeViews` (`ui/layouts/layout_session.dart`).
final narrowViewsProvider = StateProvider<bool>((_) => false);

/// The scope of the views in such a form. They are remembered apart, so that a
/// window made wide again looks as it did.
String narrowScopeOf(AppLayout layout) => '${viewScopeOf(layout)}$_narrow';
const _narrow = '_narrow';

/// Whether the folders with this [scope] are shown one at a time, as rows or as
/// pictures.
bool isNarrowScope(String scope) => scope.endsWith(_narrow);

/// Whether the list of the layouts with this [scope] folds its folders open in
/// place. With a mouse that is `ViewMode.tree`, and on touch `ViewMode.list`:
/// one view under one name, so these layouts never have the other of the two.
/// Null where the list and the tree are two views. Linux Style has a switch for
/// it, in [linux].
bool? listFoldsIn(String scope, LinuxOptions linux) =>
    scope == viewScopeOf(AppLayout.mac)
    ? true
    : scope == viewScopeOf(AppLayout.linux)
    ? linux.foldersOpen
    : null;

/// Whether the panes of the layouts with this [scope] can be sorted by type.
/// Explorer does that itself (`explorer_view.dart`).
bool sortsByTypeIn(String scope) => scope == viewScopeOf(AppLayout.linux);

/// The smallest and the largest icons in the grid of the layouts with this
/// [scope].
(double, double) gridSizesIn(String scope) =>
    scope == viewScopeOf(AppLayout.linux) ? (48, 256) : (80, 180);

/// The key of [remote] in `viewMemoryProvider`. No remote's name can hold a
/// colon, so the scopes never meet.
String viewKey(String scope, String remote) =>
    scope.isEmpty ? remote : '$scope:$remote';

/// The key a size is stored under. Airclone and Explorer always shared the
/// split and the height of the transfers, and still do.
String sizeKey(AppLayout layout, String key) {
  final scope = viewScopeOf(layout);
  return scope.isEmpty ? key : '${scope}_$key';
}

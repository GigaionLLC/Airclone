/// The layout the window is arranged for, for everything that works differently
/// per layout: keys, commands, tabs, remembered views and sizes.
///
/// Not the same as the chosen layout (`app_layout.dart`): one that has no form
/// for this device yet leaves the window arranged as Airclone. It changes just
/// after the frame that shows the new layout, together with the tabs.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_layout.dart';

/// Written by `arrangeWindow` (`ui/layouts/layout_session.dart`) and nothing
/// else.
final arrangedLayoutProvider = StateProvider<AppLayout>(
  (_) => AppLayout.airclone,
);

/// Layouts with the same scope share the view remembered for each remote.
/// Explorer shares Airclone's and keeps its own choice on top of it
/// (`explorer_view.dart`); every later layout has a memory of its own, so a
/// view picked there never shows up here.
String viewScopeOf(AppLayout layout) => switch (layout) {
  AppLayout.airclone || AppLayout.explorer => '',
  _ => layout.name,
};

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

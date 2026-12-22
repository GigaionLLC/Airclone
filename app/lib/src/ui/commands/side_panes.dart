import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/shell_layout.dart';
import '../inspector_panel.dart' show inspectorVisibleProvider;

/// The panes beside the files that can be shown and hidden.
///
/// The preview stands where the details do, so showing one hides the other. It
/// never comes over the files.
enum SidePane { navigation, details, preview }

/// Where the side panes are when they are shown, and which one is open over the
/// files.
@immutable
class SidePanesState {
  const SidePanesState({
    this.floating = const {},
    this.open,
    this.splits = true,
    this.previews = true,
  });

  /// The panes there is no room for beside the files. They come over them when
  /// asked for, one at a time.
  final Set<SidePane> floating;

  /// The one of [floating] that is open.
  final SidePane? open;

  /// Whether two panes of files fit next to each other.
  final bool splits;

  /// Whether there is room for the preview pane. Without it the pane is away
  /// and cannot be switched, but the choice stays.
  final bool previews;

  @override
  bool operator ==(Object other) =>
      other is SidePanesState &&
      setEquals(other.floating, floating) &&
      other.open == open &&
      other.splits == splits &&
      other.previews == previews;

  @override
  int get hashCode =>
      Object.hash(Object.hashAllUnordered(floating), open, splits, previews);
}

/// The one switch for each side pane, whatever the size of the window.
///
/// A pane that stands beside the files is the setting that was there before
/// ([sidebarVisibleProvider], [inspectorVisibleProvider]) and is remembered. One
/// that comes over the files is only open for a moment, so it leaves that
/// setting alone: a window made small and large again looks as it did.
///
/// Only a layout that floats its panes calls [arrange]. For every other this
/// changes nothing.
class SidePanes extends Notifier<SidePanesState> {
  @override
  SidePanesState build() => const SidePanesState();

  static StateProvider<bool> _docked(SidePane pane) => switch (pane) {
    SidePane.navigation => sidebarVisibleProvider,
    SidePane.details => inspectorVisibleProvider,
    SidePane.preview => previewPaneVisibleProvider,
  };

  /// Not during a build.
  void arrange({
    Set<SidePane> floating = const {},
    bool splits = true,
    bool previews = true,
  }) {
    state = SidePanesState(
      floating: floating,
      open: floating.contains(state.open) ? state.open : null,
      splits: splits,
      previews: previews,
    );
  }

  bool isShown(SidePane pane) => state.floating.contains(pane)
      ? state.open == pane
      : ref.read(_docked(pane));

  void show(SidePane pane, bool shown) {
    if (!state.floating.contains(pane)) {
      ref.read(_docked(pane).notifier).state = shown;
      final other = switch (pane) {
        SidePane.details => SidePane.preview,
        SidePane.preview => SidePane.details,
        SidePane.navigation => null,
      };
      if (shown && other != null) {
        ref.read(_docked(other).notifier).state = false;
      }
    } else if (shown || state.open == pane) {
      state = SidePanesState(
        floating: state.floating,
        open: shown ? pane : null,
        splits: state.splits,
        previews: state.previews,
      );
    }
  }

  void toggle(SidePane pane) => show(pane, !isShown(pane));

  /// Closes what is open over the files. False when nothing was.
  bool close() {
    final open = state.open;
    if (open == null) return false;
    show(open, false);
    return true;
  }
}

final sidePanesProvider = NotifierProvider<SidePanes, SidePanesState>(
  SidePanes.new,
);

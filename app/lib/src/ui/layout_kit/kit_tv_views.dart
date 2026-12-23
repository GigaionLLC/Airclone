import 'dart:async';

import 'package:airclone_rc/airclone_rc.dart' show RcloneFile;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../../state/file_order.dart';

/// How a television shows the files: as rows or as pictures. This one goes by the
/// view of the pane, which every layout but Windows Style remembers for itself.
class KitTvViews {
  const KitTvViews();

  bool pictures(WidgetRef ref, BrowserState s) => switch (s.viewMode) {
    ViewMode.grid || ViewMode.gallery || ViewMode.media => true,
    _ => false,
  };

  void choose(WidgetRef ref, int pane, {required bool pictures}) => ref
      .read(paneProvider(pane).notifier)
      .setViewMode(pictures ? ViewMode.grid : ViewMode.list);

  /// Sees to it that the pane is in one of the two views there are here. The
  /// others have a selection of their own kind, or leave files out.
  void fit(WidgetRef ref, int pane) {
    final s = ref.read(paneProvider(pane));
    if (s.remote == null || s.activeIsConsole) return;
    if (s.viewMode == ViewMode.list || s.viewMode == ViewMode.grid) return;
    choose(ref, pane, pictures: pictures(ref, s));
  }

  /// The pane went from [was] to [now].
  void follow(
    WidgetRef ref,
    int pane,
    BrowserState? was,
    BrowserState now, {
    required bool sameTab,
  }) {
    if (was?.viewMode == now.viewMode) return;
    // Not from inside the pane's own notification.
    scheduleMicrotask(() {
      if (ref.context.mounted) fit(ref, pane);
    });
  }

  /// The files that are shown, in order.
  List<RcloneFile> order(WidgetRef ref, BrowserState s) =>
      fileOrder(s.visibleEntries, key: s.sortKey, ascending: s.ascending);

  /// For what a build has to follow.
  void watch(WidgetRef ref) {}
}

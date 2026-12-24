/// What the side bar remembers, and what stands beside the name of a place.
library;

import 'dart:async';

import 'package:airclone_rc/airclone_rc.dart' show MountInfo;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../rclone/models/job.dart';
import '../../rclone/models/remote.dart';
import '../../state/app_layout.dart' show layoutPreferencesProvider;
import '../../state/bookmarks_controller.dart';
import '../../state/engine_controller.dart';
import '../../state/jobs_controller.dart';
import '../../state/mount_controller.dart';
import '../commands/window_scope.dart';
import '../layout_kit/drag.dart';
import '../layout_kit/transfers.dart';
import '../native_drag.dart';
import '../pane_drag.dart';
import 'mac_place_drop.dart';
import 'mac_style.dart';

/// The row that adds a folder of this computer, where that has to be done first
/// (`foldersNeedGrantProvider`).
const kMacAddFolder = 'Add a folder\u2026';

/// The titles of the sections that are folded.
class MacFolded extends Notifier<Set<String>> {
  static const _key = 'mac_folded_sections';

  /// A choice made while the stored one was being read wins.
  bool _chosen = false;

  @override
  Set<String> build() {
    final loaded = ref.watch(layoutPreferencesProvider);
    if (loaded != null) return _read(loaded);
    unawaited(_load());
    return const {};
  }

  static Set<String> _read(SharedPreferences p) => switch (p.get(_key)) {
    final List<Object?> all => {...all.whereType<String>()},
    _ => const {},
  };

  Future<void> _load() async {
    try {
      final p = await SharedPreferences.getInstance();
      if (!_chosen) state = _read(p);
    } catch (_) {
      // They stay open.
    }
  }

  void fold(String title, bool folded) {
    if (state.contains(title) == folded) return;
    _chosen = true;
    state = folded ? {...state, title} : state.difference({title});
    unawaited(_save([...state]));
  }

  Future<void> _save(List<String> all) async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setStringList(_key, all);
    } catch (_) {
      // Best effort: it still holds for this run of the app.
    }
  }
}

final macFoldedProvider = NotifierProvider<MacFolded, Set<String>>(
  MacFolded.new,
);

/// How far the transfers to and from [remote] are, or null while there are none.
/// Not known yet is 0.
double? macTransferOf(List<Job> all, Remote remote) {
  final mine = [
    for (final j in all)
      if (j.isActive &&
          j.type != JobType.command &&
          (j.source.startsWith('${remote.name}:') ||
              j.dest.startsWith('${remote.name}:')))
        j,
  ];
  return mine.isEmpty ? null : transferProgress(mine) ?? 0;
}

/// A ring that fills while something is copied to or from [remote].
class MacTransferRing extends ConsumerWidget {
  const MacTransferRing({super.key, required this.remote});
  final Remote remote;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // In whole percents, so that not every byte paints the side bar.
    final percent = ref.watch(
      jobsControllerProvider.select(
        (all) => switch (macTransferOf(all, remote)) {
          null => null,
          final p => percentOf(p),
        },
      ),
    );
    if (percent == null) return const SizedBox.shrink();
    final s = MacStyle.of(context);
    return Tooltip(
      message: 'Transferring, $percent%',
      child: Padding(
        padding: const EdgeInsetsDirectional.only(start: 6, end: 2),
        child: SizedBox.square(
          dimension: 14,
          child: CircularProgressIndicator(
            value: percent / 100,
            strokeWidth: 2.5,
            color: s.favoriteIcon,
            backgroundColor: s.locationIcon.withValues(alpha: .3),
          ),
        ),
      ),
    );
  }
}

/// Takes the mount of a remote away, unless files are still on their way up from
/// it: rclone would only go on with them the next time it is mounted.
Future<void> macEject(BuildContext context, WidgetRef ref, MountInfo m) async {
  final w = windowOf(context, ref);
  final mounts = ref.read(mountControllerProvider.notifier);
  final client = ref.read(engineControllerProvider).client;
  if (client == null) return;
  var waiting = 0;
  try {
    final said = await client.rpc('vfs/stats', {if (m.fs != '') 'fs': m.fs});
    final cache = said['diskCache'];
    if (cache is Map) {
      for (final key in ['uploadsInProgress', 'uploadsQueued']) {
        if (cache[key] case final num n) waiting += n.toInt();
      }
    }
  } catch (_) {
    // Without a cache there is nothing to wait for.
  }
  if (waiting == 0) return mounts.unmount(m.mountPoint);
  if (!w.context.mounted) return;
  ScaffoldMessenger.maybeOf(w.context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(
          '${m.mountPoint} was not ejected: '
          '${waiting == 1 ? '1 file is' : '$waiting files are'} '
          'still being uploaded.',
        ),
      ),
    );
}

/// Folders dropped here become favorites. Nothing is copied.
class MacPinDropArea extends ConsumerStatefulWidget {
  const MacPinDropArea({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<MacPinDropArea> createState() => MacPinDropAreaState();
}

class MacPinDropAreaState extends ConsumerState<MacPinDropArea> {
  final _label = OverlayPortalController();
  Offset _at = Offset.zero;

  List<Bookmark> _pinsOf(PaneDragData? files) => [
    for (final g in files?.folders ?? const <DragFolder>[])
      for (final f in g.files)
        if (f.isDir)
          Bookmark(
            name: files!.remote.name,
            type: files.remote.type,
            fs: files.remote.fs,
            path: joinPath(g.parentPath, f.name),
            isLocal: files.remote.isLocal,
          ),
  ];

  /// A drag of [files], or of files from another app when null, is at [at] on
  /// the screen.
  @visibleForTesting
  void over(PaneDragData? files, Offset at) {
    if (_pinsOf(files).isEmpty) return _left();
    setState(() => _at = at);
    _label.show();
  }

  void _left() {
    if (_label.isShowing) _label.hide();
  }

  /// In the order they had in their folder.
  @visibleForTesting
  void drop(PaneDragData files) {
    for (final pin in _pinsOf(files).reversed) {
      ref.read(bookmarksProvider.notifier).add(pin);
    }
  }

  @override
  Widget build(BuildContext context) => NativePaneDropRegion(
    onDrop: drop,
    highlightColor: Colors.transparent,
    child: KitDragWatch(
      onOver: (files, _, at) => over(files, at),
      onLeft: _left,
      child: OverlayPortal(
        controller: _label,
        overlayChildBuilder: (context) {
          final window = Overlay.of(context).context.findRenderObject();
          if (window is! RenderBox) return const SizedBox();
          return Positioned.fill(
            child: IgnorePointer(
              child: CustomSingleChildLayout(
                delegate: KitNearPointer(window.globalToLocal(_at)),
                child: const MacDropLabel.saying('Add to Favorites'),
              ),
            ),
          );
        },
        child: widget.child,
      ),
    ),
  );
}

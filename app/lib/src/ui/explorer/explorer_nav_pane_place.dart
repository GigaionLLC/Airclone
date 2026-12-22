import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/models/job.dart';
import '../../rclone/models/remote.dart';
import '../../state/bookmarks_controller.dart';
import '../../state/browser_controller.dart';

import '../../state/local_locations.dart';
import '../../state/remotes_provider.dart';
import '../../state/window_tabs.dart';
import '../pane_drag.dart';
import '../paste_action.dart';
import 'explorer_nav_pane_tree.dart';

/// Where a place comes from, which decides what its menu can do.
enum ExplorerPlaceKind { favorite, location, drive, remote, folder }

/// Somewhere the Explorer layout can go: a row of the navigation pane or a tile
/// on This PC.
@immutable
class ExplorerPlace {
  const ExplorerPlace({
    required this.kind,
    required this.remote,
    this.path = '',
    required this.label,
    this.localKind,
  });

  final ExplorerPlaceKind kind;
  final Remote remote;

  /// The folder within [remote]; empty for its top level.
  final String path;
  final String label;

  /// What a local place is, for its icon.
  final LocalKind? localKind;

  String get address => explorerAddress(remote, path);

  /// The folder [name] in here.
  ExplorerPlace child(String name) => ExplorerPlace(
    kind: ExplorerPlaceKind.folder,
    remote: remote,
    path: joinPath(path, name),
    label: name,
  );

  @override
  bool operator ==(Object other) =>
      other is ExplorerPlace &&
      other.kind == kind &&
      other.remote == remote &&
      other.path == path &&
      other.label == label &&
      other.localKind == localKind;

  @override
  int get hashCode => Object.hash(kind, remote, path, label, localKind);
}

/// One spelling for a folder however it was reached: `Documents` opened from
/// its own pin and through the disk it is on give the same address.
String explorerAddress(Remote remote, String path) {
  if (!remote.isLocal) {
    // The @ keeps a remote called "c" apart from the disk.
    return path.isEmpty ? '@${remote.fs}' : '@${remote.fs}/$path';
  }
  var full = '${fsRoot(remote.fs)}$path';
  while (full.endsWith('/')) {
    full = full.substring(0, full.length - 1);
  }
  // Windows does not tell "Users" from "users".
  return full.length > 1 && full[1] == ':' ? full.toLowerCase() : full;
}

/// Whether [address] is [folder] or somewhere below it.
bool explorerIsWithin(String address, String folder) =>
    address == folder || address.startsWith('$folder/');

/// The user's favorites, then their own local folders. A folder that is both
/// shows once.
final explorerPinsProvider = Provider<List<ExplorerPlace>>((ref) {
  final seen = <String>{};
  return [
    for (final b in ref.watch(bookmarksProvider))
      ExplorerPlace(
        kind: ExplorerPlaceKind.favorite,
        remote: b.remote,
        path: b.path,
        label: b.path.isEmpty ? b.name : b.path.split('/').last,
      ),
    ...ref.watch(explorerLocationsProvider),
  ].where((p) => seen.add(p.address)).toList();
});

final explorerLocationsProvider = Provider<List<ExplorerPlace>>(
  (ref) => [
    for (final l in ref.watch(userLocationsProvider))
      _local(l, ExplorerPlaceKind.location),
  ],
);

final explorerDrivesProvider = Provider<List<ExplorerPlace>>(
  (ref) => [
    for (final l in ref.watch(drivesProvider))
      _local(l, ExplorerPlaceKind.drive),
  ],
);

ExplorerPlace _local(LocalLocation l, ExplorerPlaceKind kind) => ExplorerPlace(
  kind: kind,
  remote: l.remote,
  label: l.remote.name,
  localKind: l.kind,
);

/// The remotes from the config. The app's list also has the home folder of this
/// machine in it, which is under This PC here.
final explorerRemotesProvider = Provider<AsyncValue<List<ExplorerPlace>>>(
  (ref) => ref
      .watch(remotesProvider)
      .whenData(
        (all) => [
          for (final r in all)
            if (!r.isLocal)
              ExplorerPlace(
                kind: ExplorerPlaceKind.remote,
                remote: r,
                label: r.name,
              ),
        ],
      ),
);

/// Called with a place and where on the screen its menu goes.
typedef ExplorerPlaceMenu = void Function(ExplorerPlace place, Offset at);

/// Called when files are dropped on a place.
typedef ExplorerPlaceDrop = void Function(PaneDragData files, ExplorerPlace to);

/// Shows [place] in the active pane, or This PC when it is null.
void explorerOpen(WidgetRef ref, ExplorerPlace? place) {
  final pane = ref.read(paneProvider(ref.read(activePaneProvider)).notifier);
  place == null ? pane.clear() : pane.open(place.remote, path: place.path);
}

/// Opens [place] (This PC when it is null) in a new tab of the window.
void explorerOpenInTab(WidgetRef ref, ExplorerPlace? place) => ref
    .read(windowTabsProvider.notifier)
    .openNew(remote: place?.remote, path: place?.path ?? '');

/// Whether dropping [files] on [to] would do anything: not onto the folder they
/// are in, and not a folder into itself.
bool explorerCanDrop(PaneDragData files, ExplorerPlace to) {
  if (explorerAddress(files.remote, files.parentPath) == to.address) {
    return false;
  }
  return !files.files.any(
    (f) =>
        f.isDir &&
        explorerIsWithin(
          to.address,
          explorerAddress(files.remote, joinPath(files.parentPath, f.name)),
        ),
  );
}

/// Copies dropped files into [to], asking first when a name is taken.
Future<void> explorerDrop(
  BuildContext context,
  WidgetRef ref,
  PaneDragData files,
  ExplorerPlace to,
) async {
  if (!explorerCanDrop(files, to)) return;
  // Said first, because a small file can be there before this returns.
  ref.read(explorerNavTreeProvider.notifier).changesComing(to.remote, to.path);
  await transferNamesIntoFolder(
    context,
    ref,
    srcRemote: files.remote,
    srcParentPath: files.parentPath,
    names: [for (final f in files.files) f.name],
    destRemote: to.remote,
    destPath: to.path,
    type: JobType.copy,
  );
}

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/models/remote.dart';
import '../../state/bookmarks_controller.dart';
import '../../state/browser_controller.dart';
import '../../state/explorer_view.dart';
import '../../state/local_locations.dart';
import '../../state/remotes_provider.dart';
import '../../state/window_tabs.dart';
import '../pane_drag.dart';
import 'address.dart';
import 'known_folders.dart';

/// Where a place comes from, which decides what its menu can do.
enum KitPlaceKind { favorite, location, drive, remote, folder }

/// Somewhere a layout can go besides the open folder: a row of its side bar or
/// an item on its start page.
@immutable
class KitPlace {
  const KitPlace({
    required this.kind,
    required this.remote,
    this.path = '',
    required this.label,
    this.localKind,
  });

  final KitPlaceKind kind;
  final Remote remote;

  /// The folder within [remote]; empty for its top level.
  final String path;
  final String label;

  /// What a local place is, for its icon.
  final LocalKind? localKind;

  String get address => placeKey(remote, path);

  /// The folder [name] in here.
  KitPlace child(String name) => KitPlace(
    kind: KitPlaceKind.folder,
    remote: remote,
    path: joinPath(path, name),
    label: name,
  );

  @override
  bool operator ==(Object other) =>
      other is KitPlace &&
      other.kind == kind &&
      other.remote == remote &&
      other.path == path &&
      other.label == label &&
      other.localKind == localKind;

  @override
  int get hashCode => Object.hash(kind, remote, path, label, localKind);
}

/// One spelling for a folder, to compare it by: `Documents` opened from
/// its own pin and through the disk it is on give the same address.
String placeKey(Remote remote, String path) {
  if (!remote.isLocal) {
    // The @ keeps a remote called "c" apart from the disk.
    return path.isEmpty ? '@${remote.fs}' : '@${remote.fs}/$path';
  }
  var full = '${fsRoot(remote.fs)}$path';
  while (full.endsWith('/')) {
    full = full.substring(0, full.length - 1);
  }
  // Windows does not tell "Users" from "users".
  return full.length > 1 && full[1] == ':' || full.startsWith('//')
      ? full.toLowerCase()
      : full;
}

/// Whether [address] is [folder] or somewhere below it.
bool placeIsWithin(String address, String folder) =>
    address == folder || address.startsWith('$folder/');

/// The user's favorites, then their own local folders. A folder that is both
/// shows once.
final pinnedPlacesProvider = Provider<List<KitPlace>>((ref) {
  final seen = <String>{};
  return [
    for (final b in ref.watch(bookmarksProvider))
      KitPlace(
        kind: KitPlaceKind.favorite,
        remote: b.remote,
        path: b.path,
        label: b.path.isEmpty ? b.name : b.path.split('/').last,
      ),
    ...ref.watch(locationPlacesProvider),
  ].where((p) => seen.add(p.address)).toList();
});

final locationPlacesProvider = Provider<List<KitPlace>>(
  (ref) => [
    for (final l in ref.watch(userLocationsProvider))
      _local(l, KitPlaceKind.location),
  ],
);

final drivePlacesProvider = Provider<List<KitPlace>>(
  (ref) => [
    for (final l in ref.watch(drivesProvider)) _local(l, KitPlaceKind.drive),
  ],
);

KitPlace _local(LocalLocation l, KitPlaceKind kind) => KitPlace(
  kind: kind,
  remote: l.remote,
  label: l.remote.name,
  localKind: l.kind,
);

/// The remotes from the config. The app's list also has the home folder of this
/// machine in it, which is among the drives and locations here.
final remotePlacesProvider = Provider<AsyncValue<List<KitPlace>>>(
  (ref) => ref
      .watch(remotesProvider)
      .whenData(
        (all) => [
          for (final r in all)
            if (!r.isLocal)
              KitPlace(kind: KitPlaceKind.remote, remote: r, label: r.name),
        ],
      ),
);

/// Called with a place and where on the screen its menu goes.
typedef KitPlaceMenu = void Function(KitPlace place, Offset at);

/// Called when files are dropped on a place. [move] is what the label under the
/// pointer said; null when there was none.
typedef KitPlaceDrop =
    void Function(PaneDragData files, KitPlace to, {bool? move});

/// Shows [place] in the active pane, or the start page when it is null.
void openPlace(WidgetRef ref, KitPlace? place) {
  final pane = ref.read(paneProvider(ref.read(activePaneProvider)).notifier);
  place == null
      ? pane.goHome()
      : pane.goTo(place.remote, place.path, place: true);
}

/// Opens [place] (the start page when it is null) in a new tab of the window.
void openPlaceInTab(WidgetRef ref, KitPlace? place) {
  ref
      .read(windowTabsProvider.notifier)
      .openNew(remote: place?.remote, path: place?.path ?? '');
  // A new tab has no split, and the keyboard is on what is in it.
  askExplorerFiles(ref, 0, ExplorerFileAsk.focus);
}

/// Whether dropping [files] on [to] would do anything: not onto the folder they
/// are in, unless the user asks for a copy with a key ([copies]), and not a folder
/// into itself.
bool canDropOn(PaneDragData files, KitPlace to, {bool copies = false}) {
  if (!copies &&
      files.folders.every(
        (g) => placeKey(files.remote, g.parentPath) == to.address,
      )) {
    return false;
  }
  return !files.folders.any(
    (g) => g.files.any(
      (f) =>
          f.isDir &&
          placeIsWithin(
            to.address,
            placeKey(files.remote, joinPath(g.parentPath, f.name)),
          ),
    ),
  );
}

/// Everything a pane can be opened at: the places on this computer, then the
/// remotes. This computer's places come from their own lists, so the stand-in
/// for it among the remotes is left out.
List<Remote> allPlaces(WidgetRef ref) => [
  for (final l in ref.read(userLocationsProvider)) l.remote,
  for (final l in ref.read(drivesProvider)) l.remote,
  for (final r in ref.read(remotesProvider).valueOrNull ?? const <Remote>[])
    if (!r.isLocal) r,
];

/// The user's own folder, while it is among the places on this computer.
Remote? homePlace(WidgetRef ref) => ref
    .read(userLocationsProvider)
    .where((l) => l.kind == LocalKind.home)
    .map((l) => l.remote)
    .firstOrNull;

/// Reads what was typed or pasted in the pane [from], where a path can be: every
/// such field goes through here, so that all of them understand the same. With
/// neither a remote nor a problem it is the start page, and the pane goes home.
TypedAddress readTyped(
  WidgetRef ref,
  String typed, {
  required BrowserState from,
}) => readAddress(
  cleanTyped(typed, home: homePlace(ref)),
  current: from.remote,
  places: allPlaces(ref),
  topFolders: ref.read(knownFoldersProvider).atTop(from),
);

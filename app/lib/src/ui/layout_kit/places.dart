import 'package:flutter/widgets.dart';
import '../../state/display_name.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/models/remote.dart';
import '../../state/bookmarks_controller.dart';
import '../../state/browser_controller.dart';
import '../../state/cloud_folders.dart';
import '../../state/explorer_places.dart';
import '../../state/engine_controller.dart';
import '../../state/explorer_view.dart';
import '../../state/layout_options.dart';
import '../../state/local_locations.dart';
import '../../state/remotes_provider.dart';
import '../../state/side_bar_order.dart';
import '../../state/window_tabs.dart';
import '../pane_drag.dart';
import 'address.dart';
import 'cloud_tree.dart';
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
    required String label,
    this.localKind,
  }) : name = label;

  final KitPlaceKind kind;
  final Remote remote;

  /// The folder within [remote]; empty for its top level.
  final String path;

  /// The real name, for matching and comparing.
  final String name;

  /// [name] as it is shown, its hidden signs marked.
  String get label => displayName(name);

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
      other.name == name &&
      other.localKind == localKind;

  @override
  int get hashCode => Object.hash(kind, remote, path, name, localKind);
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

/// The user's favorites and their own local folders, as they put them. A folder
/// that is both shows once. Until something was moved the favorites come first.
final pinnedPlacesProvider = Provider<List<KitPlace>>(
  (ref) => _pinned(ref, locationsFirst: false),
);

/// The same, but until something was moved the local folders come first: so it
/// was in the styles that keep the two apart.
final locationsThenPinsProvider = Provider<List<KitPlace>>(
  (ref) => _pinned(ref, locationsFirst: true),
);

/// Remote names stored in favorites are private until the config is open.
final visibleBookmarksProvider = Provider<List<Bookmark>>((ref) {
  final all = ref.watch(bookmarksProvider);
  if (ref.watch(
    engineControllerProvider.select((e) => e.phase == EnginePhase.ready),
  )) {
    return all;
  }
  return all.where((b) => b.remote.isLocal).toList();
});

/// The favorites alone, in that order.
final orderedBookmarksProvider = Provider<List<Bookmark>>(
  (ref) => ref
      .watch(sideBarOrderProvider)
      .sort(
        SideBarList.pins,
        ref.watch(visibleBookmarksProvider),
        (b) => placeKey(b.remote, b.path),
      ),
);

List<KitPlace> _pinned(Ref ref, {required bool locationsFirst}) {
  final pins = [
    for (final b in ref.watch(visibleBookmarksProvider))
      KitPlace(
        kind: KitPlaceKind.favorite,
        remote: b.remote,
        path: b.path,
        label: b.path.isEmpty ? b.name : b.path.split('/').last,
      ),
  ];
  final known = {for (final p in pins) p.address};
  final locations = [
    for (final p in ref.watch(locationPlacesProvider))
      if (!known.contains(p.address)) p,
  ];
  final seen = <String>{};
  return ref
      .watch(sideBarOrderProvider)
      .sort(
        SideBarList.pins,
        [
          if (locationsFirst) ...locations,
          ...pins,
          if (!locationsFirst) ...locations,
        ].where((p) => seen.add(p.address)).toList(),
        (p) => p.address,
      );
}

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

/// What the file manager of this computer has on its left side, such as Windows
/// Explorer. They are changed there, so none of
/// them can be moved or taken away here. Empty when the user hides them.
final explorerSidePlacesProvider = Provider<List<KitPlace>>(
  (ref) => ref.watch(layoutOptionsProvider.select((o) => o.explorerPlaces))
      ? [
          for (final l in ref.watch(explorerPlacesProvider))
            _local(l, KitPlaceKind.folder),
        ]
      : const [],
);

/// The same with each folder once. Explorer has one that a program keeps a second
/// time when it is pinned as well.
final explorerPlacesOnceProvider = Provider<List<KitPlace>>((ref) {
  final seen = <String>{};
  return [
    for (final p in ref.watch(explorerSidePlacesProvider))
      if (seen.add(p.address)) p,
  ];
});

KitPlace _local(LocalLocation l, KitPlaceKind kind) => KitPlace(
  kind: kind,
  remote: l.remote,
  label: l.remote.name,
  localKind: l.kind,
);

/// The remotes from the config, as the user put them, those in a folder too. The app's list also has the
/// home folder of this machine in it, which is among the drives and locations
/// here.
final remotePlacesProvider = Provider<AsyncValue<List<KitPlace>>>(
  (ref) => ref
      .watch(remotesProvider)
      .whenData(
        (all) => [
          for (final row in quickRows(all)) ?row.place,
          for (final row in cloudRowsOf(
            _clouds(all),
            ref.watch(cloudFoldersProvider),
            ref.watch(sideBarOrderProvider),
            unfolded: true,
          ))
            ?row.place,
        ],
      ),
);

/// The same with the folders they are in, for a side bar: what is in a folded one
/// is left out.
final cloudRowsProvider = Provider<AsyncValue<List<CloudRow>>>(
  (ref) => ref
      .watch(remotesProvider)
      .whenData(
        (all) => [
          ...quickRows(all),
          ...cloudRowsOf(
            _clouds(all),
            ref.watch(cloudFoldersProvider),
            ref.watch(sideBarOrderProvider),
            forNow: ref.watch(cloudFoldersOpenForNowProvider),
          ),
        ],
      ),
);

List<KitPlace> _clouds(List<Remote> all) => [
  for (final r in savedOnly(all))
    if (!r.isLocal)
      KitPlace(kind: KitPlaceKind.remote, remote: r, label: r.name),
];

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
  onlyAdded: ref.read(foldersNeedGrantProvider),
  topFolders: ref.read(knownFoldersProvider).atTop(from),
);

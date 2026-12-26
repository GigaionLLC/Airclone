/// Pinning folders to the side bar, and putting the pins, the clouds and the
/// groups in another order: what happens, and the menu and the keys for it. The
/// same for every style; `side_list.dart` has the dragging.
library;

import '../../state/display_name.dart';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/models/remote.dart';
import '../../state/app_layout.dart';
import '../../state/arranged_layout.dart';
import '../../state/bookmarks_controller.dart';
import '../../state/cloud_folders.dart';
import '../../state/explorer_places.dart';
import '../../state/layout_options.dart';
import '../../state/local_locations.dart';
import '../../state/side_bar_order.dart';
import '../pane_drag.dart';
import 'cloud_folder_actions.dart';
import 'cloud_tree.dart';
import 'menu_panel.dart';
import 'places.dart';
import 'side_list.dart' show KitGap;

/// What a style has in its side bar, and what it calls that.
@immutable
class KitSide {
  const KitSide({
    required this.groups,
    required this.pinTo,
    this.addFolder,
    this.locationsFirst = false,
    this.homeApart = false,
    this.emptyPins = true,
    this.addsFolders = false,
    this.icons,
  });

  /// In the order of this style, with what menus call them; see [nameOf].
  final Map<SideBarGroup, String> groups;

  /// What a label says that floats over a gap between the pins.
  final String pinTo;

  /// Where a folder of the computer is picked instead of dropped, to follow "use".
  /// Null where nothing can be dropped.
  final String? addFolder;

  /// See [locationsThenPinsProvider].
  final bool locationsFirst;

  /// The user's own folder has a row on top, and is not among the pins.
  final bool homeApart;

  /// The group of the pins is there also while there are none.
  final bool emptyPins;

  /// The same only where a folder of this computer has to be added first
  /// ([foldersNeedGrantProvider]): that group then has the row for it.
  final bool addsFolders;

  /// In menus that have icons.
  final ({
    IconData up,
    IconData down,
    IconData group,
    IconData reset,
    IconData folder,
    IconData rename,
    IconData remove,
    IconData show,
    IconData hide,
  })?
  icons;

  /// What [group] is called; null when it is not in this style.
  String? nameOf(SideBarGroup? group) =>
      group == SideBarGroup.explorer && groups.containsKey(group)
      ? explorerPlacesName
      : groups[group];

  Provider<List<KitPlace>> get _pins =>
      locationsFirst ? locationsThenPinsProvider : pinnedPlacesProvider;

  List<KitPlace> _shown(List<KitPlace> all) => homeApart
      ? [
          for (final p in all)
            if (p.localKind != LocalKind.home) p,
        ]
      : all;

  /// The rows of the group of the pins.
  List<KitPlace> watchPins(WidgetRef ref) => _shown(ref.watch(_pins));

  List<KitPlace> readPins(WidgetRef ref) => _shown(ref.read(_pins));

  /// The groups from the top down, empty ones as well.
  List<SideBarGroup> watchGroups(WidgetRef ref) =>
      ref.watch(sideBarOrderProvider).groups([...groups.keys]);

  List<SideBarGroup> readGroups(WidgetRef ref) =>
      ref.read(sideBarOrderProvider).groups([...groups.keys]);
}

List<String> _addresses(List<KitPlace> places) => [
  for (final p in places) p.address,
];

// -- One thing that can be moved ----------------------------------------------

/// A pin, a cloud or a group, and where it stands among the others.
class KitSideSpot {
  KitSideSpot._(
    this._ref,
    this.list,
    this.key,
    this._shown,
    this._all, [
    this.folder = '',
  ]);

  final WidgetRef _ref;
  final SideBarList list;
  final String key;

  /// The ones on screen, and with those that are not.
  final List<String> _shown;
  final List<String> _all;

  /// The folder that a cloud, or a folder of clouds, is in.
  final String folder;

  /// Null for a place that has no order of its own: a disk, or a folder below
  /// another one.
  static KitSideSpot? ofPlace(WidgetRef ref, KitSide side, KitPlace place) {
    if (place.kind == KitPlaceKind.remote) return _cloud(ref, place.address);
    final (list, all, shown) = switch (place.kind) {
      KitPlaceKind.favorite || KitPlaceKind.location => (
        SideBarList.pins,
        ref.read(side._pins),
        side._shown(ref.read(side._pins)),
      ),
      _ => (null, null, null),
    };
    if (list == null || !shown!.any((p) => p.address == place.address)) {
      return null;
    }
    return KitSideSpot._(
      ref,
      list,
      place.address,
      _addresses(shown),
      _addresses(all!),
    );
  }

  /// A folder of clouds, which has its place among them.
  static KitSideSpot ofFolder(WidgetRef ref, String folder) =>
      _cloud(ref, cloudFolderKey(folder)) ??
      KitSideSpot._(ref, SideBarList.clouds, cloudFolderKey(folder), [], []);

  static KitSideSpot? _cloud(WidgetRef ref, String key) {
    final all = cloudRowsRead(ref);
    final own = all.where((r) => r.key == key).firstOrNull;
    if (own == null) return null;
    return KitSideSpot._(
      ref,
      SideBarList.clouds,
      key,
      [
        for (final r in all)
          if (r.parent == own.parent) r.key,
      ],
      [for (final r in all) r.key],
      own.parent,
    );
  }

  static KitSideSpot ofGroup(WidgetRef ref, KitSide side, SideBarGroup group) {
    final all = side.readGroups(ref);
    final drives = ref.read(drivePlacesProvider);
    bool isShown(SideBarGroup g) => switch (g) {
      SideBarGroup.pins =>
        side.emptyPins ||
            side.addsFolders && ref.read(foldersNeedGrantProvider) ||
            side._shown(ref.read(side._pins)).isNotEmpty,
      SideBarGroup.explorer => ref.read(explorerSidePlacesProvider).isNotEmpty,
      SideBarGroup.computer => side._shown(drives).isNotEmpty,
      SideBarGroup.clouds => true,
    };
    return KitSideSpot._(
      ref,
      SideBarList.groups,
      group.name,
      [
        for (final g in all)
          if (isShown(g)) g.name,
      ],
      [for (final g in all) g.name],
    );
  }

  /// Why it cannot go up (-1) or down (1).
  String? blocked(int by) {
    final at = _shown.indexOf(key);
    if (by < 0 && at <= 0) return 'It is the first one';
    if (by > 0 && at >= _shown.length - 1) return 'It is the last one';
    return null;
  }

  void step(int by) {
    if (blocked(by) != null) return;
    final to = _shown.indexOf(key) + (by < 0 ? -1 : 2);
    moveBefore(to < _shown.length ? _shown[to] : null);
  }

  void moveBefore(String? before) => _ref
      .read(sideBarOrderProvider.notifier)
      .move(list, [key], before: before, shown: _all);

  /// Whether a cloud or a folder can be dropped there. Not a folder into itself,
  /// and not beside another one with its name. [beside]: at a spot among the
  /// others, so also in the folder it is in.
  bool canGo(KitGap to, {bool beside = false}) {
    if (to.into == folder) return beside;
    if (!key.startsWith('folder:')) return true;
    final own = key.substring('folder:'.length);
    return !cloudFolderWithin(to.into, own) || to.into.isEmpty
        ? !cloudFolders(
            _ref,
          ).contains(cloudFolderIn(to.into, cloudFolderName(own)))
        : false;
  }

  void moveTo(KitGap to) {
    if (list != SideBarList.clouds || to.into == folder) {
      return moveBefore(to.before);
    }
    final ref = _ref;
    var next = key;
    if (key.startsWith('folder:')) {
      final own = key.substring('folder:'.length);
      final path = cloudFolderIn(to.into, cloudFolderName(own));
      next = cloudFolderKey(path);
      moveCloudFolder(ref, own, path);
    } else {
      // The address is "@name:".
      putCloud(ref, key.substring(1, key.length - 1), to.into);
    }
    ref
        .read(sideBarOrderProvider.notifier)
        .move(
          list,
          [next],
          before: to.before,
          shown: [for (final r in cloudRowsRead(ref)) r.key],
        );
  }
}

// -- Menus and keys -----------------------------------------------------------

List<KitMenuItem> _steps(KitSide side, KitSideSpot spot) => [
  KitMenuItem(
    label: 'Move up',
    icon: side.icons?.up,
    blocked: spot.blocked(-1),
    onSelected: () => spot.step(-1),
  ),
  KitMenuItem(
    label: 'Move down',
    icon: side.icons?.down,
    blocked: spot.blocked(1),
    onSelected: () => spot.step(1),
  ),
];

/// The menu of a group: at its heading, and in that of each of its places.
List<KitMenuEntry> kitGroupRows(
  WidgetRef ref,
  KitSide side,
  SideBarGroup group,
) {
  final order = ref.read(sideBarOrderProvider);
  final reset = ref.read(sideBarOrderProvider.notifier).reset;
  final moved =
      order.of(SideBarList.groups).isNotEmpty ||
      order.of(SideBarList.clouds).isNotEmpty;
  final hides = _explorerSwitch(ref, side);
  return [
    if (group == SideBarGroup.clouds) ...[
      KitMenuItem(
        label: 'New folder…',
        icon: side.icons?.folder,
        tooltip: 'To sort your clouds. Nothing changes in the clouds.',
        onSelected: () => newCloudFolder(ref),
      ),
      const KitMenuSeparator(),
    ],
    ..._steps(side, KitSideSpot.ofGroup(ref, side, group)),
    KitMenuItem(
      label: 'Reset the order',
      icon: side.icons?.reset,
      blocked: moved ? null : 'No group and no cloud was moved',
      tooltip: 'Of the groups and the clouds. The pins stay as they are.',
      onSelected: reset,
    ),
    if (hides != null) ...[const KitMenuSeparator(), hides],
  ];
}

/// Hides the group from the file manager of this computer, or brings it back. Null
/// where there is none.
KitMenuItem? _explorerSwitch(WidgetRef ref, KitSide side) {
  final name = side.nameOf(SideBarGroup.explorer);
  if (name == null || ref.read(explorerPlacesReaderProvider) == null) {
    return null;
  }
  final shown = ref.read(layoutOptionsProvider).explorerPlaces;
  return KitMenuItem(
    label: shown
        ? 'Hide “${displayName(name)}”'
        : 'Show “${displayName(name)}”',
    icon: shown ? side.icons?.hide : side.icons?.show,
    onSelected: () => ref
        .read(layoutOptionsProvider.notifier)
        .change((o) => o.copyWith(explorerPlaces: !shown)),
  );
}

/// What the menu of [place] ends with. Without [withGroup] only the place
/// itself: for a page that has groups of its own. Without [folders] nothing about
/// those of the clouds: for a television, which does not show them.
List<KitMenuEntry> kitPlaceMoveRows(
  WidgetRef ref,
  KitSide side,
  KitPlace place, {
  bool withGroup = true,
  bool folders = true,
}) {
  final spot = KitSideSpot.ofPlace(ref, side, place);
  final group = switch (place.kind) {
    KitPlaceKind.favorite || KitPlaceKind.location => SideBarGroup.pins,
    KitPlaceKind.remote => SideBarGroup.clouds,
    KitPlaceKind.drive => SideBarGroup.computer,
    KitPlaceKind.folder => null,
  };
  final name = withGroup ? side.nameOf(group) : null;
  final hides =
      place.kind == KitPlaceKind.folder &&
          ref.read(explorerSidePlacesProvider).any((p) => identical(p, place))
      ? _explorerSwitch(ref, side)
      : null;
  final rows = <KitMenuEntry>[
    ?hides,
    if (folders &&
        place.kind == KitPlaceKind.remote &&
        !place.remote.isLocal &&
        !place.remote.temporary)
      cloudToFolder(ref, side, place.remote.name, spot?.folder ?? ''),
    if (spot != null) ..._steps(side, spot),
    if (name != null)
      KitMenuItem(
        label: 'Move the group “${displayName(name)}”',
        icon: side.icons?.group,
        children: () => kitGroupRows(ref, side, group!),
      ),
  ];
  return rows.isEmpty ? rows : [const KitMenuSeparator(), ...rows];
}

/// The menu of a folder of clouds.
List<KitMenuEntry> kitCloudFolderRows(
  WidgetRef ref,
  KitSide side,
  String folder,
) => [
  KitMenuItem(
    label: 'Rename…',
    icon: side.icons?.rename,
    onSelected: () => renameCloudFolder(ref, folder),
  ),
  KitMenuItem(
    label: 'New folder inside…',
    icon: side.icons?.folder,
    onSelected: () => newCloudFolder(ref, inside: folder),
  ),
  cloudFolderToFolder(ref, side, folder),
  const KitMenuSeparator(),
  ..._steps(side, KitSideSpot.ofFolder(ref, folder)),
  const KitMenuSeparator(),
  KitMenuItem(
    label: 'Remove the folder',
    icon: side.icons?.remove,
    tooltip: 'What is in it stays, and moves one level up.',
    onSelected: () => removeCloudFolder(ref, folder),
  ),
];

/// Whether [e] is the key that moves something in the side bar: -1 for up, 1 for
/// down. Alt and Shift with an arrow, as moving a line in many editors.
int? kitMoveKey(KeyEvent e) {
  final keys = HardwareKeyboard.instance;
  if (e is KeyUpEvent ||
      !keys.isAltPressed ||
      !keys.isShiftPressed ||
      keys.isControlPressed ||
      keys.isMetaPressed) {
    return null;
  }
  return switch (e.logicalKey) {
    LogicalKeyboardKey.arrowUp => -1,
    LogicalKeyboardKey.arrowDown => 1,
    _ => null,
  };
}

// -- Pinning ------------------------------------------------------------------

/// The folders among [files], in their order.
List<Bookmark> pinsAmong(PaneDragData? files) => [
  for (final g
      in files == null || files.remote.temporary
          ? const <DragFolder>[]
          : files.folders)
    for (final f in g.files)
      if (f.isDir) _pin(files!.remote, joinPath(g.parentPath, f.name)),
];

Bookmark pinOf(KitPlace p) => _pin(p.remote, p.path);

Bookmark _pin(Remote remote, String path) => Bookmark(
  name: remote.name,
  type: remote.type,
  fs: remote.fs,
  path: path,
  isLocal: remote.isLocal,
);

/// Without a [side], as the layout the window has. In the first arrangement of
/// Airclone and in Linux Style the local folders come first.
List<String> _pinned(WidgetRef ref, KitSide? side) {
  final locationsFirst =
      side?.locationsFirst ??
      const {
        AppLayout.airclone,
        AppLayout.linux,
      }.contains(ref.read(arrangedLayoutProvider));
  return _addresses(
    ref.read(locationsFirst ? locationsThenPinsProvider : pinnedPlacesProvider),
  );
}

/// Pins [all], in their order, in front of the pin with the address [before], or
/// at the end. One that is there already moves.
void pinFolders(
  WidgetRef ref,
  List<Bookmark> all, {
  KitSide? side,
  String? before,
}) {
  final shown = _pinned(ref, side);
  final pins = {for (final b in all) placeKey(b.remote, b.path): b};
  if (pins.isEmpty) return;
  for (final e in pins.entries) {
    if (shown.contains(e.key)) continue;
    ref.read(bookmarksProvider.notifier).add(e.value);
  }
  ref
      .read(sideBarOrderProvider.notifier)
      .move(SideBarList.pins, [...pins.keys], before: before, shown: shown);
}

/// The same for folders of this computer that come from another program: they
/// become places of their own, as with "Add a folder". Answers whether there was
/// a folder among [paths].
Future<bool> pinPaths(
  WidgetRef ref,
  List<String> paths, {
  KitSide? side,
  String? before,
}) async {
  final folders = <String, String>{};
  for (final path in paths) {
    try {
      if (!await FileSystemEntity.isDirectory(path)) continue;
    } catch (_) {
      continue; // Not to be looked at, so not to be opened either.
    }
    final at = Remote(name: '', type: 'local', fs: fsRoot(path), isLocal: true);
    folders[placeKey(at, '')] = path;
  }
  if (folders.isEmpty) return false;
  final shown = _pinned(ref, side);
  for (final e in folders.entries) {
    if (!shown.contains(e.key)) {
      ref.read(userLocationsProvider.notifier).addFolder(e.value);
    }
  }
  ref
      .read(sideBarOrderProvider.notifier)
      .move(SideBarList.pins, [...folders.keys], before: before, shown: shown);
  return true;
}

/// Takes the pin of [path] on [remote] away. Pinned again it comes last.
void unpinFolder(WidgetRef ref, Remote remote, String path) {
  ref.read(bookmarksProvider.notifier).remove(remote.fs, path);
  _forget(ref, placeKey(remote, path));
}

/// Takes a folder of this computer out of the side bar.
void removeLocation(WidgetRef ref, String fs) {
  ref.read(userLocationsProvider.notifier).remove(fs);
  _forget(
    ref,
    placeKey(Remote(name: '', type: 'local', fs: fs, isLocal: true), ''),
  );
}

void _forget(WidgetRef ref, String address) {
  // It can be there twice, as a pin and as a place of its own.
  if (_pinned(ref, null).contains(address)) return;
  ref.read(sideBarOrderProvider.notifier).forget(SideBarList.pins, address);
}

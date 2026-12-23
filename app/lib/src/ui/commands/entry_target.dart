/// Which entries an action works on, and the folder each of them lives in.
library;

import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/models/remote.dart';
import '../../state/browser_controller.dart';
import '../pane_drag.dart';

/// Where a clicked entry lives: the folder it was LISTED FROM. In the flat
/// views that is the pane's folder; in the tree it is the row's own parent —
/// which may be three levels below `state.path` (tree-view plan §2.2). Every
/// per-entry operation resolves its target from this, never from the pane.
class EntryLoc {
  const EntryLoc({
    required this.parentPath,
    required this.file,
    required this.siblings,
    required this.visibleSiblings,
  });

  final String parentPath;
  final RcloneFile file;

  /// The full loaded listing of [parentPath] (for "name already taken").
  final List<RcloneFile> siblings;

  /// The listing as shown (after the filter), for Quick Look navigation.
  final List<RcloneFile> visibleSiblings;

  String get path => joinPath(parentPath, file.name);
}

/// A tree row as an entry location: its parent is the folder it was flattened
/// out of, and its siblings are that folder's cached listing.
EntryLoc treeLoc(BrowserState state, TreeRow row) {
  final siblings = state.childrenOf(row.parentPath) ?? const <RcloneFile>[];
  return EntryLoc(
    parentPath: row.parentPath,
    file: row.file,
    siblings: siblings,
    visibleSiblings: state.shownIn(row.parentPath, siblings),
  );
}

/// A Subfolders result as an entry location. Its folder-mates come from the
/// scan, which listed that folder along with everything else — so Rename can
/// check for a taken name and Quick Look can walk the folder without a listing.
EntryLoc searchHitLoc(WidgetRef ref, int index, SearchHit hit) {
  final ctrl = ref.read(paneProvider(index).notifier);
  final siblings = ctrl.searchSiblingsOf(hit.parentPath);
  final files = siblings.isEmpty ? <RcloneFile>[hit.entry] : siblings;
  final state = ref.read(paneProvider(index));
  final visible = [
    for (final f in state.shownIn(hit.parentPath, files))
      if (!f.isDir) f,
  ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  return EntryLoc(
    parentPath: hit.parentPath,
    // Files only: a folder may share its name with a file beside it.
    file: hit.entry.isDir
        ? hit.entry
        : visible.firstWhere(
            (f) => f.name == hit.entry.name,
            orElse: () => hit.entry,
          ),
    siblings: files,
    visibleSiblings: visible.isEmpty ? [hit.entry] : visible,
  );
}

/// Some entries that share ONE source folder — the unit every transfer and
/// bulk operation takes. A selection spanning folders is a list of these.
class EntryGroup {
  const EntryGroup(this.parentPath, this.files);
  final String parentPath;
  final List<RcloneFile> files;
  List<String> get names => [for (final f in files) f.name];
}

/// [groups] without what is inside a folder that is among them too: it goes
/// along with that one, and not a second time by itself.
List<EntryGroup> outermostGroups(List<EntryGroup> groups) {
  final folders = {
    for (final g in groups)
      for (final f in g.files)
        if (f.isDir) joinPath(g.parentPath, f.name),
  };
  bool goesAlong(String folder) {
    for (var at = folder; at.isNotEmpty; at = parentOf(at)) {
      if (folders.contains(at)) return true;
    }
    return false;
  }

  return [
    for (final g in groups)
      if (!goesAlong(g.parentPath)) g,
  ];
}

/// What a drag of the rows [picked] on [remote] carries, each from the folder it
/// is in. That of [pressed], where the drag began, comes first.
PaneDragData dragOf(Remote remote, TreeRow pressed, Iterable<TreeRow> picked) {
  final groups = outermostGroups([
    for (final MapEntry(:key, :value) in groupByParent(picked).entries)
      EntryGroup(key, value),
  ]);
  final first = groups.firstWhere(
    (g) => g.parentPath == pressed.parentPath,
    orElse: () => groups.first,
  );
  return PaneDragData(
    remote,
    first.parentPath,
    first.files,
    more: [
      for (final g in groups)
        if (!identical(g, first)) (parentPath: g.parentPath, files: g.files),
    ],
  );
}

/// The pane's selection as one group per source folder. Flat views yield one
/// group at the pane's folder; the tree yields one per folder its selected
/// rows live in (plan §4.D). Empty when nothing is selected.
List<EntryGroup> selectionGroups(BrowserState state) {
  if (state.viewMode.byPath) {
    return [
      for (final e in groupByParent(state.selectedTreeRows).entries)
        EntryGroup(e.key, e.value),
    ];
  }
  final files = state.selectedEntries;
  return files.isEmpty ? const [] : [EntryGroup(state.path, files)];
}

/// What a menu action acts on: the selection, grouped by source folder,
/// when the clicked entry is part of it — else just the clicked entry, in
/// its own folder. In the flat views that is one group; in the tree it may
/// be several, and each carries its own parent.
List<EntryGroup> targetGroups(BrowserState state, EntryLoc loc) {
  final inSelection = state.viewMode.byPath
      ? state.isTreeSelected(loc.path)
      : state.isSelected(loc.file.name);
  if (inSelection) {
    final groups = selectionGroups(state);
    if (groups.isNotEmpty) return groups;
  }
  return [
    EntryGroup(loc.parentPath, [loc.file]),
  ];
}

/// The group of [groups] the user actually clicked in, first — for the
/// actions that can only take one source folder (clipboard, compress).
EntryGroup clickedGroup(List<EntryGroup> groups, EntryLoc loc) =>
    groups.firstWhere(
      (g) => g.parentPath == loc.parentPath,
      orElse: () => groups.first,
    );

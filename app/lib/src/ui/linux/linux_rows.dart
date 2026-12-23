/// What stands in the files, one after another: the entries of the open folder,
/// of the folders that are open in place, or the results of a search.
library;

import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/foundation.dart';

import '../../state/browser_controller.dart';
import '../commands/entry_target.dart';
import '../pane_drag.dart' show joinPath;

/// One row of the list or tile of the grid.
@immutable
class LinuxRow {
  const LinuxRow._(
    this.id,
    this.file,
    this.folder, {
    this.depth = 0,
    this.where,
    this.note,
    this.hit,
    this.tree,
  });

  /// Its path, made unique where a remote has several entries with one name.
  final String id;

  /// Null for a [note].
  final RcloneFile? file;

  /// The folder it was listed in. Nothing else may say where it is: only in a
  /// flat view is that the open folder.
  final String folder;

  /// How deep in the folders that are open in place.
  final int depth;

  /// Of a result: its folder, from where the search began.
  final String? where;

  /// What is said in the place of the files of a folder that is open in place.
  final TreeRow? note;
  final SearchHit? hit;
  final TreeRow? tree;

  String get path => joinPath(folder, file!.name);
  bool get isDir => file?.isDir ?? false;
}

@immutable
class LinuxRows {
  const LinuxRows._(this._key, this.all, this._at, this.order);

  static const none = LinuxRows._(null, [], {}, []);

  /// The rows [s] shows. They are in the order the pane has put them in, and are
  /// never sorted here: Select all, a range and Delete go by the same one. [was]
  /// comes back when nothing about them has changed.
  factory LinuxRows.of(BrowserState s, LinuxRows was) {
    final results = s.search.inSubfolders;
    final tree = !results && s.viewMode == ViewMode.tree;
    final key = _Key(
      results ? s.search.hits : s.entries,
      tree || results ? null : s.shownIn(s.path, s.entries),
      tree ? s.tree.children : null,
      tree ? s.tree.expanded : null,
      tree ? s.tree.errors : null,
      (s.remote?.fs, s.path, results ? '' : s.filter, s.hidden, tree, results),
    );
    if (key == was._key) return was;
    final rows = <LinuxRow>[];
    final at = <String, int>{};
    final order = <String>[];
    String take(String path) {
      var id = path;
      // No name holds this character.
      for (var n = 2; at.containsKey(id); n++) {
        id = '$path\u0000$n';
      }
      at[id] = rows.length;
      order.add(id);
      return id;
    }

    if (results) {
      for (final h in s.search.hits) {
        rows.add(
          LinuxRow._(
            take(h.absPath),
            h.entry,
            h.parentPath,
            where: h.relParent,
            hit: h,
          ),
        );
      }
    } else if (tree) {
      for (final r in s.treeRows) {
        rows.add(
          r.isEntry
              ? LinuxRow._(
                  take(r.path),
                  r.file,
                  r.parentPath,
                  depth: r.depth,
                  tree: r,
                )
              : LinuxRow._(
                  '\u0000${r.key}',
                  null,
                  r.parentPath,
                  depth: r.depth,
                  note: r,
                ),
        );
      }
    } else {
      for (final f in s.visibleEntries) {
        rows.add(LinuxRow._(take(joinPath(s.path, f.name)), f, s.path));
      }
    }
    return LinuxRows._(key, rows, at, order);
  }

  final _Key? _key;
  final List<LinuxRow> all;

  /// The place of an entry in [all], by its id.
  final Map<String, int> _at;

  /// The ids of the entries, without the notes.
  final List<String> order;

  int get length => all.length;
  bool get isEmpty => all.isEmpty;
  bool get isNotEmpty => all.isNotEmpty;
  LinuxRow operator [](int i) => all[i];
  bool has(String? id) => _at.containsKey(id);
  int? at(String? id) => _at[id];
  LinuxRow? row(String? id) => switch (_at[id]) {
    final i? => all[i],
    null => null,
  };
}

/// Lists and sets are compared by identity: they are replaced, never changed.
@immutable
class _Key {
  const _Key(
    this.files,
    this.shown,
    this.children,
    this.open,
    this.errors,
    this.rest,
  );
  final Object? files, shown, children, open, errors;
  final Object rest;

  @override
  bool operator ==(Object other) =>
      other is _Key &&
      identical(other.files, files) &&
      identical(other.shown, shown) &&
      identical(other.children, children) &&
      identical(other.open, open) &&
      identical(other.errors, errors) &&
      other.rest == rest;

  @override
  int get hashCode => rest.hashCode;
}

/// Whether the pane has [row] selected.
bool linuxRowSelected(BrowserState s, LinuxRow row) => row.file == null
    ? false
    : row.hit != null
    ? s.search.selectedPath == row.path
    : row.tree != null
    ? s.isTreeSelected(row.path)
    : s.isSelected(row.file!.name);

/// What is selected on the screen, a result of a search too.
List<RcloneFile> linuxPicked(BrowserState s) {
  if (!s.search.inSubfolders) {
    return [for (final g in selectionGroups(s)) ...g.files];
  }
  final path = s.search.selectedPath;
  return path == null
      ? const []
      : [...s.search.hits.where((h) => h.absPath == path).take(1).map(_fileOf)];
}

RcloneFile _fileOf(SearchHit h) => h.entry;

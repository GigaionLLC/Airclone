/// The rows behind the list, the icons, the gallery and the search results: in
/// what order they stand, what each is called, and how each one looks now.
library;

import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/widgets.dart';

import '../../state/display_name.dart';
import '../../rclone/models/remote.dart';
import '../../state/browser_controller.dart';
import '../../state/file_order.dart';
import '../../state/name_order.dart';
import 'mac_item.dart';

/// The views that `MacFileArea` lays out itself.
enum MacView {
  list,
  icons,
  gallery,
  results;

  /// Null for the columns and the photos by date, which are widgets of their
  /// own.
  static MacView? of(BrowserState s) => s.search.inSubfolders
      ? results
      : switch (s.viewMode) {
          ViewMode.list || ViewMode.tree => list,
          ViewMode.grid => icons,
          ViewMode.gallery => gallery,
          ViewMode.columns || ViewMode.media => null,
        };

  bool get isRows => this == list || this == results;
}

/// What search results can be sorted by. They have no dates: the search does not
/// ask for them.
enum MacResultSort { best, name, where, size, kind }

/// Work done once for a listing, however often the pane is drawn.
class MacRows {
  final _sorted = Expando<(Object, List<RcloneFile>)>();
  Object? _key;
  List<TreeRow> _rows = const [];

  List<TreeRow> of(
    BrowserState s,
    MacView view, {
    MacResultSort sort = MacResultSort.best,
    bool ascending = true,
  }) {
    final results = view == MacView.results;
    // By identity: a listing is replaced and never changed.
    final key = (
      view,
      s.path,
      results ? s.search.hits : s.shownIn(s.path, s.entries),
      results ? sort : s.sortKey,
      results ? ascending : s.ascending,
      results ? null : s.filter,
      view == MacView.list && s.viewMode.byPath
          ? (
              s.tree.children,
              s.tree.expanded,
              s.tree.errors,
              s.hidden.mode,
              s.hidden.flagged,
            )
          : null,
    );
    if (key == _key) return _rows;
    _key = key;
    return _rows = results
        ? _results[s.search.hits] = _found(s.search.hits, sort, ascending)
        : _listed(s, folds: view == MacView.list && s.viewMode.byPath);
  }

  static final _results = Expando<List<TreeRow>>();

  /// What the search in [s] found, in the order the list shows it in, to step
  /// through.
  static List<TreeRow> resultsOf(BrowserState s) =>
      _results[s.search.hits] ??
      _found(s.search.hits, MacResultSort.best, true);

  List<TreeRow> _listed(BrowserState s, {required bool folds}) {
    final order = (s.sortKey, s.ascending, s.orderedFolderSizes);
    List<RcloneFile> sorted(String parent, List<RcloneFile> files) {
      if (files.isEmpty) return files;
      if (_sorted[files] case (final by, final rows) when by == order) {
        return rows;
      }
      final rows = fileOrder(
        files,
        key: s.sortKey,
        ascending: s.ascending,
        folderBytes: (file) => s.folderBytesAt(parent, file),
      );
      _sorted[files] = (order, rows);
      return rows;
    }

    return flattenTree(
      rootPath: s.path,
      rootEntries: sorted(s.path, s.shownIn(s.path, s.entries)),
      tree: !folds
          ? TreeState.empty
          : s.tree.copyWith(
              children: {
                for (final MapEntry(:key, :value) in s.tree.children.entries)
                  if (s.tree.expanded.contains(key))
                    key: sorted(key, s.shownIn(key, value)),
              },
            ),
      filter: s.filter,
    );
  }

  static List<TreeRow> _found(
    List<SearchHit> hits,
    MacResultSort sort,
    bool ascending,
  ) {
    TreeRow row(SearchHit h) =>
        TreeRow.entry(entry: h.entry, parentPath: h.parentPath, depth: 0);
    if (sort == MacResultSort.best) return [for (final h in hits) row(h)];
    final keyed = [
      for (final (i, h) in hits.indexed)
        (
          i: i,
          hit: h,
          name: NameKey(h.entry.name),
          text: switch (sort) {
            MacResultSort.where => NameKey(h.relParent),
            MacResultSort.kind => NameKey(macKind(h.entry)),
            _ => null,
          },
        ),
    ];
    keyed.sort((a, b) {
      int turned(int by) => ascending ? by : -by;
      final (x, y) = (a.hit.entry, b.hit.entry);
      var by = 0;
      if (sort == MacResultSort.size) {
        final (p, q) = (x.isDir ? -1 : x.size, y.isDir ? -1 : y.size);
        if ((p < 0) != (q < 0)) return p < 0 ? 1 : -1;
        by = turned(p.compareTo(q));
      } else if (a.text case final text?) {
        by = turned(text.compareTo(b.text!));
      } else {
        by = turned(a.name.compareTo(b.name));
      }
      if (by == 0) by = a.name.compareTo(b.name);
      return by != 0 ? by : a.i.compareTo(b.i);
    });
    return [for (final k in keyed) row(k.hit)];
  }

  /// A name for every one of [rows]: the path of an entry, made unique where a
  /// remote has several with one name.
  static Map<String, int> idsOf(List<TreeRow> rows) {
    final at = <String, int>{};
    for (var i = 0; i < rows.length; i++) {
      // No path holds this character.
      final first = rows[i].isEntry ? rows[i].path : '\u0000${rows[i].key}';
      var id = first;
      for (var n = 2; at.containsKey(id); n++) {
        id = '$first\u0000$n';
      }
      at[id] = i;
    }
    return at;
  }
}

/// How one item is drawn now, and what a screen reader can do with it. The
/// mouse is seen to by the view as a whole.
@immutable
class MacItem {
  const MacItem({
    required this.row,
    required this.remote,
    required this.name,
    this.where,
    this.selected = false,
    this.selectedAbove = false,
    this.selectedBelow = false,
    this.ringed = false,
    this.dropTarget = false,
    this.faded = false,
    this.onKeyboard = false,
    this.open,
    this.busy = false,
    this.failed = false,
    this.editor,
    required this.onSelect,
    required this.onOpen,
    this.onMenu,
    this.onFold,
  });

  final TreeRow row;
  final Remote remote;

  /// Its name, or the new one while that is on its way to the remote.
  final String name;

  /// Where it was found, for a search.
  final String? where;
  final bool selected;

  /// The rows beside it are selected too, so the two make one shape.
  final bool selectedAbove;
  final bool selectedBelow;

  /// A menu is open for it although it is not selected.
  final bool ringed;
  final bool dropTarget;

  /// It was cut.
  final bool faded;

  /// The keyboard is on it.
  final bool onKeyboard;

  /// Folded out, in a list that folds; null for a file.
  final bool? open;

  /// Being listed, or the listing failed.
  final bool busy;
  final bool failed;

  /// In the place of the name while that is edited.
  final Widget? editor;
  final VoidCallback onSelect;
  final VoidCallback onOpen;

  /// Opens its menu at a point of the screen, for who cannot hold it.
  final ValueChanged<Offset>? onMenu;
  final VoidCallback? onFold;

  RcloneFile get file => row.file;
}

/// What a screen reader is told of [item], around the way a view draws it.
class MacItemSemantics extends StatelessWidget {
  const MacItemSemantics({super.key, required this.item, required this.child});
  final MacItem item;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final f = item.file;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      selected: item.selected,
      focusable: true,
      focused: item.onKeyboard,
      expanded: item.open,
      label: [
        displayName(item.name),
        macKind(f),
        if (!f.isDir && f.size >= 0) macSize(f),
        ?item.where == null ? null : displayName(item.where!),
        if (item.busy) 'loading',
      ].join(', '),
      onTap: item.onSelect,
      onLongPress: item.onMenu == null
          ? null
          : () {
              final box = context.findRenderObject()! as RenderBox;
              item.onMenu!(box.localToGlobal(box.size.center(Offset.zero)));
            },
      customSemanticsActions: {
        const CustomSemanticsAction(label: 'Open'): item.onOpen,
        CustomSemanticsAction(
          label: item.open ?? false ? 'Fold in' : 'Fold out',
        ): ?item.onFold,
      },
      // The box to type in speaks for itself.
      child: item.editor == null ? ExcludeSemantics(child: child) : child,
    );
  }
}

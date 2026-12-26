/// How the Explorer layout shows a folder: which of its views, in what order,
/// and how wide the columns are.
///
/// A pane has one view mode and one sort, and the classic layout remembers those
/// per remote (`view_memory.dart`). This layout has more views and remembers its
/// own choice, so what the classic layout saved is put back whenever this one
/// changes the pane.
library;

import 'dart:async';
import 'dart:convert';

import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../rclone/models/remote.dart';
import '../ui/column_header.dart' show SortKey;
import 'browser_controller.dart';
import 'device_words.dart';
import 'file_type_label.dart';
import 'name_order.dart';
import 'view_memory.dart';

/// The views, in the order Ctrl and the wheel step through them. Each one runs
/// on a view mode of the pane, which decides what the pane's selection means.
///
/// Stored by [name], so renaming a value loses the choice saved under it.
enum ExplorerView {
  extraLarge('Extra large icons', ViewMode.grid, 168),
  large('Large icons', ViewMode.grid, 128),
  medium('Medium icons', ViewMode.grid, 96),
  small('Small icons', ViewMode.grid, 80),
  list('List', ViewMode.list),
  details('Details', ViewMode.list),
  tiles('Tiles', ViewMode.list),
  content('Content', ViewMode.list),
  gallery('Media gallery', ViewMode.media),
  tree('Tree', ViewMode.tree);

  const ExplorerView(this.label, this.mode, [this.gridSize]);

  final String label;
  final ViewMode mode;

  /// The pane's tile width that means this view, for the icon views.
  final double? gridSize;

  /// Whether the Explorer file area draws it itself. The gallery and the tree
  /// are the same widgets in every layout.
  bool get isFlat => this != gallery && this != tree;

  /// Whether rows can have the headings of groups between them: the views with
  /// one row under the other.
  bool get canGroup => this == details || this == content;

  /// The view that matches what the pane itself is set to.
  static ExplorerView of(BrowserState s) => switch (s.viewMode) {
    ViewMode.tree || ViewMode.columns => tree,
    ViewMode.media => gallery,
    ViewMode.list => details,
    ViewMode.grid ||
    ViewMode.gallery => [extraLarge, large, medium, small].reduce(
      (a, b) =>
          (a.gridSize! - s.gridSize).abs() <= (b.gridSize! - s.gridSize).abs()
          ? a
          : b,
    ),
  };

  /// The next larger (-1) or smaller (1) view, or null at the end.
  ExplorerView? step(int by) {
    final to = index + by;
    return isFlat && to >= 0 && values[to].isFlat ? values[to] : null;
  }
}

/// What the rows are put together by, in the views that can.
enum ExplorerGroupBy {
  none('(None)'),
  name('Name'),
  modified('Date modified'),
  type('Type'),
  size('Size');

  const ExplorerGroupBy(this.label);
  final String label;
}

/// What is remembered for one remote.
@immutable
class ExplorerPref {
  const ExplorerPref({
    required this.view,
    required this.sortKey,
    required this.ascending,
    this.byType,
    this.groupBy = ExplorerGroupBy.none,
  });

  final ExplorerView view;
  final SortKey sortKey;
  final bool ascending;

  /// Sorted by type, up (true) or down (false), which the pane itself cannot
  /// do. Null when the pane's own [sortKey] counts.
  final bool? byType;
  final ExplorerGroupBy groupBy;

  ExplorerPref withView(ExplorerView to) => ExplorerPref(
    view: to,
    sortKey: sortKey,
    ascending: ascending,
    byType: byType,
    groupBy: groupBy,
  );

  ExplorerPref withGroupBy(ExplorerGroupBy to) => ExplorerPref(
    view: view,
    sortKey: sortKey,
    ascending: ascending,
    byType: byType,
    groupBy: to,
  );

  Map<String, dynamic> toJson() => {
    'view': view.name,
    'sortKey': sortKey.name,
    'ascending': ascending,
    'byType': ?byType,
    if (groupBy != ExplorerGroupBy.none) 'groupBy': groupBy.name,
  };

  static ExplorerPref fromJson(Map<String, dynamic> j) => ExplorerPref(
    view: ExplorerView.values.asNameMap()[j['view']] ?? ExplorerView.details,
    sortKey: SortKey.values.asNameMap()[j['sortKey']] ?? SortKey.name,
    ascending: j['ascending'] as bool? ?? true,
    byType: j['byType'] as bool?,
    groupBy:
        ExplorerGroupBy.values.asNameMap()[j['groupBy']] ??
        ExplorerGroupBy.none,
  );

  @override
  bool operator ==(Object other) =>
      other is ExplorerPref &&
      other.view == view &&
      other.sortKey == sortKey &&
      other.ascending == ascending &&
      other.byType == byType &&
      other.groupBy == groupBy;

  @override
  int get hashCode => Object.hash(view, sortKey, ascending, byType, groupBy);
}

/// The remembered choice per remote, by its name.
final explorerViewProvider =
    NotifierProvider<ExplorerViews, Map<String, ExplorerPref>>(
      ExplorerViews.new,
    );

class ExplorerViews extends Notifier<Map<String, ExplorerPref>> {
  static const _key = 'explorer_view_v1';

  /// This class is changing a pane, so [follow] has nothing to learn from it.
  bool _fitting = false;

  /// What the classic layout had saved, until it is put back.
  final _classic = <String, ViewPref>{};

  @override
  Map<String, ExplorerPref> build() {
    unawaited(_load());
    return const {};
  }

  Future<void> _load() async {
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_key);
      if (raw == null) return;
      final saved = jsonDecode(raw) as Map<String, dynamic>;
      state = {
        for (final e in saved.entries)
          shownViewKey(e.key): ExplorerPref.fromJson(
            e.value as Map<String, dynamic>,
          ),
        ...state,
      };
    } catch (_) {
      // An unreadable value is the same as none.
    }
  }

  void _save(String remote, ExplorerPref pref) {
    if (state[remote] == pref) return;
    state = {...state, remote: pref};
    unawaited(_persist());
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _key,
        jsonEncode({
          for (final e in state.entries)
            if (!isTemporaryFs(e.key)) storedViewKey(e.key): e.value.toJson(),
        }),
      );
    } catch (_) {
      // Best effort: the choice still holds for this session.
    }
  }

  ExplorerPref _prefFor(BrowserState s) =>
      state[s.remote!.name] ??
      ExplorerPref(
        view: ExplorerView.of(s),
        sortKey: s.sortKey,
        ascending: s.ascending,
      );

  /// The view to draw [s] in. A pane in the tree or gallery mode is always drawn
  /// that way, because its selection means something else there.
  ExplorerView viewOf(BrowserState s) {
    final pane = ExplorerView.of(s);
    final saved = state[s.remote?.name]?.view;
    return !pane.isFlat || saved == null || !saved.isFlat ? pane : saved;
  }

  /// Whether [s] is sorted by type, and which way; see [ExplorerPref.byType].
  bool? byTypeIn(BrowserState s) => state[s.remote?.name]?.byType;

  /// What the rows of [s] are to be grouped by.
  ExplorerGroupBy groupByIn(BrowserState s) =>
      state[s.remote?.name]?.groupBy ?? ExplorerGroupBy.none;

  /// Groups the rows of [pane] and remembers it for the remote.
  void groupBy(int pane, ExplorerGroupBy by) {
    final s = ref.read(paneProvider(pane));
    if (s.remote == null) return;
    _save(s.remote!.name, _prefFor(s).withGroupBy(by));
  }

  /// Shows [pane] in [view] and remembers it for the remote. Menus and buttons
  /// of this layout use this rather than the pane's own `setViewMode`.
  void choose(int pane, ExplorerView view) {
    final s = ref.read(paneProvider(pane));
    if (s.remote == null) return;
    _save(s.remote!.name, _prefFor(s).withView(view));
    fit(pane);
  }

  /// A click on a column title, or a choice in the menu: null is Type. The
  /// column already sorted by turns round. Another one starts with the newest
  /// or the largest, or at A.
  void sortBy(int pane, SortKey? key) {
    final s = ref.read(paneProvider(pane));
    if (s.remote == null) return;
    final pref = _prefFor(s);
    final byType = pref.byType;
    _save(
      s.remote!.name,
      ExplorerPref(
        view: pref.view,
        sortKey: key ?? s.sortKey,
        ascending: key == null
            ? s.ascending
            : byType != null || key != s.sortKey
            ? key == SortKey.name
            : !s.ascending,
        byType: key == null ? !(byType ?? false) : null,
        groupBy: pref.groupBy,
      ),
    );
    fit(pane);
  }

  /// Sets [pane] to what is remembered for its remote.
  void fit(int pane) {
    final s = ref.read(paneProvider(pane));
    final pref = state[s.remote?.name];
    if (pref == null || s.activeIsConsole) return;
    _put(
      pane,
      s,
      mode: pref.view.mode,
      gridSize: pref.view.gridSize ?? s.gridSize,
      sortKey: pref.sortKey,
      ascending: pref.ascending,
    );
  }

  /// Sets [pane] back to what the classic layout remembers for its remote, for
  /// when that layout takes over.
  void restoreClassic(int pane) {
    final s = ref.read(paneProvider(pane));
    final saved = s.remote == null
        ? null
        : _classic[s.remote!.name] ??
              ref.read(viewMemoryProvider)[s.remote!.name];
    if (saved == null) return;
    _put(
      pane,
      s,
      mode: ViewMode.values.asNameMap()[saved.viewMode] ?? s.viewMode,
      gridSize: saved.gridSize,
      sortKey: SortKey.values.asNameMap()[saved.sortKey] ?? s.sortKey,
      ascending: saved.ascending,
    );
  }

  void _put(
    int pane,
    BrowserState s, {
    required ViewMode mode,
    required double gridSize,
    required SortKey sortKey,
    required bool ascending,
  }) {
    final turn = s.sortKey == sortKey && s.ascending != ascending;
    final sort = turn || s.sortKey != sortKey;
    if (s.viewMode == mode && s.gridSize == gridSize && !sort) return;
    _keepClassic(s);
    final ctrl = ref.read(paneProvider(pane).notifier);
    _fitting = true;
    try {
      if (s.viewMode != mode) ctrl.setViewMode(mode);
      if (s.gridSize != gridSize) ctrl.setGridSize(gridSize);
      if (sort) ctrl.setSort(sortKey);
      // Another column always starts ascending.
      if (sort && !turn && !ascending) ctrl.setSort(sortKey);
    } finally {
      _fitting = false;
    }
  }

  /// [pane] went from [was] to [now]. Call it from a listener on the pane while
  /// this layout is on screen. A view or sort picked through the pane itself, by
  /// a command shared with the other layouts, becomes the choice here; another
  /// tab or remote gets the choice it had.
  void follow(
    int pane,
    BrowserState? was,
    BrowserState now, {
    required bool sameTab,
  }) {
    final remote = now.remote;
    if (_fitting || remote == null || now.activeIsConsole) return;
    final viewChanged =
        was != null &&
        (was.viewMode != now.viewMode || was.gridSize != now.gridSize);
    final sortChanged =
        was != null &&
        (was.sortKey != now.sortKey || was.ascending != now.ascending);
    if (was == null ||
        !sameTab ||
        was.remote != remote ||
        _reopened(was, now)) {
      // Not from inside the pane's own notification.
      return scheduleMicrotask(() => fit(pane));
    }
    if (!viewChanged && !sortChanged) return;
    _keepClassic(was);
    final pref = state[remote.name];
    _save(
      remote.name,
      ExplorerPref(
        view: viewChanged || pref == null ? ExplorerView.of(now) : pref.view,
        sortKey: now.sortKey,
        ascending: now.ascending,
        byType: sortChanged ? null : pref?.byType,
        groupBy: pref?.groupBy ?? ExplorerGroupBy.none,
      ),
    );
  }

  /// Whether the remote was opened again, which sets the pane to what the
  /// classic layout remembers.
  bool _reopened(BrowserState was, BrowserState now) {
    if (!now.loading || now.entries.isNotEmpty) return false;
    if (!was.loading) return true;
    final saved = ref.read(viewMemoryProvider)[now.remote!.name];
    return saved != null &&
        saved.viewMode == now.viewMode.name &&
        saved.gridSize == now.gridSize &&
        saved.sortKey == now.sortKey.name &&
        saved.ascending == now.ascending;
  }

  /// The pane is about to save its view as the classic layout's; put back what
  /// that was. [before] is the pane while it still showed it.
  void _keepClassic(BrowserState before) {
    final name = before.remote!.name;
    if (_classic.containsKey(name)) return;
    final memory = ref.read(viewMemoryProvider.notifier);
    _classic[name] =
        ref.read(viewMemoryProvider)[name] ??
        ViewPref(
          viewMode: before.viewMode.name,
          sortKey: before.sortKey.name,
          ascending: before.ascending,
          gridSize: before.gridSize,
        );
    scheduleMicrotask(() => memory.remember(name, _classic.remove(name)!));
  }
}

/// [files] in the order this layout shows them: folders first, then by [key] or
/// by type, and names the way people count. Entries without a date go last
/// whichever way it runs. By size, folders go by name: what a disk says of the
/// size of a folder is not of what is in it, and is not shown.
///
/// For a layout with another order: without [foldersFirst] folders stand between
/// the files, with [unknownLast] a size that is not known goes last whichever
/// way it runs, as a date does, and what [isLast] says goes behind all others.
List<RcloneFile> explorerOrder(
  List<RcloneFile> files, {
  required SortKey key,
  required bool ascending,
  bool? byType,
  bool foldersFirst = true,
  bool unknownLast = false,
  bool Function(RcloneFile file)? isLast,
  int? Function(RcloneFile)? folderBytes,
}) {
  final types = byType != null || key == SortKey.type;
  final rows = [
    for (final f in files)
      (
        file: f,
        name: NameKey(f.name),
        type: types ? NameKey(fileTypeLabel(f)) : null,
        last: isLast?.call(f) ?? false,
        bytes: f.isDir
            ? folderBytes?.call(f)
            : f.size >= 0
            ? f.size
            : null,
      ),
  ];
  final up = byType ?? ascending;
  int order(int by) => up ? by : -by;
  final at = List<int>.generate(rows.length, (i) => i)
    ..sort((i, j) {
      final a = rows[i];
      final b = rows[j];
      if (a.last != b.last) return a.last ? 1 : -1;
      final kinds = a.file.isDir == b.file.isDir ? 0 : (a.file.isDir ? -1 : 1);
      if (foldersFirst && kinds != 0) return kinds;
      var by = 0;
      if (types) {
        by = order(a.type!.compareTo(b.type!));
      } else if (key == SortKey.size) {
        final aSize = a.bytes;
        final bSize = b.bytes;
        if (unknownLast || folderBytes != null) {
          if ((aSize == null) != (bSize == null)) return aSize == null ? 1 : -1;
          if (aSize != null) by = order(aSize.compareTo(bSize!));
        } else if (!(a.file.isDir && b.file.isDir)) {
          by = order(a.file.size.compareTo(b.file.size));
        }
      } else if (key == SortKey.modified) {
        final (x, y) = (a.file.modTime, b.file.modTime);
        if ((x == null) != (y == null)) return x == null ? 1 : -1;
        if (x != null) by = order(x.compareTo(y!));
      } else {
        by = order(a.name.compareTo(b.name));
      }
      if (by == 0) by = a.name.compareTo(b.name);
      // Some remotes allow a file and a folder with one name.
      if (by == 0) by = kinds;
      return by != 0 ? by : i.compareTo(j);
    });
  return [for (final i in at) rows[i].file];
}

/// Something the rest of the window wants of the files of one pane.
enum ExplorerFileAsk {
  /// Take the keyboard.
  focus,

  /// Take the keyboard, on the first row unless something is selected.
  focusFirst,

  /// Edit the name of the selected entry in place.
  rename,
}

/// The last [ExplorerFileAsk] for a pane; the count makes each one new.
final explorerFileAskProvider =
    StateProvider.family<(ExplorerFileAsk, int)?, int>((ref, pane) => null);

void askExplorerFiles(WidgetRef ref, int pane, ExplorerFileAsk what) => ref
    .read(explorerFileAskProvider(pane).notifier)
    .update((last) => (what, (last?.$2 ?? 0) + 1));

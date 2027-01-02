part of 'browser_controller.dart';

/// The column view of a pane. [ColumnView] decides everything: what is selected,
/// which folder is open, what is listed. [BrowserState] is a copy of it, made in
/// one place, [_columnsChanged], after every change. So commands, the path bar
/// and the tabs read the same as in any other view.
extension PaneColumns on BrowserController {
  /// The columns of the tab in front, or null in any other view.
  ColumnView? get columnView => _inColumns(_s) ? _columnsOf(_s) : null;

  /// A click on the row [path]. A folder it opens is a step for Back; one the
  /// arrow keys pass is not.
  void clickInColumns(String path, {bool toggle = false, bool extend = false}) {
    final view = columnView;
    if (view == null) return;
    view.click(path, toggle: toggle, extend: extend);
    if (view.state.openFolder == path) _stepTo(path);
  }

  /// Right: into the folder that is selected.
  void enterColumn() {
    final view = columnView;
    if (view == null) return;
    final into = view.state.openFolder;
    final from = view.state.selection;
    view.enter();
    if (view.state.entering == into || view.state.selection != from) {
      _stepTo(into);
    }
  }

  /// [from] in the tab [tab] is called [to] now. Columns below it stay open.
  Future<void> entryRenamed(String from, String to, {Object? tab}) async {
    final ses = tab is _Session ? tab : _s;
    if (!_isOpen(ses)) return;
    if (!_inColumns(ses)) return reloadFolders([parentOf(from)], tab: ses);
    _noteChange(ses);
    _columnsOf(ses).renamed(from, to);
    await _settled(ses);
  }

  /// Show [folder] as the last column. As a row of an open column it is also
  /// selected, unless [select] is false: then what is selected stays, as far as
  /// it is before the last column. No step for Back.
  Future<void> openColumn(String folder, {bool select = true}) async {
    final view = columnView;
    if (view == null || !isUnder(folder, view.state.first)) return;
    final row = view.state.listings[parentOf(folder)]?.rowOf(folder);
    if (select &&
        row != null &&
        view.state.folders.contains(parentOf(folder))) {
      view.click(folder, relist: false);
    } else {
      view.showColumn(folder);
    }
    await _settled(_s, folder);
  }

  /// Make [folder] the last column: those to the right of it go away, with what
  /// is selected in it and in them.
  void closeColumnsAfter(String folder) {
    final view = columnView;
    if (view != null && view.state.folders.contains(folder)) {
      view.showColumn(folder);
    }
  }

  // ── inside ─────────────────────────────────────────────────────────────────

  bool _inColumns(_Session ses) =>
      ses.state.viewMode == ViewMode.columns &&
      ses.state.remote != null &&
      ses.state.remote != startupCloudFolder;

  /// Made when it is first needed: a tab behind lists nothing.
  ColumnView _columnsOf(_Session ses) =>
      ses.columns ?? _startColumns(ses, at: ses.state.openFolder);

  /// The columns from the folder of [ses] on, with [at] as the last one.
  ColumnView _startColumns(
    _Session ses, {
    required String at,
    Set<String>? selected,
    List<ColumnListing> known = const [],
  }) {
    ses.dropColumns();
    final view = ses.columns = ColumnView(
      ref.read(columnListerProvider),
      remote: ses.state.remote!,
      first: ses.state.path,
      known: known,
      inFront: identical(ses, (ses.pane ?? this)._s),
      order: _orderOf(ses),
      shows: _showsOf(ses),
      onFlagged: (folder, names) => ses.state = ses.state.copyWith(
        hidden: ses.state.hidden.withFlags({folder: names}),
      ),
      onChanged: (now) => _columnsChanged(ses, now),
    );
    ses.askedAt = ref.read(_changesProvider);
    if (selected == null) {
      view.openAt(at);
    } else {
      view.start(
        at,
        EntrySelection(
          selected: selected,
          anchor: selected.firstOrNull,
          focus: selected.firstOrNull,
        ),
      );
    }
    return view;
  }

  /// The order a tab is sorted in, whichever that is when it is asked.
  static FileSorter _orderOf(_Session ses) =>
      (files) => fileOrder(
        files,
        key: ses.state.sortKey,
        ascending: ses.state.ascending,
        folderBytes: (file) => ses.state.orderedFolderSizes[file.path],
      );

  /// The one place where the pane learns what its columns are.
  void _columnsChanged(_Session ses, ColumnState now) {
    if (ses.filterIn case final folder? when !now.folders.contains(folder)) {
      // The filter was for a column that is gone.
      ses.state = ses.state.copyWith(filter: '');
      return _filterColumns(ses);
    }
    final first = now.listings[now.first];
    final others = now.folders.skip(1);
    ses.state = ses.state.copyWith(
      path: now.first,
      entries: first?.files ?? const [],
      loading: now.loading.contains(now.first),
      error: first?.error,
      clearError: first?.error == null,
      hiddenUndecryptable: first?.hiddenNames ?? 0,
      columns: now,
      tree: TreeState(
        children: {for (final f in others) f: ?now.listings[f]?.files},
        expanded: others.toSet(),
        loading: {...now.loading}..remove(now.first),
        errors: {for (final f in others) f: ?now.listings[f]?.error},
        selected: now.selection.selected,
        cursor: now.selection.focus,
      ),
    );
    if (now.loading.isEmpty && ses.state.error == null) {
      ses.listedAt = ses.askedAt;
    }
    ses.finishWaits();
    _changed(ses);
  }

  /// Completes when [folder], or every folder when null, is not being listed any
  /// more: it is there, it failed, or nobody wants it.
  Future<void> _settled(_Session ses, [String? folder]) {
    if (!ses.isWaitingFor(folder)) return Future.value();
    final done = Completer<void>();
    ses.waits.add((folder, done));
    return done.future;
  }

  /// Something in the remote of [ses] was changed, or may have been.
  void _noteChange(_Session ses) =>
      ses.askedAt = ++ref.read(_changesProvider.notifier).state;

  /// Go to [path] in the remote of the tab in front. In columns that are open it
  /// goes there; anywhere else the columns start at [first], or without one at
  /// the top of the remote, so that all folders on the way are seen.
  Future<void> _goInColumns(String path, {bool record = true, String? first}) {
    final ses = _s;
    final view = _columnsOf(ses);
    final now = view.state;
    final parent = parentOf(path);
    final near =
        now.folders.contains(path) ||
        now.folders.contains(parent) &&
            (now.listings[parent]?.hasFolder(path) ?? false);
    final from = first ?? (near ? now.first : '');
    if (record) _stepTo(path, first: from);
    ses
      ..dropLoads()
      ..cancelScan();
    ses.state = ses.state.copyWith(filter: '', search: const PaneSearch());
    _filterColumns(ses);
    view.openAt(path, first: from);
    return _settled(ses, path);
  }

  void _stepTo(String folder, {String? first}) {
    final from = first ?? _s.state.path;
    final PanePlace(:path, first: was) = _s.history[_s.idx];
    if (path == folder && (was ?? path) == from) return;
    _s.addStep(PanePlace(_s.state.remote, folder, first: from));
  }

  /// The folder around the active column, or false when there is none.
  bool _upInColumns() {
    final view = columnView!;
    if (view.state.activeFolder.isEmpty) return false;
    final was = view.state.openFolder;
    view.up();
    if (view.state.openFolder != was) _stepTo(view.state.openFolder);
    return true;
  }

  Future<void> _reloadColumns(_Session ses, Iterable<String> folders) {
    _noteChange(ses);
    _columnsOf(ses).reload(folders);
    return _settled(ses);
  }

  /// Select [path] by itself, in its column.
  void _selectInColumns(String path) {
    final view = columnView!;
    final folder = parentOf(path);
    if (view.state.folders.contains(folder) &&
        view.state.listings[folder]?.rowOf(path) != null) {
      view.click(path, relist: false);
    } else {
      view.openAt(folder, select: path);
    }
  }

  Future<int> _showInColumns(String folder, String name) async {
    final ses = _s;
    final going = navigateTo(folder);
    final moves = ses.moves;
    await going;
    if (!identical(ses, _s) ||
        ses.moves != moves ||
        !_inColumns(ses) ||
        ses.state.search.inSubfolders ||
        ses.state.hasSelection) {
      return -1;
    }
    final view = _columnsOf(ses);
    final path = joinPath(folder, name);
    final row = view.state.openFolder == folder
        ? view.state.listings[folder]?.rowOf(path)
        : null;
    if (row != null) view.click(path);
    return row ?? -1;
  }

  /// The filter of the pane, for the column that was the last one when it was
  /// typed. While results from subfolders are shown the text is about those.
  void _filterColumns(_Session ses) {
    final view = ses.columns;
    if (view == null) return;
    final text = ses.state.search.inSubfolders ? '' : ses.state.filter;
    if (text.trim().isEmpty) {
      if (ses.filterIn == null) return;
      ses.filterIn = null;
      return view.setShown(_showsOf(ses));
    }
    ses.filterIn ??= ses.state.openFolder;
    view.setShown(_showsOf(ses));
  }

  /// Which files the columns of [ses] show: not the hidden ones that are left
  /// out, and in the column with a filter only what matches.
  static bool Function(String folder, RcloneFile file) _showsOf(_Session ses) {
    final folder = ses.filterIn;
    final text = ses.state.filter;
    return (at, f) {
      final BrowserState(:hidden, :remote) = ses.state;
      return !hidden.leavesOut(remote, at, f.name) &&
          (at != folder || matchesName(f.name, text));
    };
  }

  /// What is hidden changed, or what is done with it.
  void _hiddenChanged(_Session ses) => ses.columns?.setShown(_showsOf(ses));

  /// [ses] is set to columns: they start at its folder, with what is selected.
  void _enterColumns(_Session ses, BrowserState was) {
    if (was.remote == null || ses.waiting) return;
    final fromTree = was.viewMode == ViewMode.tree;
    var selected = fromTree
        ? was.tree.selected
        : {for (final n in was.selected) joinPath(was.path, n)};
    var at = selected.isEmpty ? was.path : parentOf(selected.first);
    // One column has them all, or there is no telling which are meant.
    if (selected.any((p) => parentOf(p) != at)) {
      (selected, at) = (const {}, was.path);
    }
    ses
      ..dropLoads()
      ..treeGen.clear();
    final order = _orderOf(ses);
    final view = _startColumns(
      ses,
      at: at,
      selected: selected,
      known: [
        // A partial listing is not a column's whole folder: let the columns
        // ask for the complete listing themselves.
        if ((was.entries.isNotEmpty || !was.loading) &&
            !was.isBigFolderIncomplete)
          ColumnListing(
            folder: was.path,
            files: was.entries.isEmpty && was.error != null
                ? null
                : order(was.entries),
            error: was.error,
            hiddenNames: was.hiddenUndecryptable,
            current: !was.loading,
          ),
        if (fromTree)
          for (final MapEntry(key: folder, value: files)
              in was.tree.children.entries)
            if (folder != was.path && isUnder(folder, was.path))
              ColumnListing(folder: folder, files: order(files)),
      ],
    );
    // What was on its way was for the other view.
    if (was.loading) view.reload([was.path]);
    _filterColumns(ses);
  }

  /// The other views show one folder: the one the selection is in, or the last
  /// column when nothing is selected. What is known of it is taken along, so
  /// usually nothing is asked of the remote. True when it has to be.
  bool _leaveColumns(_Session ses) {
    final s = ses.state;
    final now = ses.columns?.state;
    final to = s.selectionFolder;
    final listing = now?.listings[to];
    ses
      ..dropLoads()
      ..dropColumns();
    if (ses.history[ses.idx].path != to) ses.addStep(PanePlace(s.remote, to));
    final ask =
        s.remote != null &&
        !ses.waiting &&
        (now == null ||
            now.loading.contains(to) ||
            listing?.files == null && listing?.error == null);
    ses.state = s.copyWith(
      path: to,
      // In the order those views are given their files in.
      entries: [...?listing?.files]
        ..sort((a, b) => compareRcloneFiles(a, b, s.sortKey, s.ascending)),
      loading: ask,
      error: listing?.error,
      clearError: listing?.error == null,
      hiddenUndecryptable: listing?.hiddenNames ?? 0,
      filter: s.search.inSubfolders ? null : '',
      tree: TreeState(
        selected: s.tree.selected,
        cursor: s.tree.selected.firstOrNull,
      ),
    );
    return ask;
  }
}

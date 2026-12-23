part of 'mac_file_area.dart';

/// Following the pane: its listing, its selection, a search, and the keyboard.
extension _Following on _MacFileAreaState {
  void _paneChanged(BrowserState? was, BrowserState now) {
    if (_selecting) return;
    if (was != null) _followSearch(was, now);
    if (_place != _placeOf(now)) return _arrive(now);
    _rowsChanged(now);
    _selectionChanged(was, now);
  }

  /// The other side of a split was listed again. When it shows this folder too
  /// and found something else in it, this side follows: a file that was deleted
  /// or renamed over there must not stay here to be acted on.
  void _otherChanged(BrowserState? was, BrowserState now) {
    if (!(was?.loading ?? false) || now.loading || now.error != null) return;
    if (ref.read(activePaneProvider) == _pane) return;
    final s = _state;
    if (s.remote?.fs != now.remote?.fs || s.path != now.path) return;
    Set<Object> rows(BrowserState s) => {
      for (final f in s.entries) (f.name, f.isDir, f.size, f.modTime),
    };
    if (setEquals(rows(s), rows(now))) return;
    _afterFrame(() => unawaited(_ctrl.catchUp(always: true)));
  }

  /// Another folder, tab or view is on screen.
  void _arrive(BrowserState now) {
    final from = _place;
    final to = _place = _placeOf(now);
    final sameFolder = (from.$1, from.$2, from.$3) == (to.$1, to.$2, to.$3);
    final focused = _focus;
    if (_offsets.length > 200) _offsets.clear();
    _press = null;
    _renaming = _typed = null;
    _ringed = null;
    _hold?.cancel();
    _forgetClick();
    _typing.reset();
    _endBox();
    _anchor = _focus = null;
    _byKey = false;
    _scroll.start = _offsets[to] ?? (sameFolder ? 0 : _ctrl.place.scroll);
    if (sameFolder) {
      _wasOn = focused == null ? null : leafOf(focused);
    } else {
      _added = null;
      _wasOn = _ctrl.place.focused;
      // A tab that was in the background may show what is no longer there.
      _afterFrame(() => unawaited(_ctrl.catchUp()));
    }
    _readRows(now);
    // What was found is another list, and starts at its top.
    if (to.$4 == MacView.results) _wasOn = null;
    if (to.$4 != MacView.results && sameFolder && _at.containsKey(focused)) {
      _focus = _anchor = focused;
    }
    _landed();
    if (sameFolder) {
      final first = _rows.indexWhere((r) => _isSelected(now, r));
      if (first >= 0) _focus = _anchor = _ids[first];
      _afterFrame(_revealFocused);
    }
    _afterFrame(_takeFocus);
  }

  void _rowsChanged(BrowserState now) {
    final before = _entries;
    _readRows(now);
    if (identical(before, _entries)) return;
    final moved = EntrySelection(
      anchor: _anchor,
      focus: _focus,
    ).retain(_entries, previous: before);
    _anchor = moved.anchor;
    _focus = moved.focus;
    if (_box != null) _boxFrom = _boxFrom.retain(_entries);
    if (_renaming != null && !_at.containsKey(_renaming)) {
      _renaming = _typed = null;
    }
    _landed();
  }

  /// Rows came in: the keyboard goes where the user left off. That alone
  /// selects nothing.
  void _landed() {
    if (_entries.isEmpty) return;
    if (_wasOn case final name?) {
      final id = joinPath(_place.$3, name);
      if (_focus == null && _at.containsKey(id)) {
        _focus = id;
        if (!_offsets.containsKey(_place)) _afterFrame(_revealFocused);
      }
    }
    _wasOn = null;
    _selectAdded();
  }

  /// Something the user did is done, or on its way, in some folder.
  void _outcome(FolderOutcome? o) {
    if (o == null || o.added.isEmpty || _renaming != null) return;
    if (_view == null || _view == MacView.results) return;
    if (o.fs != _place.$2 || o.path != _place.$3 && !_folds) return;
    // Delete must not take the originals of a copy.
    if (_state.hasSelection) _ctrl.clearSelection();
    _added = (_place, {for (final n in o.added) joinPath(o.path, n)});
    _selectAdded();
  }

  /// Selects what has come in of [_added], unless something was picked since.
  void _selectAdded() {
    if (_added == null) return;
    scheduleMicrotask(() {
      final added = _added;
      if (!mounted || added == null || _renaming != null) return;
      if (added.$1 != _place) return _added = null;
      final there = [
        for (final id in _entries)
          if (added.$2.contains(_rows[_at[id]!].path)) id,
      ];
      if (there.isEmpty) return;
      // Something selected is Select mode there, which nobody asked for.
      if (_fingers) {
        _added = null;
        return _afterFrame(() => _reveal(_at[there.first] ?? -1));
      }
      final first = !_state.hasSelection;
      _byKey = false;
      _select(
        EntrySelection(
          selected: there,
          anchor: there.first,
          focus: there.first,
        ),
      );
      if (first) _afterFrame(_revealFocused);
      if (there.length < added.$2.length) _added = added;
    });
  }

  /// Something else changed the selection: a command, "Show in folder", a filter.
  void _selectionChanged(BrowserState? was, BrowserState now) {
    if (_view == null || was == null) return;
    final Set<String> before;
    final Set<String> after;
    if (_view == MacView.results) {
      before = {?was.search.selectedPath};
      after = {?now.search.selectedPath};
    } else if (now.viewMode.byPath) {
      (before, after) = (was.tree.selected, now.tree.selected);
    } else {
      (before, after) = (was.selected, now.selected);
    }
    if (identical(before, after) || setEquals(before, after)) return;
    _slowClick?.cancel();
    if (after.isEmpty) return;
    // A listing only takes away. The user picked something else.
    if (!before.containsAll(after)) _added = null;
    final focus = _at[_focus];
    if (focus != null && _isSelected(now, _rows[focus])) return;
    final first = _rows.indexWhere((r) => _isSelected(now, r));
    if (first < 0) return;
    _focus = _anchor = _ids[first];
    if (after.length == 1) _afterFrame(_revealFocused);
  }

  void _readRows(BrowserState s) {
    final view = MacView.of(s);
    final rows = view == null
        ? const <TreeRow>[]
        : _source.of(s, view, sort: _resultSort, ascending: _resultsUp);
    if (identical(rows, _rows)) return;
    _rows = rows;
    _at = MacRows.idsOf(rows);
    _ids = _at.keys.toList();
    _entries = [
      for (var i = 0; i < rows.length; i++)
        if (rows[i].isEntry) _ids[i],
    ];
  }

  // ---- A search ----

  static bool _searches(BrowserState s) =>
      s.search.inSubfolders || s.filter.isNotEmpty;

  /// Ending a search brings back what was selected, and where, before the first
  /// one. Going to another folder ends it for good.
  void _followSearch(BrowserState was, BrowserState now) {
    final tab = _ctrl.currentTab;
    if (!identical(tab, _place.$1)) return;
    final same = was.remote == now.remote && was.path == now.path;
    if (!same) {
      _beforeSearch[tab] = null;
      return;
    }
    if (!_searches(was) && _searches(now)) {
      _resultSort = MacResultSort.best;
      _resultsUp = true;
      _beforeSearch[tab] = _BeforeSearch(
        was.remote?.fs,
        was.path,
        was.viewMode.byPath
            ? was.tree.selected
            : {for (final n in was.selected) joinPath(was.path, n)},
        _focus,
        _offset,
      );
      return;
    }
    if (_searches(now)) return;
    final before = _beforeSearch[tab];
    _beforeSearch[tab] = null;
    if (before == null) return;
    // Not from inside the pane's own notification.
    scheduleMicrotask(() {
      if (!mounted || !identical(tab, _ctrl.currentTab)) return;
      final s = _state;
      if (s.remote?.fs != before.fs || s.path != before.path) return;
      if (s.hasSelection || _searches(s)) return;
      if (s.viewMode.byPath) {
        _ctrl.setTreeSelection(before.selected);
      } else {
        _ctrl.setSelection({
          for (final p in before.selected)
            if (parentOf(p) == s.path) leafOf(p),
        });
      }
      if (_at.containsKey(before.focus)) {
        _redraw(() => _focus = _anchor = before.focus);
      }
      _afterFrame(() {
        if (!_scroll.hasClients) return;
        final p = _scroll.position;
        p.jumpTo(before.scroll.clamp(0, p.maxScrollExtent));
      });
    });
  }

  // ---- Focus ----

  /// Focus for the active pane, unless a text box or a dialog is in use.
  void _takeFocus() {
    if (ref.read(activePaneProvider) != _pane || _renaming != null) return;
    if (_state.viewMode == ViewMode.columns && _view == null) return;
    if (textEditingHasFocus() || _state.remote == null) return;
    if (ModalRoute.of(context)?.isCurrent ?? true) _node.requestFocus();
  }

  void _focusChanged() {
    if (_node.hasPrimaryFocus) {
      final active = ref.read(activePaneProvider.notifier);
      if (active.state != _pane) active.state = _pane;
    }
    if (mounted) _redraw();
  }

  void _asked(ExplorerFileAsk? ask) {
    if (_view == null && _state.viewMode == ViewMode.columns) return;
    switch (ask) {
      case null:
        return;
      case ExplorerFileAsk.rename:
        _startRename();
      case ExplorerFileAsk.focus:
        _node.requestFocus();
      case ExplorerFileAsk.focusFirst:
        _node.requestFocus();
        if (_entries.isNotEmpty && _selection.isEmpty) {
          _select(EntrySelection.only(_entries.first));
          _revealFocused();
        }
    }
  }

  // ---- Selection ----

  bool _isSelected(BrowserState s, TreeRow row) =>
      row.isEntry &&
      (s.search.inSubfolders
          ? s.search.isSelectedAs(row.path, row.file.isDir)
          : s.viewMode.byPath
          ? s.isTreeSelected(row.path)
          : s.isSelected(row.file.name));

  EntrySelection get _selection {
    final s = _state;
    return EntrySelection(
      selected: [
        for (var i = 0; i < _rows.length; i++)
          if (_isSelected(s, _rows[i])) _ids[i],
      ],
      anchor: _anchor,
      focus: _focus,
    );
  }

  /// Makes [next] the pane's selection. With [toggled], that row was clicked to
  /// change sides; rows that share its path go with it, because the pane selects
  /// by that.
  void _select(
    EntrySelection next, {
    String? toggled,
    Iterable<String> left = const [],
  }) {
    _slowClick?.cancel();
    _added = null;
    if (_view == MacView.results && next.length > 1) {
      // They are in many folders, so only one at a time.
      final one = next.contains(next.focus ?? '')
          ? next.focus!
          : next.selected.last;
      next = EntrySelection.only(one);
    }
    final paths = {
      for (final id in next.selected)
        if (_at[id] case final i? when _rows[i].isEntry) _rows[i].path,
    };
    if (_at[toggled] case final i? when !next.contains(toggled!)) {
      paths.remove(_rows[i].path);
    }
    _selecting = true;
    try {
      final s = _state;
      if (_view == MacView.results) {
        final i = paths.isEmpty ? null : _at[next.selected.firstOrNull];
        _ctrl.selectSearchHit(
          paths.firstOrNull,
          isDir: i == null ? null : _rows[i].file.isDir,
        );
      } else if (s.viewMode.byPath) {
        if (!setEquals(paths, s.tree.selected)) {
          _ctrl.setTreeSelection(
            paths,
            cursor: _at[next.focus] == null
                ? null
                : _rows[_at[next.focus]!].path,
            toggled: _at[toggled] == null ? null : _rows[_at[toggled]!].path,
            left: [
              for (final id in left)
                if (_at[id] case final i?) _rows[i].path,
            ],
          );
        }
      } else {
        final names = {for (final p in paths) leafOf(p)};
        if (!setEquals(names, s.selected)) _ctrl.setSelection(names);
      }
    } finally {
      _selecting = false;
    }
    _redraw(() {
      _anchor = next.anchor;
      _focus = next.focus;
    });
    if (_view != MacView.results && _focus != null) {
      if (parentOf(_focus!) == _place.$3) {
        _ctrl.rememberPlace(_ctrl.place.visit, focused: leafOf(_focus!));
      }
    }
  }
}

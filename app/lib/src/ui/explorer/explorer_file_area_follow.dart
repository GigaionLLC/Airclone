part of 'explorer_file_area.dart';

/// Following the pane: its listing, its selection and the keyboard focus.
extension _Following on _ExplorerFileAreaState {
  // ---- Following the pane ----

  void _paneChanged(BrowserState? was, BrowserState now) {
    if (_selecting) return;
    if (now.selected.isEmpty) _pickMode = false;
    final sameTab = identical(_place.$1, _ctrl.currentTab);
    _views.follow(_pane, was, now, sameTab: sameTab);
    if (_place != _placeOf(now)) {
      _arrive(now);
    } else {
      _rowsChanged(now);
      _selectionChanged(was, now);
    }
    _checkFolded();
    _hitsCameIn(now.search);
    _watchLoading(now);
  }

  void _hitsCameIn(PaneSearch search) {
    if (!_toFirstHit || search.status == SearchScanStatus.scanning) return;
    _toFirstHit = false;
    // Not when the keyboard has gone somewhere else meanwhile.
    _afterFrame(() {
      final now = _state.search;
      if (!now.inSubfolders || now.hits.isEmpty) return;
      if (now.selectedPath != null || !_node.hasPrimaryFocus) return;
      _moveInResults(ListMove.home);
    });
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

  /// Another folder or tab is on screen.
  void _arrive(BrowserState now) {
    // A tab that was in the background may show what is no longer there.
    _afterFrame(() => unawaited(_ctrl.catchUp()));
    final from = _place;
    final to = _place = _placeOf(now);
    final below = to.$3.isEmpty ? '' : '${to.$3}/';
    _cameFrom =
        from.$1 == to.$1 &&
            from.$2 == to.$2 &&
            from.$3 != to.$3 &&
            from.$3.startsWith(below)
        ? from.$3.substring(below.length).split('/').first
        : null;
    _wasOn = _ctrl.place.focused;
    if (_offsets.length > 200) _offsets.clear();
    _anchor = _focus = null;
    _added = const {};
    _deleted = false;
    _press = null;
    _hover = null;
    _renaming = null;
    _pickMode = now.selected.length > 1;
    _folded = const {};
    _onHeading = null;
    _slow = false;
    _quietTimer?.cancel();
    _quietTimer = null;
    _forgetClick();
    _typing.reset();
    _endBox();
    _readRows(now);
    _startAtRememberedPlace();
    _landed();
    // An address bar lets go of the keyboard just after it opens a folder.
    _afterFrame(() {
      final at = FocusManager.instance.primaryFocus;
      if (_node.hasFocus || at == null || at is FocusScopeNode) _takeFocus();
    });
  }

  void _startAtRememberedPlace() => _scroll.start = switch (_offsets[_place]) {
    (final view, final at) when view == _view => at,
    // Another page was here in between.
    null => _ctrl.place.scroll,
    _ => 0,
  };

  void _rowsChanged(BrowserState now) {
    final before = _ids;
    _readRows(now);
    if (identical(before, _ids)) return;
    final moved = EntrySelection(
      anchor: _anchor,
      focus: _focus,
    ).retain(_ids, previous: before);
    // After a delete the keyboard is on a row that is not selected; show it.
    // Fingers have no use for that.
    if (moved.focus != _focus && moved.focus != null) {
      _ring = _ring || !_touch;
      _afterFrame(_revealFocused);
      if (_deleted) _selectSoon({moved.focus!});
    }
    _deleted = false;
    _anchor = moved.anchor;
    _focus = moved.focus;
    if (_box != null) _boxFrom = _boxFrom.retain(_ids);
    if (_renaming != null && !_at.containsKey(_renaming)) _renaming = null;
    _landed();
  }

  /// Rows came in: put the keyboard where the user left off.
  void _landed() {
    if (_ids.isEmpty) return;
    if (_cameFrom case final folder? when _at.containsKey(folder)) {
      _focus ??= folder;
      _afterFrame(_revealFocused);
      _selectSoon({folder});
    }
    _cameFrom = null;
    if (_at.containsKey(_wasOn)) _focus ??= _wasOn;
    _wasOn = null;
    if (_renamed case (
      final place,
      final name,
    ) when place == _place && _at.containsKey(name)) {
      _renamed = null;
      _selectSoon({name});
    }
    _selectAdded();
  }

  /// Selects [ids] once the pane is done telling what changed, unless something
  /// was picked meanwhile.
  void _selectSoon(Set<String> ids) {
    // A finger would find itself picking files.
    if (_fingers) {
      return _afterFrame(() => _reveal(_at[ids.firstOrNull] ?? -1));
    }
    final place = _place;
    scheduleMicrotask(() {
      if (!mounted || place != _place || _state.hasSelection) return;
      final there = [
        for (final id in _ids)
          if (ids.contains(id)) id,
      ];
      if (!_flat || there.isEmpty) return;
      _select(
        EntrySelection(
          selected: there,
          anchor: there.first,
          focus: there.first,
        ),
      );
      _afterFrame(_revealFocused);
    });
  }

  /// Something the user did is done, or on its way, in some folder.
  void _outcome(FolderOutcome? o) {
    if (o == null || _renaming != null) return;
    if (_place != (_ctrl.currentTab, o.fs, o.path)) return;
    if (o.added.isEmpty) {
      _deleted = true;
      return;
    }
    // Delete must not take the originals of a copy.
    if (_state.hasSelection) _ctrl.clearSelection();
    if (_state.viewMode == ViewMode.tree && o.added.length > 1) return;
    _added = o.added;
    _selectAdded();
  }

  /// Selects what has come in of [_added], next to what already had.
  void _selectAdded() {
    if (_added.isEmpty) return;
    final place = _place;
    scheduleMicrotask(() {
      if (!mounted || place != _place || _renaming != null) return;
      _unfoldWith(_added);
      final there = [
        for (var i = 0; i < _ids.length; i++)
          if (_added.contains(_files[i].name)) _ids[i],
      ];
      if (there.isEmpty) return;
      final added = _added;
      if (_inTree) {
        _added = const {};
        return _ctrl.selectOnly(there.first);
      }
      if (_fingers || !_flat || _touch && there.length > 1) {
        _added = const {};
        return _reveal(_at[there.first]!);
      }
      final first = !_state.hasSelection;
      _select(
        EntrySelection(
          selected: there,
          anchor: there.first,
          focus: there.first,
        ),
      );
      if (first) _afterFrame(_revealFocused);
      _added = there.length < added.length ? added : const {};
    });
  }

  /// Something else changed the selection: a menu, "Show in folder", a filter.
  void _selectionChanged(BrowserState? was, BrowserState now) {
    if (identical(was?.selected, now.selected) || now.selected.isEmpty) return;
    _onHeading = null;
    // A listing only takes away. The user picked something else.
    if (!(was?.selected.containsAll(now.selected) ?? false)) _added = const {};
    if (now.selected.length > 1) _pickMode = true;
    final focus = _at[_focus];
    if (focus != null && now.isSelected(_files[focus].name)) return;
    final first = _files.indexWhere((f) => now.isSelected(f.name));
    if (first < 0) return;
    _focus = _anchor = _ids[first];
    _ctrl.rememberPlace(_ctrl.place.visit, focused: _focus);
    if (now.selected.length == 1) _afterFrame(_revealFocused);
  }

  void _watchLoading(BrowserState now) {
    if (!now.loading || now.visibleEntries.isNotEmpty) {
      _quietTimer?.cancel();
      _quietTimer = null;
      _slow = false;
    } else if (!_slow) {
      _quietTimer ??= Timer(ExplorerFileArea.quiet, () {
        if (mounted) _redraw(() => _slow = true);
      });
    }
  }

  void _readRows(BrowserState s) {
    final byType = _views.byTypeIn(s);
    final by = _views.viewOf(s).canGroup && !s.search.inSubfolders
        ? _views.groupByIn(s)
        : ExplorerGroupBy.none;
    if (by != _groupedBy) {
      _groupedBy = by;
      _folded = const {};
      _onHeading = null;
    }
    final now = ExplorerFileArea.now();
    final key = (
      // Compared by identity: a listing is replaced, never changed.
      identityHashCode(s.entries),
      s.entries.length,
      s.filter,
      s.sortKey,
      s.ascending,
      s.orderedFolderSizes,
      byType,
      // Hidden items left out or not: the same list as long as nothing changed.
      identityHashCode(s.shownIn(s.path, s.entries)),
      by,
      identityHashCode(_folded),
      _firstWeekday,
      // "Today" is over at midnight.
      by == ExplorerGroupBy.modified ? now.day : 0,
    );
    if (_rowsKey == key && identical(_listing, s.entries)) return;
    _rowsKey = key;
    _listing = s.entries;
    _files = explorerOrder(
      s.visibleEntries,
      key: s.sortKey,
      ascending: s.ascending,
      byType: byType,
      folderBytes: (f) => s.folderBytesAt(s.path, f),
    );
    _groups = explorerGroups(_files, by, now: now, firstWeekday: _firstWeekday);
    if (_groups.isNotEmpty) {
      _files = [
        for (final g in _groups)
          if (!_folded.contains(g.title)) ...g.files,
      ];
    }
    final at = <String, int>{};
    for (var i = 0; i < _files.length; i++) {
      final name = _files[i].name;
      var id = name;
      // No name holds this character.
      for (var n = 2; at.containsKey(id); n++) {
        id = '$name\u0000$n';
      }
      at[id] = i;
    }
    _at = at;
    _ids = at.keys.toList();
    // Rows can change groups without a word from the pane: at midnight.
    _checkFolded();
  }

  // ---- Groups ----

  /// Folds a group, or unfolds it. What is folded away is no longer selected, so
  /// that Delete never takes what is not on screen.
  void _fold(String title, bool fold) {
    if (_folded.contains(title) == fold) return;
    final group = _groups.where((g) => g.title == title).firstOrNull;
    if (group == null) return;
    if (fold) {
      final names = {for (final f in group.files) f.name};
      _selecting = true;
      try {
        selectExactly(
          _ctrl,
          _state.selected,
          _state.selected.difference(names),
        );
      } finally {
        _selecting = false;
      }
      if (_at[_focus] case final i? when names.contains(_files[i].name)) {
        _focus = _anchor = null;
      }
      if (!_state.hasSelection) _pickMode = false;
    }
    _redraw(() {
      _folded = {..._folded, if (fold) title}..removeAll([if (!fold) title]);
      _readRows(_state);
    });
  }

  /// Something outside this view selected files: "Select all" also takes those in
  /// a folded group, which are let go of again. One file that is to be shown
  /// unfolds its group.
  void _checkFolded() {
    if (_folded.isEmpty || !_state.hasSelection || _inTree) return;
    if (_inFolded(_state.selected).isEmpty) return;
    final place = _place;
    scheduleMicrotask(() {
      if (!mounted || place != _place) return;
      final all = _state.selected;
      final gone = _inFolded(all);
      if (gone.isEmpty) return;
      all.length == 1
          ? _unfoldWith(all)
          : _ctrl.setSelection(all.difference(gone));
    });
  }

  Set<String> _inFolded(Set<String> names) => {
    for (final g in _groups)
      if (_folded.contains(g.title))
        for (final f in g.files)
          if (names.contains(f.name)) f.name,
  };

  void _unfoldWith(Set<String> names) {
    for (final g in _groups) {
      if (g.files.any((f) => names.contains(f.name))) _fold(g.title, false);
    }
  }

  /// A click on a heading beside its arrow selects what is under it, which
  /// unfolds first.
  void _selectGroup(String title, {bool toggle = false, bool extend = false}) {
    _fold(title, false);
    final layoutAt = _groups.indexWhere((g) => g.title == title);
    if (layoutAt < 0) return;
    var first = 0;
    for (final g in _groups.take(layoutAt)) {
      if (!_folded.contains(g.title)) first += g.files.length;
    }
    final ids = _ids.sublist(first, first + _groups[layoutAt].files.length);
    final before = _selection.selected;
    final lets = toggle && ids.every(before.contains);
    _select(
      EntrySelection(
        selected: [
          if (toggle || extend)
            for (final id in before)
              if (!lets || !ids.contains(id)) id,
          if (!lets) ...ids,
        ],
        anchor: ids.first,
        focus: ids.first,
      ),
    );
  }

  // ---- Focus ----

  /// Focus for the active pane, unless a text box or a dialog is in use.
  void _takeFocus() {
    if (ref.read(activePaneProvider) != _pane || _renaming != null) return;
    if (textEditingHasFocus() || _state.remote == null) return;
    if (ModalRoute.of(context)?.isCurrent ?? true) _node.requestFocus();
  }

  /// What is selected here is what the keys are for from now on, also when a
  /// screen reader did it and the other side had them.
  void _takeKeys() {
    _node.requestFocus();
    _activate();
  }

  void _activate() {
    final active = ref.read(activePaneProvider.notifier);
    if (active.state != _pane) active.state = _pane;
  }

  void _focusChanged() {
    if (_node.hasPrimaryFocus) _activate();
    if (mounted) _redraw();
  }

  void _asked((ExplorerFileAsk, int)? ask) {
    switch (ask?.$1) {
      case null:
        return;
      case ExplorerFileAsk.rename:
        _startRename();
      case ExplorerFileAsk.focus:
        _node.requestFocus();
      case ExplorerFileAsk.focusFirst:
        _node.requestFocus();
        if (_state.search.inSubfolders) {
          if (_state.search.selectedPath != null) return;
          _toFirstHit = _state.search.status == SearchScanStatus.scanning;
          _moveInResults(ListMove.home);
        } else if (_flat && _ids.isNotEmpty && !_state.hasSelection) {
          _showRing();
          _select(EntrySelection.only(_ids.first));
          _reveal(0);
        }
    }
  }

  // ---- Selection ----

  EntrySelection get _selection {
    final s = _state;
    return EntrySelection(
      selected: s.selected.isEmpty
          ? const []
          : [
              for (var i = 0; i < _ids.length; i++)
                if (s.isSelected(_files[i].name)) _ids[i],
            ],
      anchor: _anchor,
      focus: _focus,
    );
  }

  /// Makes [next] the pane's selection. With [toggled], that row was clicked to
  /// change sides; rows that share its name go with it, because the pane selects
  /// by name.
  void _select(EntrySelection next, {String? toggled}) {
    final names = {
      for (final id in next.selected)
        if (_at[id] case final i?) _files[i].name,
    };
    _added = const {};
    if (names.isEmpty) _pickMode = false;
    if (_at[toggled] case final i? when !next.contains(toggled!)) {
      names.remove(_files[i].name);
    }
    _selecting = true;
    try {
      selectExactly(_ctrl, _state.selected, names);
    } finally {
      _selecting = false;
    }
    _redraw(() {
      _anchor = next.anchor;
      _focus = next.focus;
      _onHeading = null;
    });
    _checkFolded();
    _ctrl.rememberPlace(_ctrl.place.visit, focused: _focus);
  }
}

part of 'linux_file_area.dart';

/// Following the pane: its listing, its selection, its search and the keyboard
/// focus.
extension _Following on _LinuxFileAreaState {
  void _paneChanged(BrowserState? was, BrowserState now) {
    if (_selecting) return;
    if (_place != _placeOf(now)) {
      _arrive(now);
    } else {
      // Taken with the rows from before.
      final before = was == null ? EntrySelection.empty : _selectionIn(was);
      _rowsChanged(now);
      _selectionChanged(was, now);
      if (was != null) _followSearch(was, now, before);
    }
    _watchLoading(now);
    // A delete that took nothing away says nothing about the next change.
    if ((was?.isListing ?? false) && !now.isListing) _deleted = false;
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
    _anchor = _focus = null;
    _added = const {};
    _deleted = false;
    _wasNext = null;
    _nextResult = null;
    _keptResult = null;
    _press = null;
    _hover.value = null;
    _slow = false;
    _quietTimer?.cancel();
    _quietTimer = null;
    _click = null;
    _endBox();
    // Files that are held here are now over this folder, and over nothing in it
    // until they move.
    _said.forget();
    if (_dropAt case final at?) {
      _openedAt = at;
      _afterFrame(() {
        if (_dropAt case final at?) _dragOver(_dragged, at);
      });
    }
    _rows = LinuxRows.of(now, _rows);
    _scroll.start = _ctrl.place.scroll;
    _landed();
    // The path field lets go of the keyboard just after it opens a folder.
    _afterFrame(() {
      final at = FocusManager.instance.primaryFocus;
      if (_node.hasFocus || at == null || at is FocusScopeNode) _takeFocus();
    });
  }

  void _rowsChanged(BrowserState now) {
    final before = _rows;
    _rows = LinuxRows.of(now, before);
    if (identical(before, _rows)) return;
    final moved = EntrySelection(
      anchor: _anchor,
      focus: _focus,
    ).retain(_rows.order, previous: before.order);
    final deleted = _deleted;
    if (moved.focus != _focus && moved.focus != null && deleted) {
      // Rows can be new ones without anything being gone from them.
      _deleted = false;
      _framed = true;
      _afterFrame(_revealFocused);
      _selectSoon({moved.focus!});
    }
    if (before.has(_focus) && !_rows.has(_focus)) {
      _wasNext = deleted ? null : moved.focus;
    }
    _anchor = moved.anchor;
    _focus = moved.focus;
    if (_box != null) _boxFrom = _boxFrom.retain(_rows.order);
    _landed();
  }

  /// Rows came in: go on where the user left off.
  void _landed() {
    if (_rows.isEmpty) return;
    String id(String name) => joinPath(_place.$3, name);
    if (_cameFrom case final name? when _rows.has(id(name))) {
      _focus ??= id(name);
      _afterFrame(_revealFocused);
      _selectSoon({id(name)});
    }
    _cameFrom = null;
    if (_wasOn case final name? when _rows.has(id(name))) _focus ??= id(name);
    _wasOn = null;
    if (_renamed case (
      final place,
      final path,
    ) when place == _place && _rows.has(path)) {
      _renamed = null;
      _selectSoon({path});
    }
    _selectAdded();
  }

  /// Whether things are selected by themselves: the folder one came from, the next
  /// one after a delete, the first result. Not for fingers: a selection there
  /// changes what a tap does, and stands over a button that deletes it. They are
  /// only scrolled to.
  bool get _selectsItself => _input == LinuxInput.mouse;

  void _onlyShow(String id) {
    _redraw(() => _focus = id);
    _afterFrame(_revealFocused);
  }

  /// Selects [ids] once the pane is done telling what changed, unless something
  /// was picked meanwhile.
  void _selectSoon(Set<String> ids) {
    final place = _place;
    scheduleMicrotask(() {
      if (!mounted || place != _place || _picked) return;
      final there = [
        for (final id in _rows.order)
          if (ids.contains(id)) id,
      ];
      if (there.isEmpty) return;
      if (!_selectsItself) return _onlyShow(there.first);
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

  bool get _picked =>
      _results ? _state.search.selectedPath != null : _state.hasSelection;

  /// Something the user did is done, or on its way, in some folder.
  void _outcome(FolderOutcome? o) {
    if (o == null || o.fs != _state.remote?.fs) return;
    // What things were selected for is done.
    ref.read(linuxSelectModeProvider(_pane).notifier).end();
    if (_results) {
      if (o.added.isEmpty) _nextResult = _rows.at(_focus);
      return;
    }
    final open = o.path == _state.path;
    if (!open && !(_tree && _state.tree.expanded.contains(o.path))) return;
    if (o.added.isEmpty) {
      // A job that ends has the folder listed too, which can be first.
      if (_wasNext case final next?) {
        _wasNext = null;
        _framed = true;
        _selectSoon({next});
      } else {
        _deleted = true;
      }
      return;
    }
    // With folders open in place it is not plain where things go.
    if (_tree &&
        open &&
        visibleExpandedFolders(_state.path, _state.tree).isNotEmpty) {
      final name = o.path.isEmpty
          ? _state.remote!.name
          : o.path.split('/').last;
      showLinuxMessage(
        context,
        'Put into "${displayName(name)}", the open folder.',
      );
    }
    // Delete must not take the originals of a copy.
    if (_state.hasSelection) _ctrl.clearSelection();
    _added = o.added;
    _addedTo = o.path;
    _selectAdded();
  }

  /// Selects what has come in of [_added], next to what already had.
  void _selectAdded() {
    if (_added.isEmpty) return;
    final place = _place;
    scheduleMicrotask(() {
      if (!mounted || place != _place || _results) return;
      final added = _added;
      final there = [
        for (final r in _rows.all)
          if (r.file != null &&
              r.folder == _addedTo &&
              added.contains(r.file!.name))
            r.id,
      ];
      if (there.isEmpty) return;
      if (!_selectsItself) {
        _added = const {};
        return _onlyShow(there.first);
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

  /// Something else changed the selection: a menu, "Show in folder", a pattern.
  void _selectionChanged(BrowserState? was, BrowserState now) {
    if (identical(was?.selected, now.selected) &&
        identical(was?.tree.selected, now.tree.selected) &&
        was?.search.selectedPath == now.search.selectedPath &&
        was?.search.selectedIsDir == now.search.selectedIsDir) {
      return;
    }
    final picked = _selectionIn(now);
    if (picked.isEmpty) return;
    _wasNext = null;
    if (_hasTwin(now.search)) {
      return scheduleMicrotask(() {
        if (mounted && _hasTwin(_state.search)) {
          _ctrl.selectSearchHit(null);
        }
      });
    }
    _dropFoldersAround(was, now);
    // A listing only takes away. The user picked something else.
    if (was == null ||
        !_selectionIn(was).selected.containsAll(picked.selected)) {
      _added = const {};
    }
    if (picked.contains(_focus ?? '')) return;
    _focus = _anchor = picked.selected.first;
    _rememberFocus();
    if (picked.length == 1) _afterFrame(_revealFocused);
  }

  /// Among the folders that are open in place, a search leaves a folder on the
  /// screen for what is found in it. "Select all" is about what was found: with
  /// that folder it would take everything else in there too, which is not shown.
  void _dropFoldersAround(BrowserState? was, BrowserState now) {
    if (!_tree || now.filter.trim().isEmpty) return;
    final before = was?.tree.selected ?? const <String>{};
    final around = {
      for (final r in _rows.all)
        if (r.file != null &&
            now.isTreeSelected(r.path) &&
            !before.contains(r.path) &&
            !_found(r))
          r.path,
    };
    if (around.isEmpty) return;
    final place = _place;
    scheduleMicrotask(() {
      if (!mounted || place != _place) return;
      final rest = _state.tree.selected.difference(around);
      final focus = rest.contains(_focus) ? _focus : rest.firstOrNull;
      _select(EntrySelection(selected: rest, anchor: focus, focus: focus));
    });
  }

  /// Whether the search is what [row] is there for.
  bool _found(LinuxRow row) =>
      row.file != null &&
      (!_tree || matchesName(row.file!.name, _state.filter));

  void _watchLoading(BrowserState now) {
    if (linuxFolderState(now) != LinuxFolderState.loading) {
      _quietTimer?.cancel();
      _quietTimer = null;
      _slow = false;
    } else if (!_slow) {
      _quietTimer ??= Timer(LinuxFileArea.quiet, () {
        if (mounted) _redraw(() => _slow = true);
      });
    }
  }

  // ---- A search ----

  /// The first result is selected, so that Enter opens it. At the end of the
  /// search everything is as it was before, but what was found stays selected.
  void _followSearch(
    BrowserState was,
    BrowserState now,
    EntrySelection selected,
  ) {
    final searches = linuxSearching(now);
    if (searches && !linuxSearching(was)) {
      _searches[_place.$1] = _Search(_place, selected, _offset);
    }
    final changed =
        was.filter != now.filter ||
        was.search.inSubfolders != now.search.inSubfolders ||
        now.search.inSubfolders && !identical(was.search.hits, now.search.hits);
    if (!changed) return;
    final again =
        was.filter == now.filter &&
        was.search.inSubfolders &&
        now.search.inSubfolders;
    if (!again) {
      _keptResult = null;
    } else if (was.search.selectedPath case final path?) {
      _keptResult = (
        path: path,
        isDir: was.search.selectedIsDir,
        first: _searches[_place.$1]?.first == path,
      );
    }
    final place = _place;
    scheduleMicrotask(() {
      if (!mounted || place != _place) return;
      if (linuxSearching(_state)) return _selectFirstResult();
      final before = _searches[place.$1];
      _searches[place.$1] = null;
      if (before == null || before.place != place) return;
      // A result from below may be in this folder too.
      final found = was.search.inSubfolders
          ? selected.retain(_rows.order).selected
          : _selection.selected;
      final asked = found.isNotEmpty && !setEquals(found, {before.first});
      _scroll.start = before.scroll;
      final back = before.selection.retain(_rows.order);
      if (asked && was.search.inSubfolders) {
        _select(EntrySelection.only(found.first));
      }
      if (!asked && back.isNotEmpty) _select(back);
      final kept = asked || back.isEmpty && found.isNotEmpty;
      _afterFrame(() {
        if (!_scroll.hasClients) return;
        _scroll.jumpTo(
          before.scroll.clamp(0, _scroll.position.maxScrollExtent),
        );
        if (kept) _revealFocused();
      });
    });
  }

  void _selectFirstResult() {
    if (_rows.order.isEmpty) return;
    final kept = _keptResult;
    final next = _nextResult;
    _keptResult = null;
    _nextResult = null;
    if (!_selectsItself) return;
    var first = kept?.first ?? true;
    final String id;
    final there = kept == null
        ? null
        : _rowsAt(kept.path, kept.isDir).firstOrNull;
    if (there != null) {
      // The same folders looked through again: a job that ends does that, and
      // Delete must not find another file selected than the user did.
      id = there.id;
    } else if (next != null) {
      // Not the first after a delete, but the one that comes next.
      id = _rows.order[math.min(next, _rows.order.length - 1)];
      first = true;
    } else if (first) {
      final row = _rows.all.where(_found).firstOrNull;
      if (row == null) return;
      id = row.id;
    } else {
      // The one the user picked is gone, and no other takes its place.
      return;
    }
    _framed = false;
    _select(EntrySelection.only(id), says: false);
    if (first) _searches[_place.$1]?.first = id;
    _afterFrame(_revealFocused);
  }

  // ---- Focus ----

  /// Focus for the active pane, unless a text field or a dialog is in use.
  void _takeFocus() {
    if (ref.read(activePaneProvider) != _pane || _renaming != null) return;
    if (textEditingHasFocus() || _state.remote == null) return;
    if (ModalRoute.of(context)?.isCurrent ?? true) _node.requestFocus();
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
        unawaited(_startRename());
      case ExplorerFileAsk.focus:
        _node.requestFocus();
      case ExplorerFileAsk.focusFirst:
        _node.requestFocus();
        if (_isMediaNow || _rows.order.isEmpty) return;
        _showFrame();
        if (!_picked && _selectsItself) {
          _select(EntrySelection.only(_rows.order.first));
        }
        _afterFrame(_revealFocused);
    }
  }

  bool get _isMediaNow => _LinuxFileAreaState._isMedia(_state);

  // ---- Selection ----

  EntrySelection get _selection => _selectionIn(_state);

  /// What [s] has selected of the rows on screen.
  EntrySelection _selectionIn(BrowserState s) => EntrySelection(
    selected: [
      if (s.hasSelection || s.search.selectedPath != null)
        for (final r in _rows.all)
          if (linuxRowSelected(s, r)) r.id,
    ],
    anchor: _anchor,
    focus: _focus,
  );

  /// The results that have [path], and are a folder or a file as [isDir] says.
  Iterable<LinuxRow> _rowsAt(String path, bool? isDir) => _rows.all.where(
    (r) =>
        r.path == path && r.file != null && r.file!.isDir == (isDir ?? r.isDir),
  );

  /// Whether several results are what [s] has selected: two files can share a
  /// path on some remotes, and Delete could take the other one. Then neither can
  /// be selected.
  bool _hasTwin(PaneSearch s) =>
      _results &&
      s.selectedPath != null &&
      _rowsAt(s.selectedPath!, s.selectedIsDir).length > 1;

  /// Makes [next] the pane's selection. With [toggled], that row was clicked to
  /// change sides; rows that share its name go with it, because the pane selects
  /// by name. With [says] a result that cannot be selected says why.
  void _select(EntrySelection next, {String? toggled, bool says = true}) {
    _added = const {};
    _wasNext = null;
    _searches[_place.$1]?.first = null;
    final ids = next.selected;
    _selecting = true;
    try {
      if (_results) {
        // One at a time: they live in many folders.
        final id = ids.contains(next.focus) ? next.focus : ids.firstOrNull;
        var hit = _rows.row(id)?.hit;
        if (hit != null && _rowsAt(hit.absPath, hit.entry.isDir).length > 1) {
          if (says) {
            showLinuxMessage(
              context,
              'More than one item here is called '
              '"${displayName(_rows.row(id)!.file!.name)}". Right-click the one you mean.',
            );
          }
          hit = null;
        }
        final now = _state.search;
        if (now.selectedPath != hit?.absPath ||
            now.selectedIsDir != hit?.entry.isDir) {
          _ctrl.selectHit(hit);
        }
      } else {
        final byPath = _state.viewMode.byPath;
        String key(LinuxRow r) => byPath ? r.path : r.file!.name;
        final keys = {for (final id in ids) ?_keyOf(id, key)};
        if (toggled != null && !next.contains(toggled)) {
          keys.remove(_keyOf(toggled, key));
        }
        final now = byPath ? _state.tree.selected : _state.selected;
        if (!setEquals(now, keys)) {
          if (keys.isEmpty) {
            _ctrl.clearSelection();
          } else if (byPath) {
            _ctrl.setTreeSelection(
              keys,
              cursor: _rows.row(next.focus)?.path,
              toggled: _rows.row(toggled)?.path,
            );
          } else {
            _ctrl.setSelection(keys);
          }
        }
      }
    } finally {
      _selecting = false;
    }
    _redraw(() {
      _anchor = next.anchor;
      _focus = next.focus;
    });
    _rememberFocus();
  }

  String? _keyOf(String id, String Function(LinuxRow r) key) =>
      switch (_rows.row(id)) {
        final r? when r.file != null => key(r),
        _ => null,
      };

  /// For the way back to this folder.
  void _rememberFocus() {
    final row = _rows.row(_focus);
    if (row == null || row.folder != _place.$3 || _results) return;
    _ctrl.rememberPlace(_ctrl.place.visit, focused: row.file!.name);
  }

  // ---- Renaming ----

  Future<void> _startRename() async {
    final s = _state;
    final ids = _selection.selected;
    if (s.remote == null || ids.length != 1 || _renaming != null) return;
    final id = ids.single;
    final row = _rows.row(id)!;
    _activate();
    _reveal(_rows.at(id)!);
    _redraw(() => _renaming = id);
    // It may have been scrolled to just now.
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || _renaming != id) return;
    _followRename();
    final at = _renameAt.value;
    if (at == null || _renameRules.value == null) {
      return _redraw(() => _renaming = null);
    }
    // All taken now: another tab may be in front before the remote answers.
    final ctrl = _ctrl;
    final place = _place;
    final remote = s.remote!;
    final file = row.file!;
    final ops = ref.read(fileOpsProvider);
    final usesSignIn = ref.read(remoteUsesSignInProvider(remote.type));
    var open = true;
    Future<String?> rename(String name) async {
      String? why;
      try {
        await ops.rename(
          remote,
          joinPath(row.folder, file.name),
          name,
          isDir: file.isDir,
          recordUndo: true,
          folderPartial: s.isBigFolderIncomplete && row.folder == s.path,
        );
        _renamed = (place, joinPath(row.folder, name));
      } catch (e) {
        why =
            changeFailureReason(
              '$e',
              remote: remote.name,
              isLocal: remote.isLocal,
              usesSignIn: usesSignIn,
              names: [file.name, name, ...row.folder.split('/')],
            ) ??
            failureReason(e);
        if (!open && mounted) {
          showLinuxMessage(
            context,
            'Not renamed: ${displayName(file.name)}. $why',
          );
        }
      }
      // Also after a failure: what was in the way may not be on screen yet.
      unawaited(ctrl.reloadFolders([row.folder], tab: place.$1));
      return why;
    }

    await showLinuxRename(
      context,
      anchor: at,
      follow: _renameAt,
      rules: _renameRules,
      rename: rename,
    );
    open = false;
    if (!mounted) return;
    _redraw(() => _renaming = null);
    if (!textEditingHasFocus()) _node.requestFocus();
  }

  /// Where the tile of [row] is on the window: a short name makes it less high
  /// than its place.
  Rect? _tileOf(LinuxRow row) {
    Rect? found;
    void look(Element e) {
      if (found != null) return;
      if (e.widget case final LinuxGridTile w when w.row.id == row.id) {
        final box = e.findRenderObject()! as RenderBox;
        found = box.localToGlobal(Offset.zero) & box.size;
      } else {
        e.visitChildren(look);
      }
    }

    if (_isGrid) _areaKey.currentContext?.visitChildElements(look);
    return found;
  }

  /// Keeps the bubble at its item, found again by its path. While the item is
  /// not there the bubble stays where it was, and so does what was typed.
  void _followRename() {
    final id = _renaming;
    final i = _rows.at(id);
    final layout = _layout;
    final area = _areaBox;
    if (i == null || layout == null || area == null) return;
    final row = _rows[i];
    var r = layout.rect(i).shift(Offset(0, -_offset));
    if (_list case final list? when !_isGrid) {
      // A row is as wide as the window: point at its name.
      final style = LinuxStyle.of(context);
      final start = list.iconAt(row.depth);
      final end = math.min(
        r.width,
        list.nameAt(row.depth) +
            linuxTextWidth(context, row.file!.name, style.body),
      );
      r = Directionality.of(context) == TextDirection.ltr
          ? Rect.fromLTRB(r.left + start, r.top, r.left + end, r.bottom)
          : Rect.fromLTRB(r.right - end, r.top, r.right - start, r.bottom);
    }
    _renameAt.value = _tileOf(row) ?? area.localToGlobal(r.topLeft) & r.size;
    final s = _state;
    final siblings = _results
        ? _ctrl.searchSiblingsOf(row.folder)
        : s.childrenOf(row.folder) ?? const <RcloneFile>[];
    _renameRules.value = LinuxNameRules(
      file: row.file!,
      siblings: siblings,
      isHidden: (f) => s.shownIn(row.folder, [f]).isEmpty,
      windowsDisk: LinuxNameRules.windowsDiskOf(s.remote!),
      ignoresCase:
          ref
              .read(remoteFeaturesProvider(s.remote!.fs))
              .valueOrNull?['CaseInsensitive'] ==
          true,
    );
  }
}

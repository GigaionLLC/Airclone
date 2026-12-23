part of 'explorer_file_area.dart';

/// What the keys do in the files.
extension _Typing on _ExplorerFileAreaState {
  // ---- Keyboard ----

  KeyEventResult _key(FocusNode node, KeyEvent e) {
    if (e is KeyUpEvent || textEditingHasFocus()) return KeyEventResult.ignored;
    // A button in here handles its own keys.
    if (!node.hasPrimaryFocus) return KeyEventResult.ignored;
    if (_state.remote == null) return KeyEventResult.ignored;
    // The name box is on its way. A Delete or a letter is meant for the name,
    // and must not reach the files.
    if (_renaming != null) {
      if (e.logicalKey == LogicalKeyboardKey.escape) {
        _redraw(() => _renaming = null);
      }
      return KeyEventResult.handled;
    }
    // So is a question or a preview, which gets the keys once it is drawn.
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) {
      return KeyEventResult.handled;
    }
    // Arrows go from row to row as they are drawn.
    if (!_seen && _moves.containsKey(e.logicalKey) && !_keys.isAltPressed) {
      return KeyEventResult.handled;
    }
    return _goByKey(e.logicalKey) || _handleKey(e)
        ? KeyEventResult.handled
        : KeyEventResult.ignored;
  }

  /// Keys that leave the folder; the same in every view.
  bool _goByKey(LogicalKeyboardKey key) {
    if (_keys.isAltPressed) {
      if (_keys.isControlPressed || _keys.isMetaPressed) return false;
      switch (key) {
        case LogicalKeyboardKey.arrowUp:
          _ctrl.upOrHome();
        case LogicalKeyboardKey.arrowLeft:
          _ctrl.back();
        case LogicalKeyboardKey.arrowRight:
          _ctrl.forward();
        default:
          return false;
      }
      return true;
    }
    if (key != LogicalKeyboardKey.backspace) return false;
    if (_keys.isControlPressed || _keys.isMetaPressed) return false;
    if (_inTree && (_treeKey.currentState?.untype() ?? false)) return true;
    if (_flat && _typing.isActive) {
      _found(
        _typing.backspace(
          count: _files.length,
          nameAt: (i) => _files[i].name,
          current: _at[_focus],
        ),
      );
    } else {
      _ctrl.back();
    }
    return true;
  }

  /// Moving, selecting and opening. Keys that change files (Delete, the
  /// clipboard, New folder) go on to the window's commands, which check first
  /// whether they can run.
  bool _handleKey(KeyEvent e) {
    final key = e.logicalKey;
    if (_keys.isAltPressed) return false;
    if (key == LogicalKeyboardKey.f2) {
      if (e is KeyDownEvent) _startRename();
      return true;
    }
    final enter =
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter;
    if (_onHeading case final title?
        when _flat && (enter || key == LogicalKeyboardKey.space)) {
      if (e is KeyDownEvent) {
        _selectGroup(title);
        _redraw(() => _onHeading = title);
      }
      return true;
    }
    if (enter && !_toggle && !_inTree) {
      if (e is KeyDownEvent) _openSelected();
      return true;
    }
    if (key == LogicalKeyboardKey.escape) {
      _typing.reset();
      _press = null;
      _added = const {};
      final search = _state.search;
      if (_box != null) {
        _endBox();
        _select(_boxFrom);
      } else if (_state.isListing) {
        _ctrl.stop();
      } else if (search.inSubfolders && search.selectedPath != null) {
        _ctrl.selectSearchHit(null);
      } else if (_state.hasSelection) {
        _ctrl.clearSelection();
      } else {
        _ctrl.stepOutOfSearch();
      }
      return true;
    }
    if (key == LogicalKeyboardKey.contextMenu ||
        key == LogicalKeyboardKey.f10 && _shift) {
      _keyMenu();
      return true;
    }
    final move = _moves[key];
    if (_state.search.inSubfolders) {
      return move != null && !_toggle && _moveInResults(move);
    }
    if (key == LogicalKeyboardKey.keyA && _toggle && !_shift) {
      _typing.reset();
      if (_flat) {
        _select(_selection.selectAll(_ids));
      } else {
        _ctrl.selectAll();
      }
      return true;
    }
    if (_inTree) return _treeKey.currentState?.key(e) ?? false;
    if (!_flat) return false;
    if (move != null) return _moveBy(move);
    if (key == LogicalKeyboardKey.space && !_typing.isActive) {
      if (!_at.containsKey(_focus)) return true;
      _showRing();
      _toggle
          ? _select(_selection.toggleFocused(), toggled: _focus)
          : _select(_selection.selectFocused());
      return true;
    }
    if (_keys.isControlPressed || _keys.isMetaPressed) {
      _typing.reset();
      return false;
    }
    final typed = _typing.type(
      e.character ?? '',
      count: _files.length,
      nameAt: (i) => _files[i].name,
      current: _at[_focus],
    );
    _found(typed);
    return typed != null;
  }

  static final _moves = {
    LogicalKeyboardKey.arrowUp: ListMove.up,
    LogicalKeyboardKey.arrowDown: ListMove.down,
    LogicalKeyboardKey.arrowLeft: ListMove.left,
    LogicalKeyboardKey.arrowRight: ListMove.right,
    LogicalKeyboardKey.home: ListMove.home,
    LogicalKeyboardKey.end: ListMove.end,
    LogicalKeyboardKey.pageUp: ListMove.pageUp,
    LogicalKeyboardKey.pageDown: ListMove.pageDown,
  };

  void _showRing() {
    if (!_ring) _redraw(() => _ring = true);
  }

  void _found(TypeToFindResult? found) {
    final index = found?.index;
    if (index == null) return;
    _showRing();
    _select(EntrySelection.only(_ids[index]));
    _reveal(index);
  }

  bool _moveBy(ListMove move) {
    _typing.reset();
    final layout = _layout;
    if (layout == null) return true;
    if (_groups.isNotEmpty && _moveInGroups(move)) {
      return true;
    }
    if (_details && (move == ListMove.left || move == ListMove.right)) {
      _scrollBy(Offset(move == ListMove.left ? -60 : 60, 0));
      return true;
    }
    final page = _scroll.hasClients
        ? (_scroll.position.viewportDimension / layout.stride).floor() - 1
        : 1;
    final to = _navigator.move(
      // In List a line is a column, so the arrows trade places.
      !layout.sideways
          ? move
          : switch (move) {
              ListMove.up => ListMove.left,
              ListMove.down => ListMove.right,
              ListMove.left => ListMove.up,
              ListMove.right => ListMove.down,
              _ => move,
            },
      current: _at[_focus],
      count: _ids.length,
      columns: _view.canGroup ? null : layout.lanes,
      pageRows: page,
    );
    if (to == null) return true;
    _showRing();
    _select(_selection.moveTo(_ids, _ids[to], keep: _toggle, extend: _shift));
    _reveal(to);
    return true;
  }

  /// Left and Right fold and unfold. Up and Down stop at the heading of a folded
  /// group, and go over the others.
  bool _moveInGroups(ListMove move) {
    final at = _at[_focus];
    final on = _onHeading;
    // Not those of the layout, which can be a frame behind: a group just
    // folded has no rows to go to.
    final counts = [
      for (final g in _groups) _folded.contains(g.title) ? 0 : g.files.length,
    ];
    final firsts = <int>[];
    var rows = 0;
    for (final n in counts) {
      firsts.add(rows);
      rows += n;
    }
    if (move == ListMove.left || move == ListMove.right) {
      final title =
          on ??
          (at == null
              ? null
              : _groups[firsts.lastIndexWhere((first) => first <= at)].title);
      if (title == null) return true;
      final folded = _folded.contains(title);
      if (move == ListMove.left) {
        _fold(title, true);
        _goToHeading(title);
      } else if (folded) {
        _fold(title, false);
        _goToHeading(title);
      } else if (on != null) {
        final g = _groups.indexWhere((g) => g.title == on);
        if (g >= 0 && counts[g] > 0) _goToRow(firsts[g]);
      }
      return true;
    }
    if (move != ListMove.up && move != ListMove.down || _shift || _toggle) {
      return false;
    }
    final lines = <(String?, int)>[
      for (final (g, group) in _groups.indexed) ...[
        if (counts[g] == 0 || group.title == on) (group.title, -1),
        for (var i = 0; i < counts[g]; i++) (null, firsts[g] + i),
      ],
    ];
    final now = lines.indexWhere(
      (l) => on != null ? l.$1 == on : l.$1 == null && l.$2 == at,
    );
    final to = now < 0 ? 0 : now + (move == ListMove.up ? -1 : 1);
    if (to < 0 || to >= lines.length) return true;
    final (title, row) = lines[to];
    if (title == null) {
      _goToRow(row);
    } else {
      _select(EntrySelection.empty);
      _goToHeading(title);
    }
    return true;
  }

  void _goToRow(int index) {
    _showRing();
    _select(EntrySelection.only(_ids[index]));
    _reveal(index);
  }

  void _goToHeading(String title) {
    _showRing();
    _redraw(() => _onHeading = title);
    _afterFrame(() {
      final layout = _layout;
      final g = _groups.indexWhere((g) => g.title == title);
      if (layout is! ExplorerGroupsLayout || g < 0 || !_scroll.hasClients) {
        return;
      }
      final r = layout.headRect(g);
      final p = _scroll.position;
      final to = r.top < p.pixels
          ? r.top
          : r.bottom > p.pixels + p.viewportDimension
          ? r.bottom - p.viewportDimension
          : p.pixels;
      if (to != p.pixels) p.jumpTo(to.clamp(0, p.maxScrollExtent));
    });
  }

  SearchHit? get _hit {
    final search = _state.search;
    if (!search.inSubfolders || search.selectedPath == null) return null;
    return search.hits
        .where((h) => h.absPath == search.selectedPath)
        .firstOrNull;
  }

  bool _moveInResults(ListMove move) {
    final hits = _state.search.hits;
    final row = _rowHeight;
    final now = hits.indexWhere((h) => h.absPath == _state.search.selectedPath);
    final to = _navigator.move(
      move,
      current: now < 0 ? null : now,
      count: hits.length,
      pageRows: _results.hasClients
          ? (_results.position.viewportDimension / row).floor() - 1
          : 1,
    );
    if (to == null) return true;
    _ctrl.selectSearchHit(hits[to].absPath);
    revealRow(context, _results, index: to, rowHeight: row);
    return true;
  }

  /// Enter opens the item the keyboard is on, or the first selected one.
  void _openSelected() {
    if (_hit case final hit?) return _openHit(hit);
    final s = _state;
    if (_flat) {
      final at = _at[_focus];
      if (at != null && s.isSelected(_files[at].name)) return _open(_focus!);
      final first = _files.indexWhere((f) => s.isSelected(f.name));
      if (first >= 0) _open(_ids[first]);
      return;
    }
    // The gallery: files only.
    final file = s.selectedEntries.firstOrNull;
    if (file != null) _openFile(_galleryLoc(s, file));
  }

  void _openHit(SearchHit h) => h.entry.isDir
      ? _ctrl.navigateTo(h.absPath)
      : _openFile(searchHitLoc(ref, _pane, h));

  void _keyMenu() {
    final area = _areaBox;
    if (_hit case final hit?) {
      return widget.onItemMenu(
        searchHitLoc(ref, _pane, hit),
        _corner(area ?? context.findRenderObject()! as RenderBox),
      );
    }
    if (_inTree) {
      return switch (_treeKey.currentState?.cursorRow) {
        (final row, final at) => widget.onItemMenu(treeLoc(_state, row), at),
        null => widget.onFolderMenu(
          _corner(context.findRenderObject()! as RenderBox),
        ),
      };
    }
    if (area == null || !_flat) return;
    final i = _at[_focus];
    if (i == null || !_state.isSelected(_files[i].name)) {
      return _openMenu(null, _corner(area));
    }
    _reveal(i);
    final at = _layout!.rect(i).topLeft + const Offset(28, 20) - _shifted;
    _openMenu(
      _ids[i],
      area.localToGlobal(Offset(math.max(8, at.dx), math.max(8, at.dy))),
    );
  }

  static Offset _corner(RenderBox box) =>
      box.localToGlobal(const Offset(28, 20));
}

part of 'mac_file_area.dart';

/// What the keys do in the files. Those that are commands, such as Enter, Space
/// and Delete, go on to the window, which has them in the table of the layout.
extension _Typing on _MacFileAreaState {
  KeyEventResult _key(FocusNode node, KeyEvent e) {
    if (e is KeyUpEvent || textEditingHasFocus()) return KeyEventResult.ignored;
    // A button in here handles its own keys.
    if (!node.hasPrimaryFocus || _state.remote == null) {
      return KeyEventResult.ignored;
    }
    _slowClick?.cancel();
    final key = e.logicalKey;
    // The name box is on its way. A Delete or a letter is meant for the name,
    // and must not reach the files.
    if (_renaming != null) {
      if (key == LogicalKeyboardKey.escape) {
        _redraw(() => _renaming = _typed = null);
      }
      return KeyEventResult.handled;
    }
    // Still held down from ending a rename.
    if (e is KeyRepeatEvent &&
        (key == LogicalKeyboardKey.enter ||
            key == LogicalKeyboardKey.numpadEnter)) {
      return KeyEventResult.handled;
    }
    if (_keys.isAltPressed || _keys.isControlPressed || _keys.isMetaPressed) {
      return KeyEventResult.ignored;
    }
    return _plainKey(e) ? KeyEventResult.handled : KeyEventResult.ignored;
  }

  bool _plainKey(KeyEvent e) {
    final key = e.logicalKey;
    if (key == LogicalKeyboardKey.escape) return _escape();
    if (key == LogicalKeyboardKey.contextMenu ||
        key == LogicalKeyboardKey.f10 && _shift) {
      _keyMenu();
      return true;
    }
    if (_view == null) return false;
    if (_moves[key] case final move?) {
      _typing.reset();
      _moveBy(move);
      return true;
    }
    if (key == LogicalKeyboardKey.backspace) {
      if (!_typing.isActive) return false;
      return _found(
        _typing.backspace(
          count: _rows.length,
          nameAt: _nameAt,
          current: _at[_focus],
        ),
      );
    }
    // Quick Look, unless it is in the middle of a name.
    if (key == LogicalKeyboardKey.space && !_typing.isActive) return false;
    return _found(
      _typing.type(
        e.character ?? '',
        count: _rows.length,
        nameAt: _nameAt,
        current: _at[_focus],
      ),
    );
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

  /// False when there was nothing to let go of.
  bool _escape() {
    _typing.reset();
    _press = null;
    if (_box != null) {
      _endBox();
      _select(_boxFrom);
      return true;
    }
    if (_selection.isNotEmpty) {
      _select(_selection.clear());
      return true;
    }
    return _ctrl.stepOutOfSearch();
  }

  String? _nameAt(int i) => _rows[i].entry?.name;

  bool _found(TypeToFindResult? found) {
    if (found?.index case final i?) {
      _byKey = true;
      _select(EntrySelection.only(_ids[i]));
      _reveal(i);
    }
    return found != null;
  }

  void _moveBy(ListMove move) {
    final layout = _layout;
    if (layout == null || _entries.isEmpty) return;
    if (_view!.isRows && (move == ListMove.left || move == ListMove.right)) {
      return _foldBy(move);
    }
    final page = _scroll.hasClients
        ? (_scroll.position.viewportDimension / layout.stride).floor() - 1
        : 1;
    final now = _at[_focus];
    var to = _navigator.move(
      move,
      current: now,
      count: _rows.length,
      columns: _view!.isRows ? null : layout.lanes,
      pageRows: page,
    );
    if (to == null) return;
    // Over the lines that are no entry, and back when there is nothing after.
    final by = now != null && to < now ? -1 : 1;
    int? entry(int from, int by) {
      for (var i = from; i >= 0 && i < _rows.length; i += by) {
        if (_rows[i].isEntry) return i;
      }
      return null;
    }

    to = entry(to, by) ?? entry(to, -by)!;
    _byKey = true;
    _select(_selection.moveTo(_entries, _ids[to], extend: _shift));
    _reveal(to);
  }

  /// Right folds a folder out. Left folds it in, or goes to the folder a row is
  /// in.
  void _foldBy(ListMove move) {
    final at = _at[_focus];
    if (at == null || !_folds) return;
    final row = _rows[at];
    final open = row.isDir && _state.tree.expanded.contains(row.path);
    if (move == ListMove.right) {
      if (row.isDir && !open) _fold(row);
    } else if (open) {
      _fold(row);
    } else if (row.depth > 0) {
      final parent = _at[row.parentPath];
      if (parent == null) return;
      _byKey = true;
      _select(EntrySelection.only(_ids[parent]));
      _reveal(parent);
    }
  }

  void _fold(TreeRow row) {
    final path = row.path;
    if (!_state.tree.expanded.contains(path)) {
      unawaited(_ctrl.expandNode(path));
      return;
    }
    // What was in it goes out of sight.
    if (_focus case final id? when isUnder(id, path)) _focus = path;
    if (_anchor case final id? when isUnder(id, path)) _anchor = path;
    _ctrl.collapseNode(path);
  }

  /// At the selected row the keyboard is on, or for the folder.
  void _keyMenu() {
    final area = _areaBox;
    final i = _at[_focus];
    if (area == null || i == null || !_isSelected(_state, _rows[i])) {
      final box = area ?? context.findRenderObject()! as RenderBox;
      return _openMenu(null, box.localToGlobal(const Offset(28, 20)));
    }
    _reveal(i);
    final r = _layout!.rect(i).shift(-_shifted);
    final at = _view!.isRows
        ? Offset(MacListRow.nameStart(_rows[i]), r.bottom)
        : r.center;
    _openMenu(_ids[i], area.localToGlobal(at));
  }
}

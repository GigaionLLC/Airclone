part of 'linux_file_area.dart';

/// What the keys do in the files. Those that open, delete, rename and so on are
/// commands, which the window runs when nothing here has used the key.
extension _Typing on _LinuxFileAreaState {
  KeyEventResult _key(FocusNode node, KeyEvent e) {
    if (e is KeyUpEvent || !node.hasPrimaryFocus) return KeyEventResult.ignored;
    if (_state.remote == null || _isMediaNow) return KeyEventResult.ignored;
    return _handles(e) ? KeyEventResult.handled : KeyEventResult.ignored;
  }

  bool _handles(KeyEvent e) {
    final keys = HardwareKeyboard.instance;
    final key = e.logicalKey;
    // AltGr is both.
    if (keys.isAltPressed && !keys.isControlPressed) return false;
    if (key == LogicalKeyboardKey.escape) return _escape();
    if (key == LogicalKeyboardKey.contextMenu ||
        key == LogicalKeyboardKey.f10 && _shift) {
      if (e is KeyDownEvent) _keyMenu();
      return true;
    }
    if (_moves[key] case final move? when !keys.isAltPressed) {
      // With Ctrl these two are about tabs.
      final page = move == ListMove.pageUp || move == ListMove.pageDown;
      if (page && (_toggle || keys.isControlPressed)) return false;
      return _moveBy(move);
    }
    if (key == LogicalKeyboardKey.space &&
        _toggle &&
        !_shift &&
        !isAppleKeys &&
        !keys.isAltPressed) {
      if (e is KeyDownEvent && _rows.has(_focus)) {
        _showFrame();
        _select(_selection.toggleFocused(), toggled: _focus);
      }
      return true;
    }
    if (keys.isMetaPressed || keys.isControlPressed != keys.isAltPressed) {
      return false;
    }
    final typed = e.character ?? '';
    if (!_letter.hasMatch(typed)) return false;
    _searchFor(typed);
    return true;
  }

  static final _letter = RegExp(r'^[\p{L}\p{N}]$', unicode: true);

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

  /// It ends a box and a search. The selection stays, except for fingers and on
  /// a television, where nothing else lets go of it.
  bool _escape() {
    if (_box != null) {
      final from = _boxFrom;
      _press = null;
      _endBox();
      _select(from);
      return true;
    }
    if (_ctrl.stepOutOfSearch()) return true;
    if (_input == LinuxInput.mouse || !_state.hasSelection) return false;
    _ctrl.clearSelection();
    return true;
  }

  void _showFrame() {
    if (!_framed) _redraw(() => _framed = true);
  }

  bool _moveBy(ListMove move) {
    final layout = _layout;
    if (layout == null || _rows.order.isEmpty) return true;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    if (_tree && (move == ListMove.left || move == ListMove.right)) {
      if (!_toggle && !_shift) {
        _fold(open: (move == ListMove.right) != rtl);
      }
      return true;
    }
    final order = _rows.order;
    // Notes stand between the entries of a tree, and no key stops at them.
    final notes = order.length != _rows.length;
    final now = _focus == null
        ? null
        : notes
        ? order.indexOf(_focus!)
        : _rows.at(_focus);
    final page = _scroll.hasClients
        ? (_scroll.position.viewportDimension / layout.stride).floor() - 1
        : 1;
    final to = _navigator.move(
      move,
      current: now == -1 ? null : now,
      count: order.length,
      columns: _isGrid ? layout.columns : null,
      pageRows: page,
      rightToLeft: rtl,
    );
    if (to == null) return true;
    _showFrame();
    // Results are picked one at a time.
    final many = !_results;
    _select(
      _selection.moveTo(
        order,
        order[to],
        keep: many && _toggle,
        extend: many && _shift,
      ),
    );
    _revealFocused();
    return true;
  }

  /// Right opens a folder in place, and then goes into it. Left closes it, and
  /// then goes to the folder a row is in.
  void _fold({required bool open}) {
    final row = _rows.row(_focus);
    if (row == null) return;
    _showFrame();
    final isOpen = _state.tree.expanded.contains(row.path);
    void go(String? id) {
      if (id == null) return;
      _select(EntrySelection.only(id));
      _revealFocused();
    }

    if (open) {
      if (!row.isDir) return;
      if (!isOpen) return unawaited(_ctrl.expandNode(row.path));
      final next = _rows.at(row.id)! + 1;
      if (next < _rows.length &&
          _rows[next].file != null &&
          _rows[next].depth > row.depth) {
        go(_rows[next].id);
      }
    } else if (row.isDir && isOpen) {
      _ctrl.collapseNode(row.path);
    } else if (row.depth > 0) {
      go(row.folder);
    }
  }

  /// Any letter begins a search, with that letter in it.
  void _searchFor(String letter) {
    final text = '${_state.filter}$letter';
    _ctrl
      ..openSearchBox()
      ..setFilter(text);
    AppCommands.search.call(CommandScope(context, ref, pane: _pane));
    FocusManager.instance.applyFocusChangesIfNeeded();
    // A field that gets the keyboard selects what is in it, and the next letter
    // would then replace this one.
    void toEnd() {
      final field = ref
          .read(paneFilterFocusProvider(_pane))
          .context
          ?.findAncestorStateOfType<EditableTextState>();
      final now = field?.textEditingValue;
      if (now == null || now.text != text || now.selection.isCollapsed) return;
      field!.userUpdateTextEditingValue(
        now.copyWith(selection: TextSelection.collapsed(offset: text.length)),
        null,
      );
    }

    toEnd();
    _afterFrame(toEnd);
  }

  /// The menu of the selection, at the item with the keyboard, or without one
  /// that of the open folder.
  void _keyMenu() {
    final area = _areaBox;
    if (area == null) return;
    final picked = _selection;
    final id = picked.contains(_focus ?? '')
        ? _focus
        : picked.selected.firstOrNull;
    const corner = Offset(
      LinuxSizes.listInset + LinuxSizes.listIconStart,
      LinuxSizes.listInset,
    );
    if (id == null) return _openMenu(null, area.localToGlobal(corner));
    _reveal(_rows.at(id)!);
    final r = _layout!.rect(_rows.at(id)!).shift(Offset(0, -_offset));
    _openMenu(
      id,
      area.localToGlobal(
        Offset(
          (Directionality.of(context) == TextDirection.ltr
                  ? r.left + corner.dx
                  : r.right - corner.dx)
              .clamp(0, area.size.width),
          (r.top + corner.dy).clamp(0, area.size.height),
        ),
      ),
    );
  }
}

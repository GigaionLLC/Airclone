part of 'mac_columns.dart';

/// The mouse, fingers, the selection box, and the menus of rows and columns.
extension _Pointing on _MacColumnsState {
  /// Ends a rename because of a press elsewhere. False when the press belongs to
  /// the name box.
  bool _finishRename(Offset global) {
    if (_renaming == null) return true;
    if (textEditingHasFocus()) {
      final box = FocusManager.instance.primaryFocus?.context
          ?.findRenderObject();
      if (box is RenderBox &&
          (Offset.zero & box.size)
              .inflate(6)
              .contains(box.globalToLocal(global))) {
        return false;
      }
      // The box commits when it loses focus. Do that now, so that the press
      // works on the rows as they are after.
      _node.requestFocus();
      FocusManager.instance.applyFocusChangesIfNeeded();
    }
    if (_renaming != null) _redraw(() => _renaming = null);
    return true;
  }

  void _down(MacColumnState column, PointerDownEvent e, int? row) {
    if (_press != null || !_finishRename(e.position)) return;
    if (e.buttons == kBackMouseButton || e.buttons == kForwardMouseButton) {
      return; // The window handles these.
    }
    final view = _view;
    if (view == null) return;
    // A button in a column without rows keeps the keyboard to itself.
    _node.requestFocus();
    final wasDouble = _click;
    _stopWaiting();
    final folder = column.folder;
    final path = row == null ? null : column.listing!.paths[row];
    final finger = touchesScreen(e.kind) && e.buttons & kSecondaryButton == 0;
    if (finger) {
      if (_fingers && _halted) return;
      // It may be about to scroll, so it selects when lifted. By then another
      // tab may be in front, with a folder of that name too.
      _press = _Press(
        pointer: e.pointer,
        at: e.position,
        column: column,
        path: path,
        view: view,
        onUp: () {
          if (!identical(_view, view)) return;
          if (_fingers) return _tapped(folder, path);
          path == null ? view.clickEmpty(folder) : _ctrl.clickInColumns(path);
        },
      );
      return;
    }
    // On a Mac, Ctrl and a click is a right click.
    if (e.buttons == kSecondaryMouseButton ||
        _isMac && e.buttons == kPrimaryButton && _keys.isControlPressed) {
      _press = _Press(
        pointer: e.pointer,
        at: e.position,
        column: column,
        onUp: () => unawaited(_openMenu(folder, path, e.position, row: row)),
      );
      return;
    }
    if (e.buttons != kPrimaryButton) return;

    final from = e.localPosition + Offset(0, column.offset);
    if (path == null) {
      final before = view.state;
      final adds = (_toggle || _shift) && before.activeFolder == folder;
      final boxFrom = adds ? before.selection : EntrySelection.empty;
      if (!adds) view.clickEmpty(folder);
      _press = _Press(
        pointer: e.pointer,
        at: e.position,
        column: column,
        from: from,
        boxFrom: boxFrom,
      );
      return;
    }

    final file = column.listing!.rows![row!];
    final plain = !_toggle && !_shift;
    if (plain) {
      final again =
          wasDouble?.path == path &&
          e.timeStamp - wasDouble!.time <= kDoubleTapTimeout &&
          (e.position - wasDouble.at).distance <= 6;
      if (again) {
        // A folder is open since the first click.
        if (!file.isDir) _openFile(folder, file);
        return;
      }
      _click = (path: path, time: e.timeStamp, at: e.position);
    }

    final selection = view.state.selection;
    final wasSelected = selection.contains(path);
    final onName = _onName(column, file, from.dx);
    final toggle = _toggle;
    final extend = _shift;
    void pick() => _ctrl.clickInColumns(path, toggle: toggle, extend: extend);
    // A drag takes the whole selection, so only a release narrows it.
    final later = wasSelected && !extend;
    if (!later) pick();
    _press = _Press(
      pointer: e.pointer,
      at: e.position,
      column: column,
      path: path,
      from: from,
      // The room beside the name of an unselected row is blank: it draws a box.
      drags: wasSelected || onName,
      boxFrom: wasSelected || onName ? null : EntrySelection.empty,
      onUp: !later
          ? null
          : () {
              final only = selection.length == 1;
              if (!only || !plain) pick();
              if (only && plain && onName) _renameSoon(path);
            },
    );
  }

  /// A second click on the name of the selected row, too late for a double click.
  void _renameSoon(String path) {
    _slow = Timer(kDoubleTapTimeout, () {
      final now = _view?.state;
      if (mounted &&
          now != null &&
          now.selection.length == 1 &&
          now.isSelected(path) &&
          _node.hasPrimaryFocus) {
        _startRename();
      }
    });
  }

  bool _onName(MacColumnState column, RcloneFile file, double dx) {
    final width = column.area?.size.width ?? 0;
    final at = _rightToLeft ? width - dx : dx;
    final end =
        MacColumnRow.nameStart +
        macTextWidth(context, file.name, MacStyle.of(context).text(13));
    return at >= MacSizes.columnInset &&
        at <= math.min(end, width - MacColumnRow.nameEnd);
  }

  void _move(PointerMoveEvent e) {
    final press = _press;
    if (press == null || e.pointer != press.pointer) return;
    final far = (e.position - press.at).distance;
    if (touchesScreen(e.kind)) {
      if (far > fingerSlop(context)) _press = null;
      return;
    }
    if (far > 4) _stopWaiting();
    if (press.boxFrom == null) return;
    if (_box == null && far <= 4) return;
    final area = press.column.area;
    if (area == null || !press.column.mounted) return;
    _boxPointer = area.globalToLocal(e.position);
    _updateBox();
    _edge.at(_boxPointer, area.size);
  }

  void _up(PointerUpEvent e) {
    final press = _press;
    if (press == null || e.pointer != press.pointer) return;
    _press = null;
    if (_box != null) return _endBox();
    press.onUp?.call();
  }

  void _cancel(PointerCancelEvent e) {
    if (e.pointer != _press?.pointer) return;
    _press = null;
    _endBox();
  }

  /// The box stays in the column it was begun in: a selection is never in two.
  void _updateBox() {
    final press = _press;
    final column = press?.column;
    final area = column?.area;
    if (press?.from == null || area == null) return;
    final box = selectionBox(
      press!.from!,
      _boxPointer,
      area.size,
      Offset(0, column!.offset),
    );
    _redraw(() => _box = (column.folder, box));
    _view?.selectIn(
      column.folder,
      press.boxFrom!.box(
        column.pathsBetween(box.top, box.bottom),
        mode: _toggle
            ? BoxMode.toggle
            : _shift
            ? BoxMode.add
            : BoxMode.replace,
      ),
    );
  }

  void _endBox() {
    _edge.stop();
    if (_box != null && mounted) _redraw(() => _box = null);
  }

  /// A drag or a box is at an edge.
  void _scrollBy(Offset by) {
    if (_box case (final folder, _)) {
      _columns[folder]?.currentState?.scrollBy(by.dy);
      return;
    }
    _strip?.scrollBy(_rightToLeft ? -by.dx : by.dx);
    final at = _dropAt;
    if (at != null) _columnAt(at)?.$1.scrollBy(by.dy);
  }

  MacColumnStripState? get _strip => _strips[_ctrl.currentTab]?.currentState;

  // ── opening and menus ──────────────────────────────────────────────────────

  EntryLoc _locOf(String folder, RcloneFile file) {
    final listing = _view!.state.listings[folder]!;
    return EntryLoc(
      parentPath: folder,
      file: file,
      siblings: listing.files!,
      visibleSiblings: listing.rows!,
    );
  }

  void _openFile(String folder, RcloneFile file) => unawaited(
    Future.sync(
      () => AppCommands.openItem.call(
        CommandScope(context, ref, pane: _pane, clicked: _locOf(folder, file)),
      ),
    ),
  );

  /// The menu for the row [path] of [folder], which gets a ring and is not
  /// selected, or for the folder itself. That becomes the open one, so that what
  /// the menu puts there goes where it was asked for. There is no menu when what
  /// was pressed is gone by now. [row] tells two of one name apart.
  Future<void> _openMenu(
    String folder,
    String? path,
    Offset at, {
    int? row,
  }) async {
    final view = _view;
    if (view == null || !view.state.folders.contains(folder)) return;
    if (path == null) {
      view.clickEmpty(folder);
      return showMacMenu(
        context,
        MacMenu.folder,
        CommandScope(context, ref, pane: _pane, background: true),
        at: at,
      );
    }
    final listing = view.state.listings[folder];
    if (row == null || listing?.paths.elementAtOrNull(row) != path) {
      row = listing?.rowOf(path);
    }
    if (row == null) return;
    final scope = CommandScope(
      context,
      ref,
      pane: _pane,
      clicked: _locOf(folder, listing!.rows![row]),
    );
    if (!view.state.isSelected(path)) _redraw(() => _ringed = path);
    try {
      await showMacMenu(context, MacMenu.item, scope, at: at);
    } finally {
      if (mounted && _ringed == path) _redraw(() => _ringed = null);
    }
  }

  /// A finger rested where it went down, on a row or beside them.
  void _held(Offset at) {
    final press = _press;
    if (press == null || !identical(press.view, _view)) return;
    if (!_finishRename(at)) return;
    _press = null;
    unawaited(_openMenu(press.column.folder, press.path, at));
  }
}

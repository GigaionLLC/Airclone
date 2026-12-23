part of 'mac_file_area.dart';

/// Scrolling, the mouse, fingers, menus, and the selection box.
extension _Pointing on _MacFileAreaState {
  // ---- Scrolling ----

  double get _offset => _scroll.hasClients ? _scroll.offset : 0;

  /// From a point in the view to the same point in the scrolled area.
  Offset get _shifted =>
      _layout?.sideways ?? false ? Offset(_offset, 0) : Offset(0, _offset);

  RenderBox? get _areaBox =>
      _areaKey.currentContext?.findRenderObject() as RenderBox?;

  void _revealFocused() => _reveal(_at[_focus] ?? -1);

  void _reveal(int index) {
    final layout = _layout;
    if (index < 0 || layout == null || !_scroll.hasClients) return;
    final r = layout.rect(index);
    final p = _scroll.position;
    var to = p.pixels;
    if (layout.startOf(r) < to) {
      to = index < layout.lanes ? 0 : layout.startOf(r);
    } else if (layout.endOf(r) > to + p.viewportDimension) {
      to = layout.endOf(r) - p.viewportDimension;
    }
    to = to.clamp(0, p.maxScrollExtent);
    if (to != p.pixels) _scroll.jumpTo(to);
  }

  void _scrolled() {
    // A list can correct its own position while it is being laid out.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      return;
    }
    if (_rows.isNotEmpty && _laidOut == _place) {
      _offsets[_place] = _offset;
      _ctrl.rememberPlace(_ctrl.place.visit, scroll: _offset);
    }
    if (_box != null) _updateBox();
    _tellHead();
  }

  void _scrollBy(Offset by) {
    if (!_scroll.hasClients) return;
    final p = _scroll.position;
    final to = (p.pixels + (_layout?.sideways ?? false ? by.dx : by.dy)).clamp(
      0.0,
      p.maxScrollExtent,
    );
    if (to != p.pixels) p.jumpTo(to);
  }

  /// Keeps the same items on screen when their size or the width changes.
  void _setLayout(KitItemLayout next) {
    final old = _layout;
    final stayed = _laidOut == _place;
    if (_head != null) _afterFrame(_tellHead);
    _layout = next;
    _laidOut = _place;
    _drawn = _rows;
    _drawnIds = _ids;
    if (old == null || !stayed || !_scroll.hasClients || _rows.isEmpty) return;
    if (old.sameLinesAs(next)) return;
    final first = min(old.firstAt(_offset), _rows.length - 1);
    final to = first == 0 ? 0.0 : next.startOf(next.rect(first)) - next.lead;
    _afterFrame(() {
      if (!_scroll.hasClients) return;
      _scroll.jumpTo(to.clamp(0, _scroll.position.maxScrollExtent));
      if (_at[_renaming] case final i?) _reveal(i);
    });
  }

  /// Ctrl and the wheel make icons larger or smaller, and never change the view.
  /// In the strip of the gallery the plain wheel goes sideways.
  void _wheelTurned(PointerSignalEvent e) {
    if (e is! PointerScrollEvent) return;
    final by = e.scrollDelta.dy;
    if (!_toggle) _wheel = 0;
    final sizes = _toggle && _view == MacView.icons;
    if (by == 0 || !sizes && !(_layout?.sideways ?? false)) return;
    GestureBinding.instance.pointerSignalResolver.register(e, (_) {
      if (!sizes) return _scrollBy(Offset(by, 0));
      // Touchpads send many small steps.
      _wheel += by;
      if (_wheel.abs() < 20) return;
      final step = _wheel > 0 ? -8 : 8;
      _wheel = 0;
      _ctrl.setGridSize(_state.gridSize + step, most: MacIconSizeSlider.most);
    });
  }

  // ---- What is where ----

  /// The item at [content], in scrolled coordinates, and which part of it.
  /// Null on blank space, also between the icons.
  ({int i, _Part part})? _hit(Offset content) {
    final drawn = _laidOut == _place
        ? _layout?.indexAt(content, _drawn.length)
        : null;
    if (drawn == null || !_drawn[drawn].isEntry) return null;
    final row = _drawn[drawn];
    final i = _at[_drawnIds[drawn]];
    if (i == null) return null;
    // All of a row or of a cell is the item, for fingers and without columns.
    if (_compact || _fingers && !(_folds && row.isDir)) {
      return (i: i, part: _Part.item);
    }
    switch (_view!) {
      case MacView.list || MacView.results:
        final arrow = MacListRow.arrowStart(row);
        final name = MacListRow.nameStart(row);
        if (_folds &&
            row.isDir &&
            content.dx >= (_fingers ? 0 : arrow) &&
            content.dx < arrow + (_fingers ? 30 : MacSizes.arrowRoom)) {
          return (i: i, part: _Part.arrow);
        }
        final end = min(
          name +
              macTextWidth(
                context,
                _shown(row.file),
                MacStyle.of(context).rowText,
              ) +
              MacSizes.listCellPadding,
          MacSizes.listInset + _columns[MacListColumn.name]!,
        );
        final part = content.dx < arrow || content.dx >= end
            ? _Part.rest
            : content.dx >= name
            ? _Part.name
            : _Part.item;
        return (i: i, part: part);
      case MacView.icons:
        final parts = MacIconTile.partsOf(
          context,
          _layout!.rect(drawn),
          _shown(row.file),
          _icon,
        );
        if (parts.name.contains(content)) return (i: i, part: _Part.name);
        return parts.art.contains(content) ? (i: i, part: _Part.item) : null;
      case MacView.gallery:
        final name = content.dy > MacSizes.stripSquare + 16;
        return (i: i, part: name ? _Part.name : _Part.item);
    }
  }

  double get _icon => MacSizes.iconAt(_state.gridSize);

  /// The folder a drop at [content] goes into: one it is over, or the one that a
  /// folded-out row stands in. Null is the open folder.
  ({String id, String path})? _folderAt(Offset at) {
    final area = _areaBox;
    final body = _bodyKey.currentContext?.findRenderObject() as RenderBox?;
    if (area == null || body == null || _layout == null) return null;
    final local = area.globalToLocal(body.localToGlobal(at));
    if (!(Offset.zero & area.size).contains(local)) return null;
    if (_laidOut != _place) return null;
    final i = _layout!.indexAt(local + _shifted, _drawn.length);
    if (i == null) return null;
    final row = _drawn[i];
    if (row.isDir) return (id: row.path, path: row.path);
    return _folds && row.parentPath != _place.$3
        ? (id: row.parentPath, path: row.parentPath)
        : null;
  }

  // ---- Pointer ----

  bool _inNameBox(Offset global) {
    if (_renaming == null || !textEditingHasFocus()) return false;
    final box = FocusManager.instance.primaryFocus?.context?.findRenderObject();
    return box is RenderBox &&
        (Offset.zero & box.size).inflate(6).contains(box.globalToLocal(global));
  }

  /// Ends a rename because of a click elsewhere. False when the click belongs to
  /// the name box.
  bool _finishRename(Offset global) {
    if (_renaming == null) return true;
    if (_inNameBox(global)) return false;
    if (textEditingHasFocus()) {
      // The box commits when it loses focus. Do that now, so the click below
      // works on the list as it is after.
      _node.requestFocus();
      FocusManager.instance.applyFocusChangesIfNeeded();
    }
    if (_renaming != null) _redraw(() => _renaming = _typed = null);
    return true;
  }

  void _down(PointerDownEvent e) {
    _slowClick?.cancel();
    if (_press != null || _view == null) return;
    // Another folder or view is open and not on screen yet: the press was for
    // what is still seen.
    if (_laidOut != _place) return;
    // The window handles these for every region.
    if (e.buttons == kBackMouseButton || e.buttons == kForwardMouseButton) {
      return;
    }
    // The button of a pen is a right click.
    final finger = touchesScreen(e.kind) && e.buttons & kSecondaryButton == 0;
    final renaming = _renaming != null;
    if (finger ? _inNameBox(e.position) : !_finishRename(e.position)) return;
    final hadFocus = _node.hasPrimaryFocus && !renaming;
    // A finger can scroll the files without ending a rename.
    if (!finger || !renaming) _node.requestFocus();
    _typing.reset();
    _byKey = false;

    final content = e.localPosition + _shifted;
    final hit = _hit(content);
    final id = hit == null ? null : _ids[hit.i];
    final before = _selection;

    if (hit?.part == _Part.arrow && e.buttons == kPrimaryButton) {
      _forgetClick();
      final row = _rows[hit!.i];
      if (!finger) return _fold(row);
      if (_halted) return;
      _press = _Press(
        pointer: e.pointer,
        global: e.position,
        content: content,
        touch: true,
        onUp: () => _fold(row),
      );
      return;
    }

    if (finger && _fingers) return _fingerDown(e, id, content);
    if (finger) {
      // It may be about to scroll, so it selects when lifted.
      _press = _Press(
        pointer: e.pointer,
        global: e.position,
        content: content,
        id: id,
        touch: true,
        onUp: () {
          if (renaming) {
            _finishRename(e.position);
            _node.requestFocus();
          }
          if (id == null) return _select(_selection.clear());
          if (_isDoubleClick(id, e)) return _open(id);
          _select(EntrySelection.only(id));
        },
      );
      return;
    }

    // On a Mac, Ctrl and a click is a right click.
    final secondary =
        e.buttons == kSecondaryMouseButton ||
        touchesScreen(e.kind) ||
        _isMac && e.buttons == kPrimaryButton && _keys.isControlPressed;
    if (secondary) {
      _forgetClick();
      // An item that is not selected stays that way; it gets a ring.
      if (id == null) {
        _select(before.clear());
      } else if (!before.contains(id)) {
        _redraw(() => _ringed = id);
      }
      _press = _Press(
        pointer: e.pointer,
        global: e.position,
        content: content,
        id: id,
        menu: true,
      );
      return;
    }
    if (e.buttons != kPrimaryButton) return;

    final toggle = _toggle;
    final extend = _shift;
    if (id == null) {
      _forgetClick();
      if (!toggle && !extend) _select(before.clear());
      _press = _Press(
        pointer: e.pointer,
        global: e.position,
        content: content,
        boxFrom: toggle || extend ? before : _selection,
      );
      return;
    }
    if (toggle || extend) {
      _forgetClick();
    } else if (_isDoubleClick(id, e)) {
      return _open(id);
    }

    final wasSelected = before.contains(id);
    // The empty part of an unselected row is blank space for a drag.
    final onItem = wasSelected || hit!.part != _Part.rest;
    void pick() => _select(
      _selection.click(_entries, id, toggle: toggle, extend: extend),
      toggled: toggle && !extend ? id : null,
    );
    // Dragging takes the whole selection, so only a release narrows it.
    final later = wasSelected && !extend;
    if (!later) pick();
    // A click on the name of what is selected already renames it, if no second
    // one follows that opens it.
    final renames =
        hadFocus &&
        MacScope.read(context).windowActive &&
        _view != MacView.results &&
        wasSelected &&
        before.length == 1 &&
        hit!.part == _Part.name &&
        !toggle &&
        !extend;
    _press = _Press(
      pointer: e.pointer,
      global: e.position,
      content: content,
      id: id,
      drags: onItem,
      boxFrom: onItem || _view == MacView.results ? null : before,
      onUp: !later
          ? null
          : () {
              pick();
              if (renames) _slowClick = Timer(_doubleClick, _startRename);
            },
    );
  }

  static const _doubleClick = Duration(milliseconds: 500);

  void _move(PointerMoveEvent e) {
    final press = _press;
    if (press == null || e.pointer != press.pointer) return;
    final far = (e.position - press.global).distance;
    if (press.touch) {
      if (far > fingerSlop(context)) {
        _press = null;
        _forgetClick();
      }
      return;
    }
    _boxPointer = e.localPosition;
    if (_box == null) {
      if (press.boxFrom == null || far <= 4 || _rows.isEmpty) return;
      if (_view == MacView.results) return;
      _boxFrom = press.boxFrom!;
      _forgetClick();
    }
    _updateBox();
    _edge.at(e.localPosition, _areaBox?.size ?? Size.zero);
  }

  void _up(PointerUpEvent e) {
    final press = _press;
    if (press == null || e.pointer != press.pointer) return;
    _press = null;
    if (_box != null) return _endBox();
    press.onUp?.call();
    if (press.menu) _openMenu(press.id, e.position);
  }

  void _cancel(PointerCancelEvent e) {
    if (e.pointer != _press?.pointer) return;
    _press = null;
    if (_ringed != null) _redraw(() => _ringed = null);
    _endBox();
  }

  /// From the numbers of the rows, not from what is built: it holds over
  /// hundreds of rows that were scrolled past.
  void _updateBox() {
    final start = _press?.content;
    final layout = _layout;
    if (start == null || layout == null) return;
    final area = _areaBox?.size ?? Size.zero;
    final box = selectionBox(start, _boxPointer, area, _shifted);
    _redraw(() => _box = box);
    final inside = [
      for (final i in layout.inside(box, _rows.length))
        if (_rows[i].isEntry && _inBox(i, box)) _ids[i],
    ];
    _select(
      left: _toggle ? inside.where(_boxFrom.contains) : const [],
      _boxFrom.box(
        inside,
        mode: _toggle
            ? BoxMode.toggle
            : _shift
            ? BoxMode.add
            : BoxMode.replace,
      ),
    );
  }

  /// Between icons there is room for a box that touches none.
  bool _inBox(int i, Rect box) {
    if (_view != MacView.icons) return true;
    final cell = _layout!.rect(i);
    final parts = MacIconTile.partsOf(
      context,
      cell,
      _shown(_rows[i].file),
      _icon,
    );
    return parts.art.overlaps(box) || parts.name.overlaps(box);
  }

  void _endBox() {
    _edge.stop();
    if (_box == null) return;
    _box = null;
    if (mounted) _redraw();
  }

  /// Remembers this click and says whether it follows one on the same item.
  bool _isDoubleClick(String id, PointerDownEvent e) {
    final last = _click;
    _click = (id: id, time: e.timeStamp, at: e.position);
    if (last == null ||
        last.id != id ||
        e.timeStamp - last.time > _doubleClick ||
        (e.position - last.at).distance >
            (touchesScreen(e.kind) ? kDoubleTapSlop : 6)) {
      return false;
    }
    _forgetClick();
    return true;
  }

  void _forgetClick() {
    _click = null;
    _slowClick?.cancel();
  }

  void _touchMenu(LongPressStartDetails d) {
    if (_fingers) {
      _held(d.globalPosition);
      return;
    }
    if (_view == null || !_finishRename(d.globalPosition)) return;
    _press = null;
    final hit = _hit(d.localPosition + _shifted);
    _openMenu(hit == null ? null : _ids[hit.i], d.globalPosition);
  }

  // ---- What it is about ----

  EntryLoc _locOf(int i) {
    final s = _state;
    final row = _rows[i];
    if (_view == MacView.results) {
      final hit = s.search.hits.firstWhere(
        (h) => h.absPath == row.path && h.entry.isDir == row.isDir,
      );
      return searchHitLoc(ref, _pane, hit);
    }
    return EntryLoc(
      parentPath: row.parentPath,
      file: row.file,
      siblings: s.childrenOf(row.parentPath) ?? const [],
      visibleSiblings: [
        for (final r in _rows)
          if (r.isEntry && r.parentPath == row.parentPath) r.file,
      ],
    );
  }

  CommandScope _scopeOf(int? i) => CommandScope(
    context,
    ref,
    pane: _pane,
    clicked: i == null ? null : _locOf(i),
    background: i == null,
  );

  void _open(String id) {
    if (_at[id] case final i?) AppCommands.openItem.call(_scopeOf(i));
  }

  /// The menu of an item, which keeps its ring until the menu has closed, or
  /// that of the folder.
  void _openMenu(String? id, Offset at) {
    final i = _at[id];
    if (_state.remote == null || id != null && i == null) return;
    final ring = i != null && !_isSelected(_state, _rows[i]) ? id : null;
    _redraw(() => _ringed = ring);
    unawaited(
      showMacMenu(
        context,
        i == null ? MacMenu.folder : MacMenu.item,
        _scopeOf(i),
        at: at,
      ).whenComplete(() {
        if (mounted && ring != null && _ringed == ring) {
          _redraw(() => _ringed = null);
        }
      }),
    );
  }
}

part of 'explorer_file_area.dart';

/// Scrolling, the mouse, fingers, and the selection box.
extension _Pointing on _ExplorerFileAreaState {
  // ---- Scrolling ----

  double get _offset => _scroll.hasClients ? _scroll.offset : 0;

  /// From a point in the view to the same point in the scrolled area.
  Offset get _shifted => _layout?.sideways ?? false
      ? Offset(_offset, 0)
      : Offset(
          _details && !_compact && _across.hasClients ? _across.offset : 0,
          _offset,
        );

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

  // The list can correct its own position while it is being laid out.
  bool get _layingOut =>
      SchedulerBinding.instance.schedulerPhase ==
      SchedulerPhase.persistentCallbacks;

  void _scrolled() {
    if (_layingOut) return;
    if (_ids.isNotEmpty) {
      _offsets[_place] = (_view, _offset);
      _ctrl.rememberPlace(_ctrl.place.visit, scroll: _offset);
    }
    _updateHover();
    if (_box != null) _updateBox();
  }

  /// The rows or the titles moved sideways, so the others follow.
  void _slid(ScrollController moved, ScrollController other) {
    if (_layingOut) return;
    final at = moved.offset;
    _across.start = _titles.start = at;
    if (other.hasClients && other.offset != at) other.jumpTo(at);
    _updateHover();
    if (_box != null) _updateBox();
  }

  void _scrollBy(Offset by) {
    void move(ScrollController c, double by) {
      if (by == 0 || !c.hasClients) return;
      final p = c.position;
      final to = (p.pixels + by).clamp(0.0, p.maxScrollExtent);
      if (to != p.pixels) c.jumpTo(to);
    }

    move(_scroll, _layout?.sideways ?? false ? by.dx : by.dy);
    if (_details || _inTree) move(_across, by.dx);
  }

  /// Keeps the same items on screen when the view or the width changes.
  void _setLayout(KitItemLayout next) {
    final old = _layout;
    final stayed = _laidOut == _place;
    _layout = next;
    _laidOut = _place;
    final moved = !identical(_drawnIds, _ids);
    _drawn = _files;
    _drawnIds = _ids;
    final keepPicked = _keepPicked;
    _keepPicked = false;
    // Another item may lie under the pointer now, though it has not moved.
    if (moved || old == null || !old.sameLinesAs(next)) {
      _afterFrame(_updateHover);
    }
    if (old == null || !stayed || !_scroll.hasClients || _ids.isEmpty) return;
    if (old.sameLinesAs(next)) return;
    final first = math.min(old.firstAt(_offset), _ids.length - 1);
    final to = first == 0 ? 0.0 : next.startOf(next.rect(first)) - next.lead;
    _scroll.start = to; // for a view that scrolls the other way
    _afterFrame(() {
      if (!_scroll.hasClients) return;
      _scroll.jumpTo(to.clamp(0, _scroll.position.maxScrollExtent));
      if (keepPicked) {
        _reveal(_files.indexWhere((f) => _state.isSelected(f.name)));
      }
      if (_at[_renaming] case final i?) _reveal(i);
    });
  }

  /// Ctrl and the wheel step through the views, larger when rolled forward. In
  /// List the plain wheel goes sideways, the only way there is to go.
  void _wheelTurned(PointerSignalEvent e) {
    if (e is! PointerScrollEvent) return;
    final by = e.scrollDelta.dy;
    if (!_toggle) _wheel = 0;
    if (by == 0 || !(_toggle || (_layout?.sideways ?? false))) return;
    GestureBinding.instance.pointerSignalResolver.register(e, (_) {
      if (!_toggle) return _scrollBy(Offset(by, 0));
      // Touchpads send many small steps.
      _wheel += by;
      if (_wheel.abs() < 50) return;
      final to = _view.step(_wheel.sign.toInt());
      _wheel = 0;
      _activate();
      if (to == null) return;
      _keepPicked = true;
      _views.choose(_pane, to);
    });
  }

  void _updateHover() {
    final p = _pointer;
    final area = _areaBox;
    final at = p == null || area == null || !area.hasSize
        ? null
        : area.globalToLocal(p);
    final next = at == null ? null : _itemAt(at);
    final heading = at == null ? null : _headingAt(at + _shifted);
    if ((next != _hover || heading != _hoverHeading) && mounted) {
      _redraw(() {
        _hover = next;
        _hoverHeading = heading;
      });
    }
  }

  /// The heading of a group at a place in the scrolled area.
  int? _headingAt(Offset content) => switch (_layout) {
    final ExplorerGroupsLayout l when _flat => l.headAt(content),
    _ => null,
  };

  /// The item drawn at [local], as it is among [_files] now. Null when it has
  /// gone meanwhile.
  int? _itemAt(Offset local) {
    if (!_flat || _laidOut != _place) return null;
    final drawn = _layout?.indexAt(local + _shifted, _drawnIds.length);
    return drawn == null ? null : _stillAt(drawn);
  }

  int? _stillAt(int drawn) {
    final i = _at[_drawnIds[drawn]];
    // A folder can have been replaced by a file.
    return i != null && _files[i].isDir == _drawn[drawn].isDir ? i : null;
  }

  /// Scrolls by itself while a drag or a selection box is near an edge.
  void _edgeScroll(Offset at) => _edge.at(at, _areaBox?.size ?? Size.zero);

  RenderBox? get _areaBox =>
      _areaKey.currentContext?.findRenderObject() as RenderBox?;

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
    if (_renaming != null) _redraw(() => _renaming = null);
    return true;
  }

  void _down(PointerDownEvent e) {
    if (_press != null) return;
    if (e.pointer == _onCorner) {
      _forgetClick();
      _halting = _halted;
      _finishRename(e.position);
      return;
    }
    if (e.buttons == kBackMouseButton || e.buttons == kForwardMouseButton) {
      return; // The window handles these for every region.
    }
    if (e.buttons == kMiddleMouseButton) {
      if (!_finishRename(e.position)) return;
      final i = _itemAt(e.localPosition);
      if (i == null || !_files[i].isDir) return;
      final path = joinPath(_state.path, _files[i].name);
      _press = _Press(
        pointer: e.pointer,
        global: e.position,
        content: e.localPosition + _shifted,
        id: _ids[i],
        onUp: () => _openBehind(path),
      );
      return;
    }
    if (e.pointer == _onBox) {
      _forgetClick();
      if (!_finishRename(e.position)) return;
      _node.requestFocus();
      _typing.reset();
      if (_itemAt(e.localPosition) case final i?) {
        final id = _ids[i];
        _select(_selection.click(_ids, id, toggle: true), toggled: id);
      }
      return;
    }
    // The button of a pen is a right click.
    final finger = touchesScreen(e.kind) && e.buttons & kSecondaryButton == 0;
    final renaming = _renaming != null;
    if (finger ? _inNameBox(e.position) : !_finishRename(e.position)) return;
    // A finger can scroll the files without ending a rename.
    if (!finger || !renaming) _node.requestFocus();
    _typing.reset();
    if (_ring) _redraw(() => _ring = false);

    final index = _itemAt(e.localPosition);
    final content = e.localPosition + _shifted;
    final id = index == null ? null : _ids[index];
    final before = _selection;
    final heading = id != null || _groups.isEmpty
        ? null
        : switch (_headingAt(content)) {
            final g? => _groups[g].title,
            null => null,
          };

    if (finger) {
      _halting = _halted;
      if (_halting) return _forgetClick();
      // A finger may be about to scroll, so it selects when lifted.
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
            if (_fingers) return;
          }
          if (heading != null) {
            return _fold(heading, !_folded.contains(heading));
          }
          if (_fingers || _picking) return _tapped(id);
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
        isAppleKeys && e.buttons == kPrimaryButton && _keys.isControlPressed;
    if (secondary) {
      _forgetClick();
      _select(id == null ? before.clear() : before.forMenu(id));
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
    if (heading != null) {
      final arrow = _layout!.inset.dx + ExplorerGroupHeading.arrow;
      final twice = !toggle && !extend && _isDoubleClick('\u0000$heading', e);
      if (content.dx < arrow || twice) {
        if (content.dx < arrow) _forgetClick();
        return _fold(heading, !_folded.contains(heading));
      }
      // This one unfolds it, and a second one is not to fold it again.
      if (_folded.contains(heading)) _forgetClick();
      return _selectGroup(heading, toggle: toggle, extend: extend);
    }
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
    // In Details the room beside the name of an unselected row acts as blank
    // space for a drag: it draws a box.
    final onItem =
        wasSelected ||
        !_details ||
        _compact ||
        content.dx - (_boxes ? ExplorerFileItem.boxRoom : 0) <
            explorerNameEnd(
              context,
              _nameOf(_files[index!], _state),
              ref
                  .read(explorerColumnsProvider(_pane))
                  .fit(ExplorerColumns.roomIn(_width))[ExplorerColumn.name]!,
            );
    void pick() => _select(
      _selection.click(_ids, id, toggle: toggle, extend: extend),
      toggled: toggle && !extend ? id : null,
    );
    // Dragging takes the whole selection, so only a release narrows it.
    final later = wasSelected && !extend;
    if (!later) pick();
    _press = _Press(
      pointer: e.pointer,
      global: e.position,
      content: content,
      id: id,
      drags: onItem,
      boxFrom: onItem ? null : before,
      onUp: later ? pick : null,
    );
  }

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
      if (press.boxFrom == null || far <= 4 || _ids.isEmpty) return;
      _boxFrom = press.boxFrom!;
      _forgetClick();
    }
    _updateBox();
    _edgeScroll(e.localPosition);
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
    _endBox();
  }

  void _updateBox() {
    final start = _press?.content;
    final layout = _layout;
    if (start == null || layout == null) return;
    final area = _areaBox?.size ?? Size.zero;
    final box = selectionBox(start, _boxPointer, area, _shifted);
    _redraw(() => _box = box);
    _select(
      _boxFrom.box(
        [
          for (final drawn in layout.inside(box, _drawnIds.length))
            if (_stillAt(drawn) case final i?) _ids[i],
        ],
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
        e.timeStamp - last.time > const Duration(milliseconds: 500) ||
        (e.position - last.at).distance >
            (touchesScreen(e.kind) ? kDoubleTapSlop : 6)) {
      return false;
    }
    _forgetClick();
    return true;
  }

  void _forgetClick() => _click = null;

  EntryLoc _locOf(int index) => EntryLoc(
    parentPath: _state.path,
    file: _files[index],
    siblings: _state.entries,
    visibleSiblings: _files,
  );

  void _open(String id) {
    final i = _at[id];
    if (i == null) return;
    _files[i].isDir ? _ctrl.enterDir(_files[i]) : _openFile(_locOf(i));
  }

  void _openFile(EntryLoc loc) {
    final w = _window;
    openFileEntry(w.context, _state, loc, ref: w.ref, index: _pane);
  }

  /// Opens a folder in a tab behind this one.
  void _openBehind(String path) {
    if (!ref.read(windowTabsProvider).enabled) return;
    ref
        .read(windowTabsProvider.notifier)
        .openNew(remote: _state.remote, path: path, background: true);
  }

  /// A press on the box of an item, which [_down] hears of next.
  void _pressedBox(PointerDownEvent e) {
    if (e.buttons == kPrimaryButton && !touchesScreen(e.kind)) {
      _onBox = e.pointer;
    }
  }

  /// The box over all of them.
  void _checkAll() {
    _node.requestFocus();
    if (_state.hasSelection) return _ctrl.clearSelection();
    _flat ? _select(_selection.selectAll(_ids)) : _ctrl.selectAll();
  }

  /// The menu of an entry of the tree or of the search results.
  void _itemMenu(EntryLoc item, Offset at) => _fingers
      ? showExplorerCompactItemMenu(context, ref, pane: _pane, item: item)
      : widget.onItemMenu(item, at);

  void _openMenu(String? id, Offset global) {
    if (_state.remote == null) return;
    if (id == null) return widget.onFolderMenu(global);
    if (_at[id] case final i?) widget.onItemMenu(_locOf(i), global);
  }

  bool _scrollChanged(ScrollNotification n) {
    if (n is ScrollEndNotification) {
      // Told while the finger that stops them goes down, before [_down].
      _halted = true;
      scheduleMicrotask(() => _halted = false);
    }
    return false;
  }

  /// A finger in one narrow column opens the item, and in any form while some are
  /// picked picks it as well. Beside the items it does nothing, for that is where one
  /// misses.
  void _tapped(String? id) {
    if (id == null) return;
    _state.hasSelection ? _pickToo(id) : _open(id);
  }

  void _pickToo(String id) {
    _pickMode = true;
    _select(_selection.click(_ids, id, toggle: true), toggled: id);
  }

  /// The menu button of an item, which is there under fingers only.
  void _cornerMenu(String id, Offset at) {
    if (_halting || !_seen || !_at.containsKey(id)) return;
    _node.requestFocus();
    _select(_selection.forMenu(id));
    _openMenu(id, at);
  }

  void _touchMenu(LongPressStartDetails d) {
    if (_halting || !_seen || !_finishRename(d.globalPosition)) return;
    // What the finger went down on, which may have moved away from under it.
    final pressed = _press?.id;
    _press = null;
    final i = pressed == null ? _itemAt(d.localPosition) : _at[pressed];
    if (pressed != null && i == null) return;
    if (_touch && i != null) {
      HapticFeedback.selectionClick();
      if (!_state.isSelected(_files[i].name)) {
        if (_picking) return _pickToo(_ids[i]);
        // The folder one came back from is selected, and was not picked.
        _pickMode = true;
        return _select(EntrySelection.only(_ids[i]));
      }
      return _redraw(() => _pickMode = true);
    }
    if (_fingers) return;
    if (i != null) _select(_selection.forMenu(_ids[i]));
    _openMenu(i == null ? null : _ids[i], d.globalPosition);
  }
}

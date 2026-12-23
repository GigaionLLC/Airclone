part of 'linux_file_area.dart';

/// Scrolling, the mouse, fingers, and the selection box.
extension _Pointing on _LinuxFileAreaState {
  // ---- Scrolling ----

  double get _offset => _scroll.hasClients ? _scroll.offset : 0;

  RenderBox? get _areaBox =>
      _areaKey.currentContext?.findRenderObject() as RenderBox?;

  void _revealFocused() => _reveal(_rows.at(_focus) ?? -1);

  void _reveal(int index) {
    final layout = _layout;
    if (index < 0 || layout == null || !_scroll.hasClients) return;
    final r = layout.rect(index);
    final p = _scroll.position;
    var to = p.pixels;
    if (r.top - layout.top < to) {
      to = index < layout.columns
          ? 0
          : math.min(to, r.top - LinuxSizes.tileGap);
    }
    // Not under the pill either.
    final end = r.bottom + LinuxStyle.of(context).size.filesEnd;
    if (end > to + p.viewportDimension) {
      to = math.min(end - p.viewportDimension, r.top);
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
    if (_rows.isNotEmpty && !linuxSearching(_state)) {
      _ctrl.rememberPlace(_ctrl.place.visit, scroll: _offset);
    }
    _updateHover();
    if (_box != null) _updateBox();
    // Other items came under the files that are held, and nothing opens while
    // they go by.
    if (_dropAt case final at?) {
      _stopHolding();
      _dragOver(_dragged, at);
    }
  }

  void _scrollBy(Offset by) {
    if (by.dy == 0 || !_scroll.hasClients) return;
    final p = _scroll.position;
    final to = (p.pixels + by.dy).clamp(0.0, p.maxScrollExtent);
    if (to != p.pixels) _scroll.jumpTo(to);
  }

  /// Keeps the same items on screen when the view, the size of the icons or the
  /// width changes, and the one with the keyboard above all if it was there.
  void _setLayout(LinuxItemsLayout next, double height) {
    final old = _layout;
    final stayed = _laidOut == _place;
    _layout = next;
    _laidOut = _place;
    if (old == null || !stayed || !_scroll.hasClients || _rows.isEmpty) return;
    if (old.sameLinesAs(next)) return;
    final focus = _rows.at(_focus);
    final wasAt = focus == null ? null : old.rect(focus);
    final seen =
        wasAt != null && wasAt.bottom > _offset && wasAt.top < _offset + height;
    final first = math.min(old.firstAt(_offset), _rows.length - 1);
    final to = seen
        // Where on the screen it was.
        ? next.rect(focus!).center.dy - (wasAt.center.dy - _offset)
        : first == 0
        ? 0.0
        : next.rect(first).top - next.top;
    _afterFrame(() {
      if (!_scroll.hasClients) return;
      _scroll.jumpTo(to.clamp(0, _scroll.position.maxScrollExtent));
      if (seen) _revealFocused();
    });
  }

  /// Ctrl and the wheel change the size, larger when rolled forward, and never
  /// the view.
  void _wheelTurned(PointerSignalEvent e) {
    if (e is! PointerScrollEvent) return;
    final by = e.scrollDelta.dy;
    if (!_toggle) _wheel = 0;
    if (by == 0 || !_toggle) return;
    GestureBinding.instance.pointerSignalResolver.register(e, (_) {
      // Touchpads send many small steps.
      _wheel += by;
      if (_wheel.abs() < 50) return;
      final size = _wheel < 0
          ? MoreCommands.iconsLarger
          : MoreCommands.iconsSmaller;
      _wheel = 0;
      _activate();
      size.call(CommandScope(context, ref, pane: _pane));
    });
  }

  void _updateHover() {
    final p = _pointer.value;
    _hover.value = p == null || _box != null ? null : _itemAt(p);
  }

  /// The item at a point of the view, unless there is none, or only a note.
  int? _itemAt(Offset local) {
    final i = _layout?.indexAt(local.translate(0, _offset), _rows.length);
    return i == null || i >= _rows.length || _rows[i].file == null ? null : i;
  }

  /// Whether [content], a point in the scrolled files, is on the arrow of row
  /// [i]. It is a little larger than it looks.
  bool _onArrow(int i, Offset content) {
    final list = _list;
    final row = _rows[i];
    if (!_tree || list == null || !row.isDir) return false;
    final r = _layout!.rect(i);
    final x = Directionality.of(context) == TextDirection.ltr
        ? content.dx - r.left
        : r.right - content.dx;
    final at = list.arrowAt(row.depth);
    return x >= at - LinuxSizes.listIconStart &&
        x < at + LinuxSizes.arrow + LinuxSizes.pillInset;
  }

  /// Whether [content] is on the button that opens the menu of row [i].
  bool _onMenu(int i, Offset content) {
    final wide = _list?.menu ?? 0;
    if (wide == 0) return false;
    final r = _layout!.rect(i);
    return Directionality.of(context) == TextDirection.ltr
        ? content.dx >= r.right - wide
        : content.dx < r.left + wide;
  }

  // ---- Pointer ----

  void _down(PointerDownEvent e) {
    if (_press != null || _state.remote == null) return;
    if (ref.read(linuxLastPressProvider)._ledHere(ref, _pane, e)) return;
    if (e.buttons == kBackMouseButton || e.buttons == kForwardMouseButton) {
      return; // The window handles these everywhere.
    }
    final content = e.localPosition.translate(0, _offset);
    final index = _itemAt(e.localPosition);
    final id = index == null ? null : _rows[index].id;
    _finger = touchesScreen(e.kind) ? (place: _place, id: id) : null;
    if (e.buttons == kMiddleMouseButton) {
      if (index == null || !_rows[index].isDir) return;
      final path = _rows[index].path;
      _press = _Press(
        e,
        content: content,
        id: id,
        onUp: () => _openBehind(path),
      );
      return;
    }
    _node.requestFocus();
    if (_framed) _redraw(() => _framed = false);
    if (index != null &&
        e.buttons & kPrimaryButton != 0 &&
        _onArrow(index, content)) {
      _click = null;
      final path = _rows[index].path;
      void fold() => unawaited(_ctrl.toggleExpand(path));
      if (!touchesScreen(e.kind)) return fold();
      _press = _Press(e, content: content, id: id, touch: true, onUp: fold);
      return;
    }
    if (index != null &&
        e.buttons & kPrimaryButton != 0 &&
        _onMenu(index, content)) {
      _click = null;
      _press = _Press(
        e,
        content: content,
        id: id,
        touch: touchesScreen(e.kind),
        onUp: () => _menuOfRow(id!, e.position),
      );
      return;
    }
    // The button of a pen is a right click, and so is Ctrl and a click with an
    // Apple keyboard.
    final secondary =
        e.buttons & kSecondaryButton != 0 ||
        isAppleKeys &&
            e.buttons == kPrimaryButton &&
            HardwareKeyboard.instance.isControlPressed;
    final before = _selection;
    if (secondary) {
      _click = null;
      // Beside the items the selection stays: the menu is about the folder.
      if (id != null) _select(before.forMenu(id), says: false);
      _press = _Press(
        e,
        content: content,
        id: id,
        onUp: () => _openMenu(id, e.position),
      );
      return;
    }
    if (touchesScreen(e.kind)) {
      // A finger may be about to scroll, so it does things when lifted.
      _press = _Press(
        e,
        content: content,
        id: id,
        touch: true,
        onUp: () => _tapped(id, e),
      );
      return;
    }
    if (e.buttons != kPrimaryButton) return;

    final many = !_results;
    final toggle = many && _toggle;
    final extend = many && _shift;
    if (id == null) {
      _click = null;
      if (!toggle && !extend) _select(before.clear());
      _press = _Press(
        e,
        content: content,
        boxFrom: many ? (toggle || extend ? before : _selection) : null,
      );
      return;
    }
    if (toggle || extend) {
      _click = null;
    } else if (_isDoubleClick(id, e)) {
      return _open(id);
    }
    void pick() => _select(
      _selection.click(_rows.order, id, toggle: toggle, extend: extend),
      toggled: toggle && !extend ? id : null,
    );
    // Dragging takes the whole selection, so only a release narrows it.
    final later = before.contains(id) && !extend;
    if (!later) pick();
    _press = _Press(
      e,
      content: content,
      id: id,
      drags: true,
      onUp: later ? pick : null,
    );
  }

  void _move(PointerMoveEvent e) {
    _pointer.value = e.localPosition;
    final press = _press;
    if (press == null || e.pointer != press.pointer) return;
    final far = (e.position - press.global).distance;
    if (press.touch) {
      if (far > fingerSlop(context)) _press = _click = null;
      return;
    }
    if (_box == null) {
      if (press.boxFrom == null || far <= 4 || _rows.isEmpty) return;
      _boxFrom = press.boxFrom!;
      _click = null;
    }
    _boxPointer = e.localPosition;
    _updateBox();
    _edge.at(e.localPosition, _areaBox?.size ?? Size.zero);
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

  void _updateBox() {
    final start = _press?.content;
    final layout = _layout;
    if (start == null || layout == null) return;
    final box = selectionBox(
      start,
      _boxPointer,
      _areaBox?.size ?? Size.zero,
      Offset(0, _offset),
    );
    _redraw(() => _box = box);
    _hover.value = null;
    _select(
      _boxFrom.box([
        for (final i in layout.inside(box, _rows.length))
          if (_rows[i].file != null) _rows[i].id,
      ], mode: _toggle || _shift ? BoxMode.add : BoxMode.replace),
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
        e.timeStamp - last.time > _doubleClick ||
        (e.position - last.at).distance >
            (touchesScreen(e.kind) ? kDoubleTapSlop : 6)) {
      return false;
    }
    _click = null;
    return true;
  }

  // ---- What it does ----

  EntryLoc _locOf(LinuxRow row) {
    final s = _state;
    if (row.hit case final hit?) return searchHitLoc(ref, _pane, hit);
    if (row.tree case final tree?) return treeLoc(s, tree);
    return EntryLoc(
      parentPath: s.path,
      file: row.file!,
      siblings: s.entries,
      visibleSiblings: s.visibleEntries,
    );
  }

  /// The same as Enter.
  void _open(String id) {
    final row = _rows.row(id);
    if (row == null) return;
    AppCommands.openItem.call(
      CommandScope(context, ref, pane: _pane, clicked: _locOf(row)),
    );
  }

  /// Opens a folder in a tab behind this one.
  void _openBehind(String path) {
    if (!ref.read(windowTabsProvider).enabled) return;
    ref
        .read(windowTabsProvider.notifier)
        .openNew(remote: _state.remote, path: path, background: true);
  }

  void _openMenu(String? id, Offset at) {
    final row = _rows.row(id);
    // It went away under the finger: then not the menu of the folder instead.
    if (id != null && row == null) return;
    showLinuxMenu(
      context,
      row == null ? LinuxMenu.empty : LinuxMenu.item,
      CommandScope(
        context,
        ref,
        pane: _pane,
        clicked: row == null ? null : _locOf(row),
        background: row == null,
      ),
      at: at,
    );
  }

  /// The menu of the row that has [id], from the button at its end. With a mouse
  /// it is the same as a right click. A finger selects nothing by it: that would
  /// begin a selection which the next taps add to.
  void _menuOfRow(String id, Offset at) {
    if (_input == LinuxInput.mouse) {
      _select(_selection.forMenu(id), says: false);
    }
    _openMenu(id, at);
  }

  void _rowMenuOf(int i) {
    final r = _layout?.rect(i).shift(Offset(0, -_offset));
    final area = _areaBox;
    if (r == null || area == null || i >= _rows.length) return;
    _menuOfRow(_rows[i].id, area.localToGlobal(r.center));
  }

  /// Where things are sized for fingers a tap opens, or picks one more while
  /// some are picked. On the screen of a computer it is a click.
  void _tapped(String? id, PointerDownEvent e) {
    if (_input == LinuxInput.mouse) {
      if (id == null) return _select(_selection.clear());
      if (_isDoubleClick(id, e)) return _open(id);
      return _select(EntrySelection.only(id));
    }
    if (id == null) return;
    linuxPicking(ref, _pane)
        ? _select(_selection.click(_rows.order, id, toggle: true), toggled: id)
        : _open(id);
  }

  void _heldDown(LongPressStartDetails d) {
    _press = _click = null;
    // The files can have changed while it was held.
    final began = _finger;
    _finger = null;
    if (began == null || began.place != _placeOf(_state)) return;
    final id = began.id;
    if (id != null && !_rows.has(id)) return;
    // Results are taken one at a time, so there it is the menu.
    if (_input != LinuxInput.mouse && id != null && !_results) {
      HapticFeedback.selectionClick();
      if (!_selection.contains(id)) {
        _select(_selection.click(_rows.order, id, toggle: true), toggled: id);
      }
      return;
    }
    if (id != null) _select(_selection.forMenu(id), says: false);
    _openMenu(id, d.globalPosition);
  }
}

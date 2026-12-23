part of 'linux_file_area.dart';

/// Dragging files out and in.
extension _Dragging on _LinuxFileAreaState {
  /// What a drag from the pressed item carries: all that is selected, each from
  /// the folder it is in, or an item that is not selected alone.
  PaneDragData? _startDrag() {
    final row = _rows.row(_press?.id);
    _press = _click = null;
    final remote = _state.remote;
    if (row == null || remote == null) return null;
    final picked = _selection.selected;
    final taken = [
      if (picked.contains(row.id))
        for (final r in _rows.all)
          if (r.file != null && picked.contains(r.id)) r,
    ];
    if (taken.isEmpty) taken.add(row);
    if (row.tree case final pressed?) {
      return dragOf(remote, pressed, [for (final r in taken) r.tree!]);
    }
    return PaneDragData(remote, row.folder, [for (final r in taken) r.file!]);
  }

  /// A drag of [files], or of files from another app when null, is at [at] in the
  /// pane, which is more than its files: titles and notices are over them.
  void _dragOver(PaneDragData? files, Offset at) {
    final before = identical(_dragged, files) ? _lastDrop : null;
    _dragged = files;
    _dragSeen = true;
    if (_areaBox case final area?) _edge.at(_inFiles(at), area.size);
    if (_openedAt case final from? when (at - from).distance > 8) {
      _openedAt = null;
    }
    final target = _targetAt(files, at);
    _keyLetGo(before, target);
    _lastDrop = target;
    _holdOver(target);
    if (target != _drop || at != _dropAt) {
      _redraw(() {
        _drop = target;
        _dropAt = at;
      });
    }
  }

  void _dragLeft() {
    _edge.stop();
    _stopHolding();
    _openedAt = null;
    if (_drop == null && _dropAt == null) return;
    _redraw(() => _drop = _dropAt = null);
  }

  /// [at] of the pane as a point of the files.
  Offset _inFiles(Offset at) {
    final area = _areaBox;
    final pane = _paneKey.currentContext?.findRenderObject();
    if (area == null || pane is! RenderBox) return at;
    return at - area.localToGlobal(Offset.zero, ancestor: pane);
  }

  KitDropTarget? _targetAt(PaneDragData? files, Offset at) {
    final s = _state;
    if (s.remote == null) return null;
    // The gallery takes drops by itself, but not while it has a message instead.
    if (_isMediaNow && linuxFolderState(s) == LinuxFolderState.shown) {
      return null;
    }
    final inFiles = _inFiles(at);
    final onFiles = _areaBox?.size.contains(inFiles) ?? false;
    // Until it moves, what came under the pointer was not aimed at.
    final i = _openedAt == null && onFiles ? _itemAt(inFiles) : null;
    final row = i == null || !_rows[i].isDir ? null : _rows[i];
    // Results are from many folders: there is no "here" between them.
    if (row == null && _results) return null;
    return _targetIn(files, s.remote!, row?.path ?? s.path, row?.id);
  }

  KitDropTarget? _targetIn(
    PaneDragData? files,
    Remote remote,
    String path,
    String? item,
  ) {
    final place = KitPlace(
      kind: KitPlaceKind.folder,
      remote: remote,
      path: path,
      label: '',
    );
    return dropTargetFor(
      files,
      place,
      item: item,
      movesItself: () =>
          ref.read(remoteFeaturesProvider(remote.fs)).valueOrNull?['Move'] ==
          true,
      sameDisk: (files) => onSameDisk(ref, files, place),
    );
  }

  /// Which disk something is on can be known only after files came over the pane.
  /// The label changes with it, and is still about the folder it was about.
  void _diskKnown() {
    if ((_drop, _dragged) case (final drop?, final files?)) {
      final now = _targetIn(files, drop.remote, drop.path, drop.item);
      _lastDrop = now;
      if (now != drop) _redraw(() => _drop = now);
    }
  }

  /// A key changes what the drop would do, and the label says so at once.
  bool _heldKeyChanged(KeyEvent _) {
    if (_dropAt case final at?) _dragOver(_dragged, at);
    return false;
  }

  /// A hand leaves the key and the button at the same moment, and the system
  /// tells of the button last. What the label said until then still counts.
  void _keyLetGo(KitDropTarget? was, KitDropTarget? now) {
    if (was == now) return;
    _beforeKey?.cancel();
    _saidWithKey = null;
    if (was == null || was.moves == now?.moves) return;
    if (was.remote != now?.remote || was.path != now?.path) return;
    final keys = dragModifiers();
    if (keys.ctrl || keys.shift) return;
    _saidWithKey = was;
    _beforeKey = Timer(LinuxFileArea.handSpread, () => _saidWithKey = null);
  }

  // ---- Holding opens a folder ----

  void _holdOver(KitDropTarget? target) {
    final to = target?.item == null ? null : target!.path;
    if (to == _holding) return;
    _stopHolding();
    if (to == null) return;
    _holding = to;
    _hold = Timer(_holdTime, () {
      if (mounted && _holding == to) _openHeld(to);
    });
  }

  Duration get _holdTime =>
      LinuxStyle.hoverOpen(local: _state.remote?.isLocal ?? true);

  void _stopHolding() {
    _hold?.cancel();
    _hold = null;
    _holding = null;
  }

  void _openHeld(String path) {
    final at = _dropAt;
    _stopHolding();
    if (at == null) return;
    final from = _heldFrom?.step ?? _ctrl.placeIndex;
    _openedAt = at;
    unawaited(_ctrl.navigateTo(path));
    _heldFrom = (step: from, now: _placeOf(_state));
    _dragOver(_dragged, at);
  }

  /// The pointer does something of its own again, so no files hang on it. When
  /// they were let go of elsewhere, the folders that opened under them close.
  void _pointerAnywhere(PointerEvent e) {
    if (!_dragSeen || e is PointerMoveEvent && e.down) return;
    if (e is! PointerHoverEvent &&
        e is! PointerUpEvent &&
        e is! PointerDownEvent &&
        e is! PointerMoveEvent) {
      return;
    }
    _dragSeen = false;
    _dragLeft();
    final held = _heldFrom;
    _heldFrom = null;
    if (held == null || _placeOf(_state) != held.now) return;
    unawaited(_ctrl.goToPlace(held.step));
  }

  // ---- Letting go ----

  /// Files of this app were let go over the pane.
  Future<void> _dropped(PaneDragData files) async {
    final target = _saidWithKey ?? _lastDrop;
    _lastDrop = _saidWithKey = _dragged = null;
    _heldFrom = null;
    _dragSeen = false;
    _dragLeft();
    final s = _state;
    // What the label said is what happens.
    if (target == null || target.remote != s.remote) return;
    final w = _window;
    _activate();
    _node.requestFocus();
    final ctrl = _ctrl;
    final tab = _place.$1;
    final ran = await transferSourcesInto(
      w.context,
      w.ref,
      sources: dragSources(files),
      destRemote: target.remote,
      destPath: target.path,
      type: target.moves ? JobType.move : JobType.copy,
      knownNames: s.knownNamesIn(target.path),
    );
    if (ran) await ctrl.reloadFolders([target.path], tab: tab);
  }
}

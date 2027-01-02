part of 'mac_columns.dart';

/// Not the path of a row: the column [folder] itself, for a drop beside its rows.
String _emptyOf(String folder) => '\u0000$folder';

/// Following the pane, renaming in place, and files dragged out and in.
extension _Changing on _MacColumnsState {
  void _paneChanged(BrowserState? was, BrowserState now) {
    final renaming = _renaming;
    // By path: a listing that came in moves the row and keeps the box.
    if (renaming != null && !now.isTreeSelected(renaming)) {
      _redraw(() => _renaming = null);
    }
    final tab = _ctrl.currentTab;
    final moved =
        was?.remote != now.remote ||
        was?.path != now.path ||
        !identical(tab, _tab);
    if (!identical(tab, _tab) || was?.remote != now.remote) {
      // The same path can be selected over there.
      _press = null;
      _stopWaiting();
      if (_renaming != null) _redraw(() => _renaming = null);
      if (_ringed != null) _redraw(() => _ringed = null);
      _endBox();
    }
    _tab = tab;
    if (!moved) return;
    _typing.reset();
    // An address bar lets go of the keyboard just after it opens a folder.
    _afterFrame(() {
      final at = FocusManager.instance.primaryFocus;
      if (at == null || at is FocusScopeNode) _takeFocus();
    });
  }

  /// Something the user did is done, or on its way, in one of the folders.
  void _outcome(FolderOutcome? o) {
    final view = _view;
    if (o == null || view == null || o.added.isEmpty || _renaming != null) {
      return;
    }
    if (_state.remote!.fs != o.fs || !view.state.folders.contains(o.path)) {
      return;
    }
    // Delete must not take the originals of a copy.
    view
      ..deselect()
      ..selectAllWhenListed([for (final n in o.added) joinPath(o.path, n)]);
  }

  // ── renaming ───────────────────────────────────────────────────────────────

  void _startRename() {
    final now = _view?.state;
    if (now == null || now.selection.length != 1) return;
    _activate();
    _redraw(() => _renaming = now.selection.selected.first);
    _afterFrame(_focusName);
  }

  /// Puts the cursor in the name box, which gives way to whatever has the focus
  /// already. A row that was out of view gets its box a frame after scrolling.
  void _focusName([int tries = 3]) {
    final renaming = _renaming;
    if (renaming == null) return;
    EditableText? box;
    void look(Element e) {
      if (e.widget case final EditableText found) box = found;
      if (box == null) e.visitChildren(look);
    }

    _columns[parentOf(renaming)]?.currentContext?.visitChildElements(look);
    if (box != null) return box!.focusNode.requestFocus();
    // Out of reach, such as filtered out: nothing would ever end it.
    if (tries == 0) return _redraw(() => _renaming = null);
    _afterFrame(() => _focusName(tries - 1));
    WidgetsBinding.instance.scheduleFrame();
  }

  Widget _editor(MacStyle style, String folder, RcloneFile file) {
    // What is not shown is not edited either, and stays as it is.
    final end = hiddenEnd(file, ref.read(layoutOptionsProvider));
    final remote = _state.remote!;
    final tab = _ctrl.currentTab;
    final there = _state.childrenOf(folder) ?? const <RcloneFile>[];
    return KitRenameField(
      file: file,
      text: end.isEmpty ? null : _shownAs(file),
      fontSize: 13 * MacStyle.fontFactor,
      lineHeight: 16,
      radius: 3,
      frame: style.accent,
      problemWith: (name) => _problemWith(folder, there, file, '$name$end'),
      onRefused: (problem) {
        final w = _window;
        ScaffoldMessenger.maybeOf(
          w.context,
        )?.showSnackBar(SnackBar(content: Text(displayText(problem))));
      },
      onDone: (name) => unawaited(
        _rename(
          folder,
          file,
          name == null ? null : '$name$end',
          remote: remote,
          tab: tab,
        ),
      ),
    );
  }

  String? _problemWith(
    String folder,
    List<RcloneFile> there,
    RcloneFile file,
    String name,
  ) {
    if (name == file.name) return null;
    if (name == '.' || name == '..' || name.contains('/')) {
      return '"${displayName(name)}" cannot be used as a name.';
    }
    final taken = there.where((f) => f.name == name).firstOrNull;
    return taken == null
        ? null
        : takenNameText(name, hiddenOf(_state, folder, taken));
  }

  /// [remote] and [tab] are those the name was edited in: the box also ends
  /// because another tab came to the front.
  Future<void> _rename(
    String folder,
    RcloneFile file,
    String? name, {
    required Remote remote,
    required Object tab,
  }) async {
    _redraw(() => _renaming = null);
    if (!textEditingHasFocus() || _node.hasFocus) _node.requestFocus();
    if (name == null || name == file.name) return;
    final ctrl = _ctrl;
    final from = joinPath(folder, file.name);
    final ops = ref.read(fileOpsProvider);
    final done = await runOrReport(
      _window.context,
      "Couldn't rename ${displayName(file.name)}",
      () => ops.rename(
        remote,
        from,
        name,
        isDir: file.isDir,
        recordUndo: true,
        folderPartial: _state.isBigFolderIncomplete && folder == _state.path,
      ),
    );
    // Also after a failure: what was in the way may not be on screen yet.
    done
        ? await ctrl.entryRenamed(from, joinPath(folder, name), tab: tab)
        : await ctrl.reloadFolders([folder], tab: tab);
  }

  // ── dragging ───────────────────────────────────────────────────────────────

  PaneDragData? _startDrag() {
    _press = null;
    _stopWaiting();
    final rows = _view?.state.selectedRows ?? const <TreeRow>[];
    if (rows.isEmpty) return null;
    return PaneDragData(_state.remote!, rows.first.parentPath, [
      for (final r in rows) r.file,
    ]);
  }

  (MacColumnState, Offset)? _columnAt(Offset at) {
    final here = _area.currentContext?.findRenderObject() as RenderBox?;
    if (here == null) return null;
    final global = here.localToGlobal(at);
    for (final folder in _state.columnPaths) {
      final column = _columns[folder]?.currentState;
      final area = column?.area;
      if (area == null || !area.attached) continue;
      final local = area.globalToLocal(global);
      if (local.dx >= 0 && local.dx < area.size.width) return (column!, local);
    }
    return null;
  }

  /// A folder takes the drop on its row, a column the one beside its rows.
  ({String id, String path})? _folderAt(Offset at) {
    final hit = _columnAt(at);
    if (hit == null) return null;
    final (column, local) = hit;
    final row = column.rowAt(local.dy);
    if (row != null && column.listing!.rows![row].isDir) {
      final path = column.listing!.paths[row];
      return (id: path, path: path);
    }
    return (id: _emptyOf(column.folder), path: column.folder);
  }

  void _dragOver(KitDropTarget? target, Offset? at) {
    if (at == null) {
      _lastDrop.left();
      _edge.stop();
      _spring?.cancel();
      _springOn = null;
      // The pointer leaves before a drop is told.
      _springBack ??= Timer(const Duration(milliseconds: 400), _closeSprung);
    } else {
      _lastDrop.say(target);
      _springBack?.cancel();
      _springBack = null;
      final area = _area.currentContext?.findRenderObject() as RenderBox?;
      if (area != null) _edge.at(at, area.size);
      _springOver(target);
    }
    if (target != _drop || at != _dropAt) {
      _redraw(() {
        _drop = target;
        _dropAt = at;
      });
    }
  }

  /// Files held over a folder open it.
  void _springOver(KitDropTarget? target) {
    final item = target?.item;
    final folder = item == null || item.startsWith('\u0000') ? null : item;
    if (folder == _springOn) return;
    _spring?.cancel();
    _springOn = folder;
    if (folder == null) return;
    _spring = Timer(MacStyle.hoverOpen, () {
      final view = _view;
      if (!mounted || view == null || _springOn != folder) return;
      final now = view.state;
      if (now.folders.contains(folder)) return;
      final before = _beforeSpring;
      view.showColumn(folder);
      _beforeSpring = (
        view: view,
        open: before?.open ?? now.openFolder,
        selection: before?.selection ?? now.selection,
        after: view.state,
      );
    });
  }

  /// The drag ended somewhere else: the columns it opened close again. Not when
  /// the user went on in them, or is in another tab.
  void _closeSprung() {
    _springBack = null;
    final before = _beforeSpring;
    _beforeSpring = null;
    final view = _view;
    if (!mounted || before == null || view == null) return;
    final (view: of, :open, :selection, :after) = before;
    final now = view.state;
    if (!identical(of, view) ||
        now.first != after.first ||
        now.openFolder != after.openFolder ||
        now.selection != after.selection) {
      return;
    }
    selection.isEmpty
        ? view.showColumn(open)
        : view.start(parentOf(selection.selected.first), selection);
  }

  /// Files of this app were let go over the columns. They go where the label
  /// said.
  Future<void> _dropped(PaneDragData files) async {
    final target = _lastDrop.take();
    if (target == null || target.remote != _state.remote) return;
    // What it was dropped into stays open.
    _beforeSpring = null;
    _activate();
    _node.requestFocus();
    final ctrl = _ctrl;
    final tab = ctrl.currentTab;
    final w = _window;
    final ran = await transferSourcesInto(
      w.context,
      w.ref,
      sources: dragSources(files),
      destRemote: target.remote,
      destPath: target.path,
      type: target.moves ? JobType.move : JobType.copy,
      knownNames: _state.knownNamesIn(target.path),
      destinationPartial:
          _state.isBigFolderIncomplete && target.path == _state.path,
    );
    if (ran) await ctrl.reloadFolders([target.path], tab: tab);
  }

  /// Where files from another app go. Asked once for a drop, so all of them go to
  /// one folder.
  (Remote, String) get _uploadTo => switch (_lastDrop.target) {
    final t? => (t.remote, t.path),
    null => (_state.remote!, _state.openFolder),
  };
}

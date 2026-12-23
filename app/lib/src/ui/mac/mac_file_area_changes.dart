part of 'mac_file_area.dart';

/// Renaming in place, and dragging files out and in.
extension _Changing on _MacFileAreaState {
  // ---- Renaming ----

  /// Edits the name of the one entry that is selected, starting with [typed] if
  /// it was not accepted before.
  void _startRename([String? typed]) {
    if (_view == null || _view == MacView.results || !mounted) return;
    final picked = _selection.selected;
    if (picked.length != 1) return;
    final id = picked.first;
    final i = _at[id]!;
    if (_renames.containsKey((_place.$2!, _rows[i].path))) return;
    _forgetClick();
    _editor = GlobalKey(debugLabel: 'name');
    _redraw(() {
      _renaming = _focus = id;
      _typed = typed;
    });
    _reveal(i);
    _afterFrame(_focusName);
  }

  /// Puts the cursor in the name box, which gives way to whatever has the focus
  /// already. A name that was out of view gets its box a frame after scrolling.
  void _focusName([int tries = 3]) {
    if (_renaming == null) return;
    EditableText? box;
    void look(Element e) {
      if (e.widget case final EditableText found) box = found;
      if (box == null) e.visitChildren(look);
    }

    _areaKey.currentContext?.visitChildElements(look);
    if (box != null) return box!.focusNode.requestFocus();
    // Out of reach: nothing would ever end it.
    if (tries == 0) return _redraw(() => _renaming = _typed = null);
    _afterFrame(() => _focusName(tries - 1));
    SchedulerBinding.instance.scheduleFrame();
  }

  /// The checks of the shared rename dialog, and of the rename itself where they
  /// need nothing from the remote.
  String? _problemWith(TreeRow row, String name, List<RcloneFile> there) {
    if (name == row.file.name) return null;
    if (name == '.' || name == '..' || name.contains('/')) {
      return '"$name" cannot be used as a name.';
    }
    return there.any((e) => e.name == name)
        ? 'A file or folder named "$name" already exists here.'
        : null;
  }

  /// [remote] and [place] are those the name was edited in: the box also ends
  /// because another tab came to the front.
  Future<void> _rename(
    TreeRow row,
    String? name, {
    required Remote remote,
    required _Place place,
  }) async {
    _redraw(() => _renaming = _typed = null);
    if (!textEditingHasFocus() || _node.hasFocus) _node.requestFocus();
    if (name == null || name == row.file.name) return;
    final ctrl = _ctrl;
    final ops = ref.read(fileOpsProvider);
    final path = row.path;
    _redraw(() => _renames[(remote.fs, path)] = name);
    final done = await runOrReport(
      _window.context,
      "Couldn't rename ${row.file.name}",
      () => ops.rename(remote, path, name, isDir: row.isDir),
    );
    // Unless something else was picked meanwhile, it stays the selected one.
    final here = mounted && _place == place;
    final still =
        here &&
        _renaming == null &&
        (_selection.isEmpty || setEquals(_selection.selected, {path}));
    if (done && still) _added = (place, {joinPath(row.parentPath, name)});
    // Also after a failure: what was in the way may not be on screen yet.
    await ctrl.reloadFolders([row.parentPath], tab: place.$1);
    if (!mounted) return;
    _redraw(() => _renames.remove((remote.fs, path)));
    // The reason is on the page; what was typed is there to be put right.
    if (!done &&
        still &&
        _place == place &&
        _renaming == null &&
        _node.hasPrimaryFocus &&
        setEquals(_selection.selected, {path})) {
      _startRename(name);
    }
  }

  Widget _editorOf(TreeRow row) {
    final s = MacStyle.of(context);
    // What is not shown is not edited either, and stays as it is.
    final end = hiddenEnd(row.file, _options);
    final typed = _typed;
    final remote = _state.remote!;
    final place = _place;
    final there = _state.childrenOf(row.parentPath) ?? const <RcloneFile>[];
    return KitRenameField(
      key: _editor,
      file: row.file,
      text: typed != null
          ? typed.substring(0, typed.length - end.length)
          : end.isEmpty
          ? null
          : _shown(row.file),
      textAlign: _view!.isRows ? TextAlign.start : TextAlign.center,
      fontSize: s.text(_view!.isRows ? 13 : 12).fontSize!,
      lineHeight: 15.5,
      radius: 3,
      frame: s.accent,
      problemWith: (name) => _problemWith(row, '$name$end', there),
      onDone: (name) => unawaited(
        _rename(
          row,
          name == null ? null : '$name$end',
          remote: remote,
          place: place,
        ),
      ),
      onRefused: (why) => ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(SnackBar(content: Text('Not renamed. $why'))),
    );
  }

  // ---- Dragging ----

  /// The selected items of the folder of the one that was pressed. What is
  /// selected in other folders stays: it is not sent from a folder it is not in.
  PaneDragData? _startDrag() {
    final press = _press;
    _press = null;
    _forgetClick();
    final s = _state;
    final at = _at[press?.id];
    if (at == null || s.remote == null) return null;
    final row = _rows[at];
    if (!_isSelected(s, row)) return null;
    return PaneDragData(s.remote!, row.parentPath, [
      for (final r in _rows)
        if (r.isEntry && r.parentPath == row.parentPath && _isSelected(s, r))
          r.file,
    ]);
  }

  void _dragOver(KitDropTarget? target, Offset? at) {
    if (at == null) {
      _edge.stop();
      _hold?.cancel();
      _letGoSoon();
    } else {
      _lastDrop = target;
      _back?.cancel();
      final area = _areaBox;
      final body = _bodyKey.currentContext?.findRenderObject() as RenderBox?;
      if (area != null && body != null) {
        final local = area.globalToLocal(body.localToGlobal(at));
        (Offset.zero & area.size).contains(local)
            ? _edge.at(local, area.size)
            : _edge.stop();
      }
      if (target?.item != _drop?.item || !(_hold?.isActive ?? false)) {
        _hold?.cancel();
        final folder = target?.item;
        if (folder != null && folder != _drop?.item) {
          _hold = Timer(MacStyle.hoverOpen, () => _holdOpen(folder));
        }
      }
    }
    if (target != _drop || at != _dropAt) {
      _redraw(() {
        _drop = target;
        _dropAt = at;
      });
    }
  }

  /// A drag rested on [folder]: a list folds it out, the other views go into it.
  void _holdOpen(String folder) {
    if (!mounted || _drop?.item != folder) return;
    if (_folds) {
      if (_state.tree.expanded.contains(folder)) return;
      _heldOpen.add(folder);
      unawaited(_ctrl.expandNode(folder));
    } else {
      _heldFrom ??= (_place.$1, _ctrl.placeIndex);
      unawaited(_ctrl.goTo(_state.remote!, folder));
    }
  }

  /// The drag has left. If no drop follows, what it opened closes again.
  void _letGoSoon() {
    _back?.cancel();
    if (_heldOpen.isEmpty && _heldFrom == null) return;
    _back = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      final from = _heldFrom;
      final opened = _heldOpen.toList();
      _forgetHeld();
      opened.forEach(_ctrl.collapseNode);
      if (from != null && identical(from.$1, _ctrl.currentTab)) {
        unawaited(_ctrl.goToPlace(from.$2));
      }
    });
  }

  void _forgetHeld() {
    _back?.cancel();
    _hold?.cancel();
    _heldOpen.clear();
    _heldFrom = null;
  }

  /// Files of this app were let go over the pane. What the label said is what
  /// happens.
  Future<void> _dropped(PaneDragData files) async {
    _forgetHeld();
    final s = _state;
    final target = _lastDrop;
    if (target == null || target.remote != s.remote) return;
    final w = _window;
    _node.requestFocus();
    final ctrl = _ctrl;
    final tab = _place.$1;
    final ran = await transferNamesIntoFolder(
      w.context,
      w.ref,
      srcRemote: files.remote,
      srcParentPath: files.parentPath,
      names: [for (final f in files.files) f.name],
      destRemote: target.remote,
      destPath: target.path,
      type: target.moves ? JobType.move : JobType.copy,
      knownNames: s.knownNamesIn(target.path),
    );
    if (ran) await ctrl.reloadFolders([target.path], tab: tab);
  }

  /// Where files from another app go.
  /// What the label said, even if another tab is in front by the time the files
  /// have been read.
  (Remote, String) get _uploadTo {
    _forgetHeld();
    return switch (_lastDrop) {
      final t? => (t.remote, t.path),
      null => (_state.remote!, _state.path),
    };
  }
}

/// Under the pointer while files are dragged.
class MacDragPicture extends StatelessWidget {
  const MacDragPicture(this.data, {super.key});
  final PaneDragData data;

  @override
  Widget build(BuildContext context) => KitDragPicture(
    count: data.files.length,
    icon: MacFileIcon(file: data.files.first, size: 44),
    badge: MacStyle.of(context).accent,
    badgeText: Colors.white,
    badgeRadius: 9,
  );
}

/// What letting go would do, and where.
class MacDropLabel extends StatelessWidget {
  const MacDropLabel(this.target, {super.key});
  final KitDropTarget target;

  @override
  Widget build(BuildContext context) {
    final s = MacStyle.of(context);
    return KitDropLabel(
      target,
      background: s.menu,
      border: s.menuLine,
      text: s.name,
      accent: s.accent,
      moveIcon: Icons.arrow_forward,
      copyIcon: Icons.add,
      radius: MacSizes.pillRadius,
      fontSize: s.text(12).fontSize!,
    );
  }
}

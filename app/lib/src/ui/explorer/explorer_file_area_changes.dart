part of 'explorer_file_area.dart';

/// Renaming in place, and dragging files out and in.
extension _Changing on _ExplorerFileAreaState {
  // ---- Renaming ----

  void _startRename() {
    final s = _state;
    final w = _window;
    if (_hit case final hit?) {
      renameEntry(
        w.context,
        w.ref,
        _pane,
        s.remote!,
        searchHitLoc(ref, _pane, hit),
        endOf: _endOf,
      );
      return;
    }
    if (selectionGroups(s).fold(0, (n, g) => n + g.files.length) > 1) {
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Select one item to rename.')),
        );
      return;
    }
    // In a dialog the on-screen keyboard cannot cover the name.
    if (!_flat || _fingers) {
      renameSelection(w.context, w.ref, _pane, endOf: _endOf);
      return;
    }
    if (s.selectedEntries.length != 1) return;
    final i = _files.indexWhere((f) => s.isSelected(f.name));
    if (i < 0 || _renames.containsKey(_renameKey(s, _files[i]))) return;
    _activate();
    // From here on the keys are for the name, also from a button.
    _node.requestFocus();
    _editor = GlobalKey(debugLabel: 'name');
    // Taken now: the option may change while the name is being typed.
    _renamingEnd = _endOf(_files[i]);
    _redraw(() => _renaming = _focus = _ids[i]);
    _reveal(i);
    _afterFrame(_focusName);
  }

  String _endOf(RcloneFile f) => hiddenEnd(f, _options);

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
    if (tries == 0) return _redraw(() => _renaming = null);
    _afterFrame(() => _focusName(tries - 1));
    SchedulerBinding.instance.scheduleFrame();
  }

  /// The checks of the shared rename dialog, and of the rename itself where they
  /// need nothing from the remote. [s] is what the name was edited in.
  String? _problemWith(BrowserState s, RcloneFile file, String name) {
    if (name == file.name) return null;
    if (name.contains('/')) return 'A name cannot contain "/".';
    if (name == '.' || name == '..') {
      return '"${displayName(name)}" cannot be used as a name.';
    }
    final there = s.entries.where((e) => e.name == name).firstOrNull;
    return there == null
        ? null
        : takenNameText(
            name,
            s.shownIn(s.path, [there]).isEmpty ? there : null,
          );
  }

  static (String?, String, String) _renameKey(BrowserState s, RcloneFile f) =>
      (s.remote?.fs, s.path, f.name);

  /// [s] and [place] are those the name was edited in: the box also ends because
  /// another tab came to the front.
  Future<void> _rename(
    RcloneFile file,
    String? name, {
    required BrowserState s,
    required _Place place,
  }) async {
    _redraw(() => _renaming = null);
    if (!textEditingHasFocus() || _node.hasFocus) _node.requestFocus();
    if (name == null || name == file.name) return;
    final ctrl = _ctrl;
    final key = _renameKey(s, file);
    final ops = ref.read(fileOpsProvider);
    final remote = s.remote!;
    final usesSignIn = ref.read(remoteUsesSignInProvider(remote.type));
    _redraw(() => _renames[key] = name);
    final done = await runOrReport(
      _window.context,
      "Couldn't rename ${displayName(file.name)}",
      () => ops.rename(
        remote,
        joinPath(s.path, file.name),
        name,
        isDir: file.isDir,
        recordUndo: true,
        folderPartial: s.isBigFolderIncomplete,
      ),
      reason: (e) => changeFailureReason(
        '$e',
        remote: remote.name,
        isLocal: remote.isLocal,
        usesSignIn: usesSignIn,
        names: [file.name, name, ...s.segments],
      ),
    );
    if (done) _renamed = (place, name);
    // Also after a failure: what was in the way may not be on screen yet.
    await ctrl.reloadFolders([s.path], tab: place.$1);
    if (mounted) _redraw(() => _renames.remove(key));
  }

  // ---- Dragging ----

  PaneDragData? _startDrag() {
    _press = null;
    _forgetClick();
    final s = _state;
    if (!_seen || s.remote == null || !_flat || !s.hasSelection) return null;
    return PaneDragData(s.remote!, s.path, [
      for (final f in _files)
        if (s.isSelected(f.name)) f,
    ]);
  }

  void _dragOver(KitDropTarget? target, Offset? at) {
    final inFiles = at == null ? null : _inFiles(at);
    final files = _body.currentContext?.size;
    inFiles == null || files == null ? _edge.stop() : _edge.at(inFiles, files);
    if (at == null) {
      _lastDrop.left();
    } else {
      if (_lastDropIn != _place) _lastDrop.forget();
      _lastDrop.say(target);
      _lastDropIn = _place;
    }
    if (target != _drop || at != _dropAt) {
      _redraw(() {
        _drop = target;
        _dropAt = at;
      });
    }
  }

  /// [at] of the pane as a point of the files, or null when it is beside them.
  Offset? _inFiles(Offset at) {
    final files = _body.currentContext?.findRenderObject();
    final pane = _paneKey.currentContext?.findRenderObject();
    if (files is! RenderBox || pane is! RenderBox) return null;
    final to = at - files.localToGlobal(Offset.zero, ancestor: pane);
    return files.size.contains(to) ? to : null;
  }

  KitDropTarget? get _said => _lastDropIn == _place ? _lastDrop.target : null;

  /// Files of this app were let go over the pane.
  Future<void> _dropped(PaneDragData files) async {
    final s = _state;
    final to = s.remote!;
    final w = _window;
    if (!_flat && !_inTree) {
      // The gallery and search results take drops as they always did.
      return dropOnto(
        w.context,
        w.ref,
        _pane,
        files,
        to,
        s.path,
        knownNames: s.knownNames,
        destinationPartial: s.isBigFolderIncomplete,
      );
    }
    // What the label said is what happens.
    final target = _said;
    _lastDrop.forget();
    if (target == null || target.remote != to) return;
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
      destinationPartial: s.isBigFolderIncomplete && target.path == s.path,
    );
    if (ran) await ctrl.reloadFolders([target.path], tab: tab);
  }

  void _dropInto(PaneDragData files, String folder) {
    final w = _window;
    dropOnto(w.context, w.ref, _pane, files, _state.remote!, folder);
  }

  /// Where files from another app go that are dropped on [s].
  (WindowScope, Remote, String) _uploadTo(BrowserState s) =>
      switch (_flat || _inTree ? _said : null) {
        final t? => (_window, t.remote, t.path),
        null => (_window, s.remote!, s.path),
      };
}

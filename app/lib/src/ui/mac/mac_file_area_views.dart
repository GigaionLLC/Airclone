part of 'mac_file_area.dart';

/// The widgets around every view, and what is said instead of rows.
extension _Drawing on _MacFileAreaState {
  Widget _whole(BrowserState s, MacView? view) {
    final style = MacStyle.of(context);
    final remote = s.remote!;
    final results = view == MacView.results;
    final shows = _place;
    final canMove =
        ref.watch(remoteFeaturesProvider(remote.fs)).valueOrNull?['Move'] ==
        true;
    return Material(
      color: style.content,
      child: NativePaneDropRegion(
        onDrop: (files) => unawaited(_dropped(files)),
        onOsDrop: () {
          _forgetHeld();
          final (to, path) = _uploadTo;
          final w = _window;
          return (
            paths: (paths) => uploadLocal(
              w.context,
              w.ref,
              paths,
              to,
              path,
              destinationPartial: s.isBigFolderIncomplete && path == s.path,
            ),
            data: (file) =>
                uploadDroppedBytes(w.context, w.ref, file, to, path),
          );
        },
        // The target shows itself.
        highlightColor: Colors.transparent,
        child: Focus(
          focusNode: _node,
          onKeyEvent: _key,
          includeSemantics: false,
          child: KitDropMonitor(
            remote: remote,
            path: s.path,
            movesItself: canMove,
            folderAt: _folderAt,
            onOver: _dragOver,
            child: Stack(
              key: _bodyKey,
              fit: StackFit.expand,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // The title of a phone is above the files, and these then
                    // below them.
                    if (!_compact) ..._notices(s, results),
                    Expanded(
                      key: const ValueKey('files'),
                      child: Semantics(
                        container: true,
                        explicitChildNodes: true,
                        label:
                            '${results ? 'Search results' : 'Files'} in '
                            '${displayName(s.path.isEmpty ? remote.name : s.path.split('/').last)}',
                        focusable: true,
                        focused:
                            _node.hasPrimaryFocus && !_at.containsKey(_focus),
                        // What is still drawn of another folder or tab was
                        // not meant for this one.
                        child: KitPressGate(
                          open: () => shows == _placeOf(_state),
                          child: LayoutBuilder(
                            builder: (context, box) => switch (view) {
                              null => _media(s),
                              MacView.list || MacView.results when _compact =>
                                _compactList(s, box.biggest),
                              MacView.list ||
                              MacView.results => _list(s, view, box.maxWidth),
                              MacView.icons => _icons(s, box.biggest),
                              MacView.gallery => _gallery(s, box.biggest),
                            },
                          ),
                        ),
                      ),
                    ),
                    if (_compact) ..._notices(s, results),
                    ?googleSignInBar(context, ref, remote),
                    if (!results && s.filter.trim().isNotEmpty)
                      SearchSubfoldersRow(
                        query: s.filter,
                        onTap: () =>
                            _ctrl.setSearchScope(SearchScope.subfolders),
                      ),
                  ],
                ),
                if (_drop case final drop? when _dropAt != null) ...[
                  if (drop.item == null)
                    IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          border: Border.all(
                            color: style.accent,
                            width: MacSizes.ring,
                          ),
                        ),
                      ),
                    ),
                  CustomSingleChildLayout(
                    delegate: KitNearPointer(_dropAt!),
                    child: IgnorePointer(child: MacDropLabel(drop)),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _notices(BrowserState s, bool results) => [
    if (!results && s.hiddenUndecryptable > 0 && s.entries.isNotEmpty)
      hiddenNamesBanner(MacStyle.of(context).app, s.hiddenUndecryptable),
    if (!results) ?quickConnectBar(context, ref, s.remote),
    if (!results && s.isStale) staleListingBar(context, ref, _pane, s),
    if (!results) BigFolderNotice(pane: _pane),
    if (results &&
        s.search.status == SearchScanStatus.done &&
        s.search.hits.isNotEmpty)
      if (macSearchGaps(s.search) case final gaps?) MacSearchGaps(gaps),
    // A window has it in the status bar.
    if (_compact && (results ? s.search.hits.isNotEmpty : _rows.isNotEmpty))
      if (macHiddenCount(s) case final n when n > 0) MacHiddenLine(n),
  ];

  // ---- The views ----

  Widget _list(BrowserState s, MacView view, double room) {
    final results = view == MacView.results;
    _columns = ref
        .watch(macListColumnsProvider)
        .fit(
          room - 2 * MacSizes.listInset,
          results ? MacListColumn.results : MacListColumn.list,
          textScale: textScaleOf(context),
        );
    final width = max(
      room,
      _columns.values.fold(2 * MacSizes.listInset, (a, b) => a + b),
    );
    final layout = MacListView.layoutOf(context, width);
    _setLayout(layout);
    return _bar(
      _scroll,
      Axis.vertical,
      top: MacStyle.of(context).size.listHeader,
      child: _bar(
        _across,
        Axis.horizontal,
        child: SingleChildScrollView(
          controller: _across,
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: width,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _header(s, view),
                Expanded(
                  child: _area(
                    s,
                    MacListView(
                      key: ValueKey(_place),
                      layout: layout,
                      scroll: _scroll,
                      count: _rows.length,
                      rowAt: (_, i) => _keyed(
                        i,
                        _rows[i].isEntry
                            ? MacListRow(item: _item(s, i), columns: _columns)
                            : MacListNote(
                                row: _rows[i],
                                leftOut: s.leftOutIn(_rows[i].parentPath),
                                onAgain: () => unawaited(
                                  _ctrl.reloadTreeFolder(_rows[i].parentPath),
                                ),
                              ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(BrowserState s, MacView view) {
    final results = view == MacView.results;
    return MacListHeader(
      columns: _columns,
      all: results ? MacListColumn.results : MacListColumn.list,
      sorted: results
          ? switch (_resultSort) {
              MacResultSort.best => null,
              MacResultSort.name => MacListColumn.name,
              MacResultSort.where => MacListColumn.where,
              MacResultSort.size => MacListColumn.size,
              MacResultSort.kind => MacListColumn.kind,
            }
          : switch (s.sortKey) {
              SortKey.name => MacListColumn.name,
              SortKey.modified => MacListColumn.modified,
              SortKey.size => MacListColumn.size,
              SortKey.type => MacListColumn.kind,
            },
      ascending: results ? _resultsUp : s.ascending,
      onSort: results
          ? (c) => switch (c) {
              MacListColumn.name => () => _sortResults(MacResultSort.name),
              MacListColumn.where => () => _sortResults(MacResultSort.where),
              MacListColumn.size => () => _sortResults(MacResultSort.size),
              MacListColumn.kind => () => _sortResults(MacResultSort.kind),
              MacListColumn.modified => null,
            }
          : (c) => switch (c) {
              MacListColumn.name => () => _sortBy(SortKey.name),
              MacListColumn.modified => () => _sortBy(SortKey.modified),
              MacListColumn.size => () => _sortBy(SortKey.size),
              MacListColumn.kind => () => _sortBy(SortKey.type),
              MacListColumn.where => null,
            },
      widest: _widest,
    );
  }

  /// A date and a size start with the newest and the largest.
  void _sortBy(SortKey key) {
    final s = _state;
    _ctrl.setSort(
      key,
      ascending: key == s.sortKey
          ? !s.ascending
          : key == SortKey.name || key == SortKey.type,
    );
  }

  void _sortResults(MacResultSort by) => _redraw(() {
    _resultsUp = by == _resultSort ? !_resultsUp : by != MacResultSort.size;
    _resultSort = by;
    _readRows(_state);
  });

  /// Of the rows in view: a long list is not measured as a whole.
  double _widest(MacListColumn c) {
    final s = _state;
    final style = MacStyle.of(context).rowText;
    final row = _layout!.stride;
    final first = max(0, _offset ~/ row);
    final last = min(
      _rows.length,
      first + (_areaBox?.size.height ?? 0) ~/ row + 2,
    );
    var widest = macTextWidth(context, c.title, style) + 2 * MacSizes.sortIcon;
    for (var i = first; i < last; i++) {
      final r = _rows[i];
      if (!r.isEntry) continue;
      final f = r.file;
      final text = switch (c) {
        MacListColumn.name => f.name,
        MacListColumn.where => macWhere(s, r.parentPath),
        MacListColumn.modified => macDate(context, f.modTime, long: true),
        MacListColumn.size => macSize(f),
        MacListColumn.kind => macKind(f),
      };
      final before = c == MacListColumn.name
          ? MacListRow.nameStart(r) - MacSizes.listInset
          : MacSizes.listCellPadding;
      widest = max(widest, before + macTextWidth(context, text, style));
    }
    return (widest + MacSizes.listCellPadding + 1).ceilToDouble();
  }

  Widget _icons(BrowserState s, Size area) {
    final layout = MacIconView.layoutOf(
      context,
      area,
      _icon,
      above: MacHead.of(context)?.height ?? 0,
    );
    _setLayout(layout);
    return _bar(
      _scroll,
      Axis.vertical,
      child: _area(
        s,
        MacIconView(
          key: ValueKey(_place),
          layout: layout,
          scroll: _scroll,
          count: _rows.length,
          tileAt: (_, i) => _keyed(
            i,
            _ticked(
              s,
              i,
              MacIconTile(item: _item(s, i), icon: MacSizes.iconAt(s.gridSize)),
            ),
          ),
        ),
      ),
    );
  }

  Widget _gallery(BrowserState s, Size area) {
    final style = MacStyle.of(context);
    final strip = min(MacGalleryStrip.heightOf(context), area.height * .6);
    final layout = MacGalleryStrip.layoutOf(context, area.width);
    _setLayout(layout);
    // The one the keyboard is on, or else the first. That selects nothing.
    final at = _at[_focus] ?? (_rows.isEmpty ? null : 0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: MacBigPreview(
            remote: s.remote!,
            loc: at == null ? null : _locOf(at),
            atOnce: !_byKey,
          ),
        ),
        Divider(height: 1, thickness: 1, color: style.line),
        SizedBox(
          height: strip,
          child: _bar(
            _scroll,
            Axis.horizontal,
            child: _area(
              s,
              MacGalleryStrip(
                key: ValueKey(_place),
                layout: layout,
                scroll: _scroll,
                count: _rows.length,
                tileAt: (_, i) => _keyed(i, MacStripTile(item: _item(s, i))),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _keyed(int i, Widget child) => KeyedSubtree(
    key: ValueKey(_ids[i]),
    // Scrolling a half-typed name out of view must not lose it.
    child: _renaming == _ids[i] ? _KeepAlive(child: child) : child,
  );

  MacItem _item(BrowserState s, int i) {
    final row = _rows[i];
    final id = _ids[i];
    final path = row.path;
    final folds = _folds && row.isDir;
    bool selected(int i) =>
        i >= 0 && i < _rows.length && _isSelected(s, _rows[i]);
    final clip = ref.watch(clipboardControllerProvider);
    return MacItem(
      row: row,
      remote: s.remote!,
      name: _renames[(s.remote!.fs, path)] ?? _shown(row.file),
      where: _view == MacView.results ? macWhere(s, row.parentPath) : null,
      selected: selected(i),
      selectedAbove: selected(i - 1),
      selectedBelow: selected(i + 1),
      ringed: _ringed == id,
      dropTarget: row.isDir && _drop?.item == path,
      faded:
          clip.cuts(s.remote, row.parentPath, row.file.name) ||
          s.isHidden(row.parentPath, row.file),
      onKeyboard: _node.hasPrimaryFocus && _focus == id,
      open: folds ? s.tree.expanded.contains(path) : null,
      busy: folds && s.tree.loading.contains(path),
      failed: folds && s.tree.errors.containsKey(path),
      editor: _renaming == id ? _editorOf(row) : null,
      onSelect: () {
        // To a voice that reads the screen a tap is a tap.
        if (_fingers) return _picks ? _pickToo(id) : _openTouched(id);
        _node.requestFocus();
        _select(EntrySelection.only(id));
      },
      onOpen: () => _open(id),
      onMenu: _fingers ? (at) => _openMenu(id, at) : null,
      onFold: folds ? () => _fold(row) : null,
    );
  }

  /// [items], or what there is to say instead, with everything a mouse does.
  Widget _area(BrowserState s, Widget items) {
    final message = _message(s);
    final style = MacStyle.of(context);
    final scrolling = ScrollConfiguration.of(context);
    // Not on a phone, which shows one folder and nowhere else to go.
    final drags = dragsInApp && _fingers && !_compact;
    return KitFilesDraggable(
      canStart: () => _press?.drags ?? false,
      start: _startDrag,
      picture: MacDragPicture.new,
      child: KitFingerDraggable(
        enabled: drags,
        onHold: _held,
        onDrag: _draggedOn,
        picture: MacDragPicture.new,
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: _down,
          onPointerMove: _move,
          onPointerUp: _up,
          onPointerCancel: _cancel,
          child: GestureDetector(
            key: _areaKey,
            behavior: HitTestBehavior.opaque,
            supportedDevices: touchDevices,
            onLongPressStart: drags ? null : _touchMenu,
            // To a screen reader each item has its own.
            excludeFromSemantics: _fingers,
            child: Stack(
              fit: StackFit.expand,
              children: [
                NotificationListener<ScrollNotification>(
                  onNotification: _scrollEnded,
                  child: ScrollConfiguration(
                    // Ours are around this, where they are not also a click on it.
                    behavior: scrolling.copyWith(
                      scrollbars: false,
                      // To be pulled down, also where all of it fits.
                      physics: _fingers
                          ? AlwaysScrollableScrollPhysics(
                              parent: scrolling.getScrollPhysics(context),
                            )
                          : null,
                    ),
                    child: _pulling(
                      s,
                      message ?? items,
                      message: message != null,
                    ),
                  ),
                ),
                // Over the list, so it hears the wheel first.
                Listener(
                  behavior: HitTestBehavior.translucent,
                  onPointerSignal: _wheelTurned,
                ),
                if (_box case final box?)
                  Positioned.fromRect(
                    rect: box.shift(-_shifted),
                    child: KitSelectionBox(
                      key: const ValueKey('selection box'),
                      color: style.detail,
                      fill: .2,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget? _message(BrowserState s) {
    if (_view == MacView.results) return macSearchMessage(s, _ctrl);
    if (_rows.isNotEmpty) return null;
    return s.shownIn(s.path, s.entries).isNotEmpty && s.filter.trim().isNotEmpty
        ? const MacMessage(glyph: Glyph.search, title: 'Nothing found')
        : MacFolderMessage(pane: _pane, folder: s.path);
  }

  /// A scroll bar that shows itself while it is used, below [top].
  Widget _bar(
    ScrollController of,
    Axis axis, {
    double top = 0,
    required Widget child,
  }) => RawScrollbar(
    controller: of,
    interactive: true,
    thickness: 7,
    radius: const Radius.circular(4),
    crossAxisMargin: 2,
    mainAxisMargin: 2,
    padding: EdgeInsets.only(top: top),
    thumbColor: MacStyle.of(context).detail.withValues(alpha: .6),
    notificationPredicate: (n) => n.metrics.axis == axis,
    child: child,
  );

  // ---- The photos by date ----

  Widget _media(BrowserState s) {
    if (s.visibleEntries.isEmpty) return _message(s)!;
    EntryLoc loc(RcloneFile f) => EntryLoc(
      parentPath: s.path,
      file: f,
      siblings: s.entries,
      visibleSiblings: s.beside(f),
    );
    CommandScope scope(RcloneFile f) =>
        CommandScope(context, ref, pane: _pane, clicked: loc(f));
    final thumbs = thumbnailsOn(s.remote!, ref.watch(thumbnailPrefsProvider));
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _node.requestFocus(),
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onSecondaryTapUp: (d) => _openMenu(null, d.globalPosition),
        child: Padding(
          padding: EdgeInsets.only(top: MacHead.of(context)?.height ?? 0),
          child: MediaGallery(
            entries: s.visibleEntries,
            state: s,
            remote: s.remote!,
            gridSize: s.gridSize,
            onOpen: _ctrl.enterDir,
            onToggle: (f) => _fingers
                ? _photoTapped(f, () => AppCommands.openItem.call(scope(f)))
                : _toggle
                ? _ctrl.toggleSelect(f.name)
                : _ctrl.selectOnly(f.name),
            onSwitchToList: () => _ctrl.setViewMode(ViewMode.list),
            onPreview: (f) =>
                _photoTapped(f, () => AppCommands.openItem.call(scope(f))),
            onContextMenu: (f, at) =>
                unawaited(showMacMenu(context, MacMenu.item, scope(f), at: at)),
            dragPicture: MacDragPicture.new,
            onDropInto: (f, files) {
              final w = _window;
              unawaited(
                dropOnto(
                  w.context,
                  w.ref,
                  _pane,
                  files,
                  s.remote!,
                  joinPath(s.path, f.name),
                ),
              );
            },
            thumbRequestFor: (f) => thumbs
                ? buildThumbRequest(
                    s,
                    ref.read(engineControllerProvider).client,
                    f,
                    hydrationAllowed: ref.watch(thumbnailOptInProvider),
                  )
                : null,
          ),
        ),
      ),
    );
  }
}

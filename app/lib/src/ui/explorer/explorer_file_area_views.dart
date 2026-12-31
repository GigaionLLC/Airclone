part of 'explorer_file_area.dart';

/// The widgets of every view, and what is said instead of rows.
extension _Drawing on _ExplorerFileAreaState {
  // ---- Building ----

  EntryLoc _galleryLoc(BrowserState s, RcloneFile f) => EntryLoc(
    parentPath: s.path,
    file: f,
    siblings: s.entries,
    visibleSiblings: s.beside(f),
  );

  bool _thumbsOn(BrowserState s) =>
      thumbnailsOn(s.remote!, ref.watch(thumbnailPrefsProvider));

  Widget _art(BrowserState s, RcloneFile f, double size) =>
      ExplorerItemArt(state: s, file: f, size: size);

  Widget _item(
    BrowserState s,
    ExplorerView view,
    Map<ExplorerColumn, double> columns,
    Set<String> cut,
    int i,
  ) {
    final f = _files[i];
    final id = _ids[i];
    final place = _place;
    final renaming = _renaming == id;
    final compact = _compact;
    final picking = _picking;
    final Widget item = ExplorerFileItem(
      file: f,
      sizeAt: (remote: s.remote!, path: joinPath(s.path, f.name)),
      view: view,
      compact: compact,
      // The box for the name has the room of the tick.
      ticked: picking && (compact || !renaming) ? s.isSelected(f.name) : null,
      tapOpens: _fingers && !picking,
      corner: !_touch || compact || renaming
          ? null
          : ExplorerItemCorner(
              name: _nameOf(f, s),
              ticked: picking ? s.isSelected(f.name) : null,
              onDown: (e) => _onCorner = e.pointer,
              onMenu: (at) => _cornerMenu(id, at),
              onPicture: ExplorerFileItem.isAbove(view),
            ),
      art: _art(
        s,
        f,
        compact && view == ExplorerView.details
            ? ExplorerCompactRow.artSize
            : ExplorerFileItem.artSize(view),
      ),
      name: _nameOf(f, s),
      columns: columns,
      selected: s.isSelected(f.name),
      focused: _ring && _node.hasFocus && _focus == id,
      hovered: _hover == i && _box == null,
      dropTarget: _drop?.item == id,
      faded: cut.contains(f.name),
      hidden: s.isHidden(s.path, f),
      box: _boxes,
      onBox: _pressedBox,
      active: ref.watch(activePaneProvider) == _pane,
      onKeyboard: _node.hasFocus && _focus == id,
      onSelect: () {
        if (!_seen || !_at.containsKey(id)) return;
        _takeKeys();
        _fingers || _picking ? _pickToo(id) : _select(EntrySelection.only(id));
      },
      onOpen: () => _seen ? _open(id) : null,
      editor: !renaming
          ? null
          : KitRenameField(
              key: _editor,
              file: f,
              text: _renamingEnd.isEmpty
                  ? null
                  : f.name.substring(0, f.name.length - _renamingEnd.length),
              tall:
                  _touch &&
                  !compact &&
                  (view == ExplorerView.details ||
                      view == ExplorerView.small ||
                      view == ExplorerView.list),
              textAlign:
                  view == ExplorerView.extraLarge ||
                      view == ExplorerView.large ||
                      view == ExplorerView.medium
                  ? TextAlign.center
                  : TextAlign.start,
              problemWith: (name) => _problemWith(s, f, '$name$_renamingEnd'),
              onDone: (name) => _rename(
                f,
                name == null ? null : '$name$_renamingEnd',
                s: s,
                place: place,
              ),
              onRefused: (why) => ScaffoldMessenger.maybeOf(
                context,
              )?.showSnackBar(SnackBar(content: Text('Not renamed. $why'))),
            ),
    );
    return KeyedSubtree(
      key: ValueKey((id, f.isDir)),
      // Scrolling a half-typed name out of view must not lose it.
      child: renaming ? _KeepAlive(child: item) : item,
    );
  }

  /// The name to show: the new one while a rename is under way, and without its
  /// end when those are off.
  String _nameOf(RcloneFile f, BrowserState s) {
    final name = _renames[_Changing._renameKey(s, f)] ?? f.name;
    final end = hiddenEnd(f, _options);
    return name.length > end.length && name.endsWith(end)
        ? name.substring(0, name.length - end.length)
        : name;
  }

  /// The headings with their rows. Each group is a list of its own, so only the
  /// rows on screen are built.
  List<Widget> _grouped(
    ExplorerGroupsLayout layout,
    BrowserState s,
    double beside,
    Widget Function(int i) row,
  ) {
    final edges = EdgeInsets.only(
      left: layout.inset.dx,
      right: layout.inset.dx + beside,
    );
    return [
      SliverPadding(padding: EdgeInsets.only(top: layout.lead)),
      for (final (g, group) in _groups.indexed) ...[
        SliverPadding(
          key: ValueKey(('heading', group.title)),
          padding: edges,
          sliver: SliverToBoxAdapter(
            child: SizedBox(
              height: layout.head,
              child: ExplorerGroupHeading(
                title: group.title,
                folded: _folded.contains(group.title),
                onFold: () =>
                    _fold(group.title, !_folded.contains(group.title)),
                selected:
                    layout.counts[g] > 0 &&
                    group.files.every((f) => s.isSelected(f.name)),
                hovered: _hoverHeading == g && _box == null,
                focused: _ring && _node.hasFocus && _onHeading == group.title,
              ),
            ),
          ),
        ),
        if (layout.counts[g] > 0)
          SliverPadding(
            key: ValueKey(('group', group.title)),
            padding: edges,
            sliver: SliverFixedExtentList(
              itemExtent: layout.rowHeight,
              delegate: SliverChildBuilderDelegate(
                (context, i) => row(layout.firstOf(g) + i),
                childCount: layout.counts[g],
              ),
            ),
          ),
      ],
      const SliverPadding(padding: EdgeInsets.only(bottom: 28)),
    ];
  }

  Widget _items(BrowserState s, ExplorerView view) {
    final layout = _layout!;
    final columns = view == ExplorerView.details && !_compact
        ? _columns
        : const <ExplorerColumn, double>{};
    final clip = ref.watch(clipboardControllerProvider);
    final cut = {
      if (clip.isCut && clip.remote == s.remote)
        for (final g in clip.folders)
          if (g.parentPath == s.path)
            for (final f in g.files) f.name,
    };
    final besideRows = switch (view) {
      ExplorerView.details => _rowsWidth - _rowWidth,
      ExplorerView.content => _width - _lineWidth(view),
      _ => 0.0,
    };
    Widget list = CustomScrollView(
      key: ValueKey((_place, layout.axis)),
      controller: _scroll,
      scrollDirection: layout.axis,
      // Few files can be pulled down too.
      physics: _fingers && !layout.sideways
          ? const AlwaysScrollableScrollPhysics()
          : null,
      slivers: [
        if (layout is ExplorerGroupsLayout)
          ..._grouped(
            layout,
            s,
            besideRows,
            (i) => _item(s, view, columns, cut, i),
          )
        else
          SliverPadding(
            // Blank space at the end leaves room for a click on "nothing".
            padding: layout.sideways
                ? EdgeInsets.symmetric(
                    horizontal: layout.inset.dx,
                    vertical: layout.inset.dy,
                  )
                : EdgeInsets.fromLTRB(
                    layout.inset.dx,
                    layout.inset.dy,
                    layout.inset.dx + besideRows,
                    28,
                  ),
            sliver: SliverGrid(
              gridDelegate: layout.grid.delegate,
              delegate: SliverChildBuilderDelegate(
                (context, i) => _item(s, view, columns, cut, i),
                childCount: _files.length,
              ),
            ),
          ),
      ],
    );
    if (columns.isNotEmpty) {
      list = SingleChildScrollView(
        controller: _across,
        scrollDirection: Axis.horizontal,
        child: SizedBox(width: _rowsWidth, child: list),
      );
    }
    final c = AircloneTheme.of(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
          child: list,
        ),
        // Over the list, so it hears the wheel first.
        Listener(
          behavior: HitTestBehavior.translucent,
          onPointerSignal: _wheelTurned,
          onPointerPanZoomUpdate: (e) {
            final by = e.panDelta;
            if (layout.sideways && by.dy.abs() > by.dx.abs()) {
              _scrollBy(Offset(-by.dy, 0));
            }
          },
        ),
        if (_box case final box?)
          Positioned.fromRect(
            rect: box.shift(-_shifted),
            child: KitSelectionBox(
              key: const ValueKey('explorer selection box'),
              color: c.primary,
            ),
          ),
      ],
    );
  }

  Map<ExplorerColumn, double> get _columns => ref
      .read(explorerColumnsProvider(_pane))
      .fit(ExplorerColumns.roomIn(_width));

  double get _rowHeight => _compact
      ? ExplorerCompactRow.heightOf(context)
      : math.max(
          ExplorerSizing.of(context).row,
          ExplorerSizing.of(context).textRow * textScaleOf(context),
        );

  double get _rowsWidth => _compact && !_inTree
      ? _width
      : ref.read(explorerColumnsProvider(_pane)).rowsWidth(_width);

  /// One row, blank edges included. On a very wide screen it ends well before
  /// the pane does; what is left is blank space, to click or to draw a box from.
  double get _rowWidth => math.min(
    _rowsWidth,
    math.max(_widestRow, ref.read(explorerColumnsProvider(_pane)).rowsWidth(0)),
  );
  static const _widestRow = 1600.0;

  /// One row of a view that has them under each other.
  double _lineWidth(ExplorerView view) =>
      view == ExplorerView.details ? _rowWidth : math.min(_width, _widestRow);
  double _lineHeight(ExplorerView view) => view == ExplorerView.details
      ? _rowHeight
      : 48 * math.max(1, textScaleOf(context));

  /// Whether a row says that it has the keyboard.
  bool _onItem(BrowserState s) =>
      _flat && _at.containsKey(_focus) || _inTree && s.tree.cursor != null;

  /// Instead of rows, or null when there are some.
  Widget? _message(BrowserState s, {required bool empty}) {
    if (!empty) return null;
    if (s.loading) {
      return _slow
          ? const Center(
              child: SizedBox.square(
                dimension: 22,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          : const SizedBox.expand();
    }
    if (s.error != null && !s.isStale) {
      return ExplorerFolderFailed(
        key: ValueKey(('failed', _place)),
        pane: _pane,
      );
    }
    final c = AircloneTheme.of(context);
    final filtered = s.filter.trim().isNotEmpty;
    if (s.isBigFolderIncomplete) {
      return Align(
        alignment: Alignment.topCenter,
        child: Padding(
          padding: const EdgeInsets.all(Space.x5),
          child: Text(
            filtered ? 'No loaded files match' : 'No loaded files to show',
            style: TextStyle(color: c.textMuted, fontSize: 12),
          ),
        ),
      );
    }
    // "Empty" would be false over a crypt remote with the wrong key.
    if (s.hiddenUndecryptable > 0 && !filtered) {
      return Center(
        child: SingleChildScrollView(
          child: hiddenNamesMessage(c, s.hiddenUndecryptable),
        ),
      );
    }
    return Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: const EdgeInsets.all(Space.x5),
        child: Text(
          filtered ? _noMatches(s) : emptyFolderText(s.leftOutIn(s.path)),
          style: TextStyle(color: c.textMuted, fontSize: 12),
        ),
      ),
    );
  }

  static String _noMatches(BrowserState s) {
    final shown = s.shownIn(s.path, s.entries);
    final hidden = identical(shown, s.entries)
        ? 0
        : s.entries.where((f) => matchesName(f.name, s.filter)).length;
    return switch (hidden) {
      0 => 'No matches',
      1 => 'No matches. 1 hidden item is not shown.',
      _ => 'No matches. $hidden hidden items are not shown.',
    };
  }

  /// The flat views, with everything a mouse does in them.
  Widget _flatArea(BrowserState s, ExplorerView view) {
    var message = _message(s, empty: _files.isEmpty && _groups.isEmpty);
    final rows = message == null;
    if (message != null && _fingers && !s.loading) {
      // An empty folder can be pulled down too.
      message = CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [SliverFillRemaining(child: message)],
      );
    }
    final area = Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: _down,
      onPointerMove: _move,
      onPointerUp: _up,
      onPointerCancel: _cancel,
      child: MouseRegion(
        onHover: (e) {
          _pointer = e.position;
          _updateHover();
        },
        onExit: (_) {
          _pointer = null;
          _updateHover();
        },
        child: GestureDetector(
          key: _areaKey,
          behavior: HitTestBehavior.opaque,
          supportedDevices: touchDevices,
          onLongPressStart: _touchMenu,
          child: NotificationListener<ScrollNotification>(
            onNotification: _scrollChanged,
            child: message ?? _items(s, view),
          ),
        ),
      ),
    );
    return _dropFrame(
      _scrollbars(
        rows: rows,
        wide: rows && view == ExplorerView.details && !_compact,
        child: KitFilesDraggable(
          canStart: () => _press?.drags ?? false,
          start: _startDrag,
          picture: ExplorerDragPicture.new,
          child: area,
        ),
      ),
    );
  }

  /// [wide]: the rows sit in a second scroll view, one level down.
  Widget _scrollbars({
    required bool rows,
    required bool wide,
    required Widget child,
  }) => Scrollbar(
    controller: _across,
    thumbVisibility: wide && _rowsWidth > _width,
    notificationPredicate: (n) => wide && n.depth == 0,
    child: Scrollbar(
      controller: _scroll,
      // Under a finger it shows itself while it moves.
      thumbVisibility: rows && !_fingers,
      notificationPredicate: (n) => rows && n.depth == (wide ? 1 : 0),
      child: child,
    ),
  );

  /// Around the files when a drop would go into the open folder.
  Widget _dropFrame(Widget files) => Stack(
    fit: StackFit.expand,
    children: [
      files,
      if (_drop case final drop? when _dropAt != null && drop.item == null)
        IgnorePointer(
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border.all(
                color: AircloneTheme.of(context).primary,
                width: 2,
              ),
            ),
          ),
        ),
    ],
  );

  /// The folder at [at] of the pane, which is more than its files: over the
  /// titles and notices there is none.
  ({String id, String path})? _folderAt(Offset at) {
    final to = _inFiles(at);
    if (to == null) return null;
    if (_inTree) {
      final row = _treeKey.currentState?.folderAt(to.dy);
      return row == null ? null : (id: row.path, path: row.path);
    }
    final i = _itemAt(to);
    return i == null || !_files[i].isDir
        ? null
        : (id: _ids[i], path: joinPath(_state.path, _files[i].name));
  }

  /// Says over [child] where a drop would go and what it would do. That is all
  /// that takes a drop, so there is none without a label. The gallery and search
  /// results do it their own way, and [says] is false.
  Widget _dropArea(
    BrowserState s, {
    required bool says,
    required Widget child,
  }) {
    final canMove =
        ref.watch(remoteFeaturesProvider(s.remote!.fs)).valueOrNull?['Move'] ==
        true;
    final at = _dropAt;
    return KitDropMonitor(
      remote: s.remote!,
      path: s.path,
      movesItself: canMove,
      folderAt: says ? _folderAt : (_) => null,
      onOver: says ? _dragOver : (_, _) {},
      child: Stack(
        key: _paneKey,
        fit: StackFit.passthrough,
        children: [
          child,
          if (_drop case final drop? when says && at != null)
            Positioned.fill(
              child: CustomSingleChildLayout(
                delegate: KitNearPointer(at),
                child: IgnorePointer(child: ExplorerDropLabel(drop)),
              ),
            ),
        ],
      ),
    );
  }

  /// Under a finger, [files] are listed again when they are pulled down.
  Widget _pulling(Widget files) => _fingers
      ? RefreshIndicator(
          onRefresh: () => refreshPane(ref, widget.pane),
          child: files,
        )
      : files;

  Widget _gallery(BrowserState s) => MediaGallery(
    key: ValueKey(('gallery', _place)),
    entries: s.visibleEntries,
    state: s,
    remote: s.remote!,
    gridSize: s.gridSize,
    onOpen: _ctrl.enterDir,
    onToggle: (f) {
      if (!_seen) return;
      _takeKeys();
      _toggle || _touch && s.hasSelection
          ? _ctrl.toggleSelect(f.name)
          : _ctrl.selectOnly(f.name);
    },
    onSwitchToList: () => _views.choose(_pane, ExplorerView.details),
    onPreview: (f) => _seen ? _openFile(_galleryLoc(s, f)) : null,
    onContextMenu: (f, at) {
      if (!_seen) return;
      if (_touch) {
        if (!s.isSelected(f.name)) _ctrl.toggleSelect(f.name);
        return;
      }
      if (!s.isSelected(f.name)) _ctrl.selectOnly(f.name);
      widget.onItemMenu(_galleryLoc(s, f), at);
    },
    dragPicture: ExplorerDragPicture.new,
    onDropInto: (f, files) => _dropInto(files, joinPath(s.path, f.name)),
    thumbRequestFor: (f) => _thumbsOn(s)
        ? buildThumbRequest(
            s,
            ref.read(engineControllerProvider).client,
            f,
            hydrationAllowed: ref.watch(thumbnailOptInProvider),
          )
        : null,
  );

  Widget _tree(BrowserState s, List<TreeRow> rows) {
    final message = _message(s, empty: rows.isEmpty);
    final clip = ref.watch(clipboardControllerProvider);
    return _dropFrame(
      _scrollbars(
        rows: message == null,
        wide: message == null,
        child:
            message ??
            ScrollConfiguration(
              behavior: ScrollConfiguration.of(
                context,
              ).copyWith(scrollbars: false),
              child: SingleChildScrollView(
                controller: _across,
                scrollDirection: Axis.horizontal,
                child: SizedBox(
                  width: _rowsWidth,
                  child: KitFilesDraggable(
                    canStart: () => _treeKey.currentState?.canDrag ?? false,
                    start: () => _treeKey.currentState?.startDrag(),
                    picture: ExplorerDragPicture.new,
                    child: ExplorerTreeView(
                      key: _treeKey,
                      pane: _ctrl,
                      state: s,
                      rows: rows,
                      place: _place,
                      seen: () => _seen,
                      now: () => _state,
                      columns: _columns,
                      rowHeight: _rowHeight,
                      beside: _rowsWidth - _rowWidth,
                      scroll: _scroll,
                      active: ref.watch(activePaneProvider) == _pane,
                      focused: _node.hasFocus,
                      touch: ExplorerFormScope.of(context).touch,
                      cut: {
                        if (clip.isCut && clip.remote == s.remote)
                          for (final g in clip.folders)
                            for (final f in g.files)
                              joinPath(g.parentPath, f.name),
                      },
                      dropTarget: _drop?.item,
                      artOf: (row) => _art(
                        s.copyWith(path: row.parentPath),
                        row.file,
                        ExplorerFileItem.artSize(ExplorerView.details),
                      ),
                      options: ref.watch(layoutOptionsProvider),
                      onFocus: _takeKeys,
                      onOpenFile: (row) => _openFile(treeLoc(s, row)),
                      onOpenBehind: (row) => _openBehind(row.path),
                      onMenu: (row, at) => _itemMenu(treeLoc(s, row), at),
                    ),
                  ),
                ),
              ),
            ),
      ),
    );
  }

  Widget _searchResults(BrowserState s) =>
      ExplorerFormScope.of(context).touch && s.search.hits.isNotEmpty
      ? ExplorerCompactResults(
          state: s,
          options: ref.watch(layoutOptionsProvider),
          controller: _results,
          artOf: (h) => _art(
            s.copyWith(path: h.parentPath),
            h.entry,
            ExplorerCompactRow.artSize,
          ),
          onOpen: (h) => _seen ? _openHit(h) : null,
          onMenu: (h, at) {
            if (_seen) _itemMenu(searchHitLoc(ref, _pane, h), at);
          },
        )
      : ExplorerSearchResults(
          key: ValueKey(('results', _place)),
          state: s,
          options: ref.watch(layoutOptionsProvider),
          controller: _results,
          rowHeight: _rowHeight,
          artOf: (h) => _art(
            s.copyWith(path: h.parentPath),
            h.entry,
            ExplorerFileItem.artSize(ExplorerView.details),
          ),
          active: ref.watch(activePaneProvider) == _pane,
          focused: _node.hasFocus,
          onSelect: (h) {
            if (!_seen) return;
            _takeKeys();
            _ctrl.selectHit(h);
          },
          onOpen: (h) => _seen ? _openHit(h) : null,
          onOpenBehind: (h) => _openBehind(h.absPath),
          onSort: _ctrl.sortSearch,
          onMenu: (h, at) {
            if (!_seen) return;
            _ctrl.selectHit(h);
            _itemMenu(searchHitLoc(ref, _pane, h), at);
          },
          // One narrow column has these in the strip under its search.
          onStop: _compact ? null : _ctrl.cancelSearch,
          onAgain: _compact ? null : _ctrl.retrySearch,
        );

  /// The column titles of Details, and of the tree with its [rows].
  Widget _header(BrowserState s, [List<TreeRow>? rows]) {
    final byType = _views.byTypeIn(s);
    final entries = rows?.where((r) => r.isEntry).toList();
    final name = _columns[ExplorerColumn.name]!;
    final boxes = _boxes;
    final before = boxes ? ExplorerFileItem.boxRoom : 0.0;
    final picked = s.selectionCount;
    return ExplorerDetailsHeader(
      files: entries == null ? _files : [for (final r in entries) r.file],
      indentOf: entries == null
          ? (_) => before
          : (i) => before + explorerTreeIndent(entries[i], name),
      nameOf: (f) => _nameOf(f, s),
      allChecked: picked == 0
          ? false
          : _folded.isEmpty && picked == (entries ?? _files).length
          ? true
          : null,
      onCheckAll: boxes ? _checkAll : null,
      columns: ref.read(explorerColumnsProvider(_pane)),
      width: _width,
      scroll: _titles,
      sorted: byType != null
          ? ExplorerColumn.type
          : switch (s.sortKey) {
              SortKey.name || SortKey.type => ExplorerColumn.name,
              SortKey.modified => ExplorerColumn.modified,
              SortKey.size => ExplorerColumn.size,
            },
      ascending: byType ?? s.ascending,
      onSort: (column) => _views.sortBy(_pane, switch (column) {
        ExplorerColumn.name => SortKey.name,
        ExplorerColumn.modified => SortKey.modified,
        ExplorerColumn.type => null,
        ExplorerColumn.size => SortKey.size,
      }),
      onResized: () => _redraw(),
    );
  }
}

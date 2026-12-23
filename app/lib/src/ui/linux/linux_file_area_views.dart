part of 'linux_file_area.dart';

/// The widgets of both views, and what is said instead of files.
extension _Drawing on _LinuxFileAreaState {
  /// Photos by date are drawn as everywhere.
  Widget _media(BrowserState s) {
    _layout = null;
    return switch (linuxFolderState(s)) {
      LinuxFolderState.shown => BrowserPane(
        index: _pane,
        showToolbar: false,
        showTabs: false,
      ),
      _ => LinuxFolderMessage(pane: _pane),
    };
  }

  Widget _files(BrowserState s) {
    final options = ref.watch(linuxOptionsProvider);
    final results = s.search.inSubfolders;
    // Asked now, so that the answer is there when something is dragged.
    ref.watch(remoteFeaturesProvider(s.remote!.fs));
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label:
          '${results ? 'Search results' : 'Files'} in '
          '${s.path.isEmpty ? s.remote!.name : s.path.split('/').last}',
      focusable: true,
      focused: _node.hasPrimaryFocus && !_rows.has(_focus),
      child: LayoutBuilder(
        builder: (context, box) {
          final icon = linuxIconSteps;
          final grid = s.viewMode == ViewMode.grid;
          final list = grid
              ? null
              : LinuxListFit.of(
                  context,
                  box.maxWidth,
                  options,
                  icon: icon.list.nearest(s.listSize),
                  results: results,
                  arrows: s.viewMode == ViewMode.tree && !results,
                  menu: _rowMenu(s, box.maxWidth),
                );
          _list = list;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!results && s.hiddenUndecryptable > 0 && _rows.isNotEmpty)
                hiddenNamesBanner(
                  AircloneTheme.of(context),
                  s.hiddenUndecryptable,
                ),
              if (!results && s.isStale)
                staleListingBar(context, ref, _pane, s),
              LinuxResultsNote(search: s.search),
              // There are titles only over something. One alone is no help to a
              // finger: the order is in the view menu.
              if (list != null &&
                  (_rows.isNotEmpty || _waiting(s)) &&
                  !(_input == LinuxInput.touch && list.columns.isEmpty))
                LinuxListHeader(
                  fit: list,
                  sorted: results ? null : s.sortKey,
                  ascending: s.ascending,
                  fullDates: options.fullDates,
                  onSort: results ? null : (key) => _ctrl.setSort(key),
                ),
              Expanded(
                key: const ValueKey('files'),
                child: LayoutBuilder(
                  builder: (context, area) => _area(s, area.biggest, list),
                ),
              ),
              if (box.maxHeight >= 200 * textScaleOf(context))
                ?googleSignInBar(context, ref, s.remote),
            ],
          );
        },
      ),
    );
  }

  /// How wide the button is that opens the menu of a row. It is there where a
  /// right click is not at hand: for fingers, and in a narrow window. While taps
  /// add to a selection there is none, and the strip below has the menu.
  double _rowMenu(BrowserState s, double width) => switch (_input) {
    LinuxInput.touch => linuxPicking(ref, _pane) ? 0 : LinuxSizes.finger,
    LinuxInput.mouse when LinuxScope.of(context).narrow => LinuxSizes.rowMenu,
    _ => 0,
  };

  /// The folder before this one is still on the screen, since this one is on its
  /// way.
  bool _waiting(BrowserState s) =>
      _rows.isEmpty &&
      linuxFolderState(s) == LinuxFolderState.loading &&
      _drawn != null &&
      identical(_drawn!.place.$1, _place.$1);

  Widget _area(BrowserState s, Size size, LinuxListFit? list) {
    final options = ref.watch(linuxOptionsProvider);
    final grid = list == null;
    final results = s.search.inSubfolders;
    final layout = grid
        ? LinuxItemsLayout.grid(
            size.width,
            linuxTileSize(
              context,
              linuxIconSteps.grid.nearest(s.gridSize),
              captions:
                  linuxCaptions(options, results: results).length +
                  (results ? 1 : 0),
            ),
            rightToLeft: Directionality.of(context) == TextDirection.rtl,
          )
        : LinuxItemsLayout.list(
            size.width,
            row: list.row,
            gap: list.gap,
            top:
                LinuxStyle.of(context).size.listTop -
                LinuxStyle.of(context).size.listHeader,
          );
    _shows = (_place, _rows);
    final Widget body;
    if (_rows.isNotEmpty) {
      _setLayout(layout, size.height);
      final now = _drawn = (
        place: _place,
        state: s,
        rows: _rows,
        layout: layout,
        list: list,
      );
      body = _items(now, options);
    } else if (_waiting(s)) {
      _layout = null;
      // Nothing of it can be pressed or read out: every key and command is about
      // the new folder already.
      body = IgnorePointer(
        child: ExcludeSemantics(
          child: Opacity(
            opacity: _slow ? .4 : 1,
            child: _items(_drawn!, options),
          ),
        ),
      );
    } else {
      _layout = null;
      _drawn = null;
      body = const SizedBox.expand();
    }
    final state = linuxFolderState(s);
    final Widget? message = _rows.isNotEmpty
        ? null
        : results || state == LinuxFolderState.shown
        ? LinuxNoResults(pane: _pane)
        : state == LinuxFolderState.loading && !_slow
        ? null
        : LinuxFolderMessage(pane: _pane);
    final box = _box;
    final c = LinuxStyle.of(context).color;
    return KitDragWatch(
      onOver: (files, at, _) => _dragOver(files, at),
      onLeft: _dragLeft,
      child: Stack(
        key: _areaKey,
        fit: StackFit.expand,
        children: [
          KitPressGate(
            open: () => _seen,
            child: KitFilesDraggable(
              canStart: () => _press?.drags ?? false,
              start: _startDrag,
              picture: LinuxDragPicture.new,
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: _down,
                onPointerMove: _move,
                onPointerUp: _up,
                onPointerCancel: _cancel,
                child: MouseRegion(
                  onHover: (e) {
                    _pointer.value = e.localPosition;
                    _updateHover();
                  },
                  onExit: (_) {
                    _pointer.value = null;
                    _updateHover();
                  },
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    excludeFromSemantics: true,
                    supportedDevices: touchDevices,
                    onLongPressStart: _heldDown,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [body, ?message],
                    ),
                  ),
                ),
              ),
            ),
          ),
          // Over the files, so it hears the wheel first.
          Listener(
            behavior: HitTestBehavior.translucent,
            onPointerSignal: _wheelTurned,
          ),
          if (box != null)
            Positioned.fromRect(
              rect: box.shift(Offset(0, -_offset)),
              child: KitSelectionBox(
                key: const ValueKey('linux selection box'),
                color: c.boxLine,
                fill: .2,
              ),
            ),
          // For fingers the strip says it, and this would lie on a file.
          if (_input != LinuxInput.touch || _results)
            IgnorePointer(
              child: LinuxPillCorner(pane: _pane, pointer: _pointer),
            ),
          if (_drop case final drop?) ...[
            if (drop.item == null)
              IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: c.dropFrame,
                      width: LinuxSizes.dropFrame,
                    ),
                  ),
                ),
              ),
            if (_dropAt case final at?)
              CustomSingleChildLayout(
                delegate: KitNearPointer(at),
                child: IgnorePointer(
                  child: LinuxDropLabel(
                    drop,
                    opensIn: _holding != null && !s.remote!.isLocal
                        ? _holdTime
                        : null,
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _items(_Drawn now, LinuxOptions options) {
    final s = now.state;
    final layout = now.layout;
    final style = LinuxStyle.of(context);
    final clip = ref.watch(clipboardControllerProvider);
    final cut = {
      if (clip.isCut && clip.remote == s.remote)
        for (final g in clip.folders)
          for (final f in g.files) joinPath(g.parentPath, f.name),
    };
    final only = s.search.inSubfolders || s.selectionCount == 1;
    final names = ref.watch(layoutOptionsProvider);
    final look = _LookOf(s, cut, names, options, only);
    return ScrollbarTheme(
      data: ScrollbarThemeData(
        thumbColor: WidgetStatePropertyAll(style.color.scrollBar),
        radius: const Radius.circular(LinuxSizes.radius),
        thickness: WidgetStateProperty.resolveWith(
          (on) => on.contains(WidgetState.hovered) ? 8 : 4,
        ),
      ),
      child: Scrollbar(
        controller: _scroll,
        child: ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
          child: CustomScrollView(
            key: ValueKey((now.place, s.search.inSubfolders)),
            controller: _scroll,
            slivers: [
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  layout.start,
                  layout.top,
                  layout.start,
                  style.size.filesEnd,
                ),
                sliver: SliverGrid(
                  gridDelegate: layout.grid.delegate,
                  delegate: SliverChildBuilderDelegate(
                    (context, i) => _item(now, look, i),
                    childCount: now.rows.length,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _item(_Drawn now, _LookOf o, int i) {
    final s = now.state;
    final row = now.rows[i];
    final list = now.list;
    if (row.note case final note?) {
      return LinuxNoteRow(
        key: ValueKey(row.id),
        note: note,
        fit: list!,
        hidden: s.leftOutIn(row.folder),
      );
    }
    final file = row.file!;
    final selected = linuxRowSelected(s, row);
    final focused = _node.hasFocus && _focus == row.id;
    final hidden = s.isHidden(row.folder, file);
    final look = LinuxItemLook(
      index: i,
      hover: _hover,
      selected: selected,
      framed: _framed && focused,
      dropTarget: _drop?.item == row.id,
      pale: hidden || o.cut.contains(row.path),
    );
    final name = shownName(file, o.names);
    final icon = list?.icon ?? linuxIconSteps.grid.nearest(s.gridSize);
    final art = LinuxItemArt(
      remote: s.remote!,
      folder: row.folder,
      file: file,
      size: icon,
    );
    final open = s.tree.expanded.contains(row.path);
    final Widget item;
    if (list != null) {
      item = LinuxListRow(
        row: row,
        name: name,
        art: art,
        fit: list,
        look: look,
        open: open,
        loading: s.tree.loading.contains(row.path),
        fullDates: o.options.fullDates,
      );
    } else {
      final lines = selected && o.only
          ? LinuxSizes.tileNameLines
          : LinuxSizes.tileRowLines;
      // As high as its own name, so that a short one has no ground under it.
      item = OverflowBox(
        minHeight: 0,
        maxHeight: double.infinity,
        minWidth: now.layout.itemWidth,
        maxWidth: now.layout.itemWidth,
        alignment: Alignment.topCenter,
        child: LinuxGridTile(
          row: row,
          name: name,
          art: art,
          icon: icon,
          look: look,
          captions: linuxCaptions(o.options, results: s.search.inSubfolders),
          showsFolder: s.search.inSubfolders,
          fullDates: o.options.fullDates,
          nameLines: lines,
        ),
      );
    }
    return Semantics(
      key: ValueKey((row.id, file.isDir)),
      container: true,
      excludeSemantics: true,
      label: [
        name,
        linuxKind(file),
        ?switch (linuxSize(file)) {
          '' => null,
          final size => size,
        },
        if (row.where != null) linuxWhere(row),
        if (hidden) 'hidden',
      ].join(', '),
      selected: selected,
      focused: focused,
      expanded: row.tree != null && file.isDir ? open : null,
      onTap: () {
        _node.requestFocus();
        _select(EntrySelection.only(row.id));
      },
      customSemanticsActions: {
        const CustomSemanticsAction(label: 'Open'): () => _open(row.id),
        const CustomSemanticsAction(label: 'Menu'): () => _rowMenuOf(i),
      },
      child: item,
    );
  }
}

/// What every item is drawn by.
class _LookOf {
  const _LookOf(this.s, this.cut, this.names, this.options, this.only);
  final BrowserState s;

  /// The paths of what was cut and not pasted yet.
  final Set<String> cut;
  final LayoutOptions names;
  final LinuxOptions options;

  /// Not more than one item is selected.
  final bool only;
}

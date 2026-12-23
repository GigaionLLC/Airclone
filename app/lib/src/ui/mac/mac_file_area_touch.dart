part of 'mac_file_area.dart';

/// What fingers do in the files, where the window is made for them: a tap opens,
/// or picks in Select mode; a hold opens the menu, and on a tablet moving on from
/// there drags.
///
/// A tap and a hold are about what the finger went down on. That may have moved
/// from under it since, or be gone, and then nothing happens: neither to what is
/// there now, nor in a folder or tab that came to the front meanwhile.
extension _Touching on _MacFileAreaState {
  MacScope get _scope => MacScope.read(context);
  bool get _fingers => _scope.input == MacInput.touch;
  bool get _compact => _scope.compact;
  MacHead? get _head => MacHead.read(context);

  bool get _picks => macPicks(_state, ref.read(macSelectingProvider(_pane)));

  void _fingerDown(PointerDownEvent e, String? id, Offset content) {
    // It stopped files that were moving by themselves. That is all it is for.
    if (_halted) return _forgetClick();
    final picks = _picks;
    final dir = id == null ? null : _rows[_at[id]!].isDir;
    final onHead = content.dy < (_head?.height ?? 0);
    _press = _Press(
      pointer: e.pointer,
      global: e.position,
      content: content,
      id: id,
      dir: dir,
      touch: true,
      onUp: () {
        if (onHead) return _head?.onTap?.call();
        if (id == null || !_still(id, dir) || picks != _picks) return;
        picks ? _pickToo(id) : _openTouched(id);
      },
    );
  }

  /// The item is there, and is not a file in the place of a folder.
  bool _still(String id, bool? dir) {
    final i = _at[id];
    return i != null && _rows[i].isDir == dir;
  }

  void _pickToo(String id) {
    ref.read(macSelectingProvider(_pane).notifier).picked();
    _select(_selection.click(_entries, id, toggle: true), toggled: id);
  }

  void _openTouched(String id) {
    // The strip of the gallery shows an item large first.
    if (_view == MacView.gallery && _focus != id && !_rows[_at[id]!].isDir) {
      return _redraw(() => _focus = _anchor = id);
    }
    _open(id);
  }

  /// Of the photos by date, which hear of taps themselves.
  void _photoTapped(RcloneFile f, VoidCallback open) {
    if (!_fingers || !_picks) return open();
    ref.read(macSelectingProvider(_pane).notifier).picked();
    _ctrl.toggleSelect(f.name);
  }

  /// A finger rested where it went down. What can be dragged from there, if
  /// anything.
  PaneDragData? _held(Offset at) {
    final press = _press;
    _press = null;
    _heldMenu = false;
    if (press == null || _laidOut != _place || _state.remote == null) {
      return null;
    }
    final id = press.id;
    if (id != null && !_still(id, press.dir)) return null;
    if (id == null && press.content.dy < (_head?.height ?? 0)) return null;
    unawaited(HapticFeedback.selectionClick());
    final open = KitFloats.instance.length;
    _openMenu(id, at);
    _heldMenu = KitFloats.instance.length > open;
    return id == null || _view == MacView.results ? null : _filesWith(id);
  }

  /// The one called [id], or everything that is selected with it in its folder.
  PaneDragData _filesWith(String id) {
    final s = _state;
    final row = _rows[_at[id]!];
    return PaneDragData(
      s.remote!,
      row.parentPath,
      !_isSelected(s, row)
          ? [row.file]
          : [
              for (final r in _rows)
                if (r.isEntry &&
                    r.parentPath == row.parentPath &&
                    _isSelected(s, r))
                  r.file,
            ],
    );
  }

  /// The finger moved on: no menu was wanted.
  void _draggedOn() {
    if (_heldMenu) KitFloats.instance.closeLast();
    _heldMenu = false;
  }

  /// Files that move by themselves came to rest. When a finger did that, this is
  /// told before [_down] hears of it.
  bool _scrollEnded(ScrollNotification n) {
    if (n is ScrollEndNotification) {
      _halted = true;
      scheduleMicrotask(() => _halted = false);
    }
    return false;
  }

  /// What stands above the files goes along with them.
  void _tellHead() {
    final head = _head;
    if (head != null) head.scrolled.value = _offset;
  }

  // ---- Drawing ----

  /// Pulled down at its top, the folder is listed again.
  Widget _pulling(BrowserState s, Widget items, {required bool message}) {
    if (!_fingers || (_layout?.sideways ?? false)) return items;
    final above = _head?.height ?? 0;
    return RefreshIndicator(
      edgeOffset: above,
      color: MacStyle.of(context).accent,
      onRefresh: () => refreshPane(ref, _pane),
      // A message scrolls by itself where it does not fit.
      notificationPredicate: (n) =>
          n.metrics.axis == Axis.vertical && (message || n.depth == 0),
      child: !message
          ? items
          : CustomScrollView(
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.only(top: above),
                  sliver: SliverFillRemaining(child: items),
                ),
              ],
            ),
    );
  }

  /// Rows with two lines instead of columns.
  Widget _compactList(BrowserState s, Size room) {
    final layout = KitItemLayout.rows(
      room.width,
      MacCompactRow.heightOf(context),
      inset: Offset(0, MacHead.of(context)?.height ?? 0),
    );
    _setLayout(layout);
    final picks = _fingers && watchMacPicks(ref, _pane);
    return _bar(
      _scroll,
      Axis.vertical,
      top: layout.lead,
      child: _area(
        s,
        ListView.builder(
          key: ValueKey(_place),
          controller: _scroll,
          padding: EdgeInsets.only(top: layout.lead, bottom: Space.x5),
          itemExtent: layout.stride,
          itemCount: _rows.length,
          itemBuilder: (_, i) {
            final item = _item(s, i);
            return _keyed(
              i,
              MacCompactRow(item: item, ticked: picks ? item.selected : null),
            );
          },
        ),
      ),
    );
  }

  /// A tick in the corner of an icon, while items are being picked.
  Widget _ticked(BrowserState s, int i, Widget tile) =>
      !_fingers || !watchMacPicks(ref, _pane)
      ? tile
      : Stack(
          children: [
            Positioned.fill(child: tile),
            PositionedDirectional(
              top: 2,
              end: 6,
              child: MacTick(on: _isSelected(s, _rows[i])),
            ),
          ],
        );
}

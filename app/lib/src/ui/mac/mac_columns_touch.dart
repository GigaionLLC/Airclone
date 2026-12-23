part of 'mac_columns.dart';

/// What fingers do in the columns: a tap opens a folder beside its own or looks
/// at a file, a hold opens the menu, and moving on from there drags. All of it is
/// about what the finger went down on.
extension _Touching on _MacColumnsState {
  bool get _fingers => MacScope.read(context).input == MacInput.touch;

  /// Whether the folder still has [path], and what it is there.
  RcloneFile? _fileAt(String folder, String path) {
    final listing = _view?.state.listings[folder];
    final row = listing?.rowOf(path);
    return row == null ? null : listing!.rows![row];
  }

  void _tapped(String folder, String? path) {
    final view = _view;
    // Beside the rows is where one misses.
    if (view == null || path == null) return;
    final file = _fileAt(folder, path);
    if (file == null) return;
    if (ref.read(macSelectingProvider(_pane)) != null) {
      ref.read(macSelectingProvider(_pane).notifier).picked();
      return _ctrl.clickInColumns(path, toggle: true);
    }
    _ctrl.clickInColumns(path);
    if (!file.isDir) _openFile(folder, file);
  }

  PaneDragData? _fingerHeld(Offset at) {
    final press = _press;
    _press = null;
    _heldMenu = false;
    // That of an earlier drag, until a label says where this one goes.
    _lastDrop.forget();
    final view = _view;
    if (press == null || view == null || !identical(press.view, view)) {
      return null;
    }
    final folder = press.column.folder;
    final path = press.path;
    final file = path == null ? null : _fileAt(folder, path);
    if (path != null && file == null) return null;
    unawaited(HapticFeedback.selectionClick());
    final open = KitFloats.instance.length;
    unawaited(_openMenu(folder, path, at));
    _heldMenu = KitFloats.instance.length > open;
    if (path == null) return null;
    return PaneDragData(
      _state.remote!,
      folder,
      view.state.isSelected(path)
          ? [for (final r in view.state.selectedRows) r.file]
          : [file!],
    );
  }

  /// The finger moved on: no menu was wanted.
  void _draggedOn() {
    if (_heldMenu) KitFloats.instance.closeLast();
    _heldMenu = false;
  }

  /// See the same in the other views.
  bool _scrollEnded(ScrollNotification n) {
    if (n is ScrollEndNotification) {
      _halted = true;
      scheduleMicrotask(() => _halted = false);
    }
    return false;
  }
}

import 'dart:math' as math;

import 'package:airclone_rc/airclone_rc.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../state/browser_controller.dart';
import '../../state/diagnostics.dart' show redactSensitive;
import '../../state/explorer_view.dart';
import '../../state/hidden_files.dart' show emptyFolderText;
import '../../state/layout_options.dart';
import '../../state/type_to_find.dart';
import '../commands/primary_key.dart';
import '../layout_kit/touch.dart';
import '../commands/entry_target.dart';
import '../pane_drag.dart';
import 'explorer_file_area_details.dart';
import 'explorer_file_area_layout.dart';
import 'explorer_file_area_tile.dart';
import 'explorer_file_area_touch.dart';
import 'explorer_style.dart';

/// How far each level is moved in.
const double _step = 18;
const double _arrow = 18;

/// What the narrowest name keeps, however deep it is.
const double _leastName = 140;

/// How far the row's icon is moved in, in a Name column [name] wide.
double explorerTreeIndent(TreeRow row, double name) =>
    math.min(row.depth * _step, math.max(0, name - _leastName)) + _arrow;

/// The rows of the Tree view, every folder in the order the columns say.
///
/// A folder is sorted again only when its listing or the order has changed.
class ExplorerTreeRows {
  final _sorted = Expando<(Object, List<RcloneFile>)>();

  List<TreeRow> of(BrowserState s, {bool? byType}) {
    final order = (s.sortKey, s.ascending, byType, s.orderedFolderSizes);
    List<RcloneFile> sorted(String folder, List<RcloneFile> files) {
      if (_sorted[files] case (final by, final rows) when by == order) {
        return rows;
      }
      final rows = explorerOrder(
        files,
        key: s.sortKey,
        folderBytes: (f) => s.folderBytesAt(folder, f),
        ascending: s.ascending,
        byType: byType,
      );
      _sorted[files] = (order, rows);
      return rows;
    }

    return flattenTree(
      rootPath: s.path,
      rootEntries: sorted(s.path, s.shownIn(s.path, s.entries)),
      tree: s.tree.copyWith(
        children: {
          for (final MapEntry(:key, :value) in s.tree.children.entries)
            if (s.tree.expanded.contains(key))
              key: sorted(key, s.shownIn(key, value)),
        },
      ),
      filter: s.filter,
    );
  }
}

/// Folders that unfold in place, drawn like the rows of Details. The keyboard
/// stays with the file area, which passes its keys to
/// [ExplorerTreeViewState.key].
class ExplorerTreeView extends StatefulWidget {
  const ExplorerTreeView({
    super.key,
    required this.pane,
    required this.state,
    required this.rows,
    this.place,
    this.seen = _always,
    this.now,
    required this.columns,
    required this.rowHeight,
    this.beside = 0,
    required this.scroll,
    required this.active,
    required this.focused,
    this.touch = false,
    required this.cut,
    required this.dropTarget,
    required this.artOf,
    this.options = const LayoutOptions(),
    required this.onFocus,
    required this.onOpenFile,
    required this.onOpenBehind,
    required this.onMenu,
  });

  final BrowserController pane;
  final BrowserState state;
  final List<TreeRow> rows;

  /// The tab, remote and folder these are the rows of.
  final Object? place;

  /// Whether they still are. For a moment after another tab or folder was chosen
  /// they are not, and the same paths can be over there.
  final bool Function() seen;
  static bool _always() => true;

  /// The pane as it is, which can be a frame ahead of [state]. The second of two
  /// quick keys goes on from where the first one went.
  final BrowserState Function()? now;
  final Map<ExplorerColumn, double> columns;
  final double rowHeight;

  /// Blank space after the rows.
  final double beside;
  final ScrollController scroll;

  /// Whether commands act on this pane.
  final bool active;

  /// Whether the file area has the keyboard.
  final bool focused;

  /// Used with fingers: a long press starts picking rows, and a button on each
  /// has the menu.
  final bool touch;

  /// Paths that were cut and not pasted yet.
  final Set<String> cut;

  /// The path of the folder that a drop now would go into.
  final String? dropTarget;
  final Widget Function(TreeRow row) artOf;
  final LayoutOptions options;
  final VoidCallback onFocus;
  final void Function(TreeRow row) onOpenFile;

  /// A folder, in a tab behind this one.
  final void Function(TreeRow row) onOpenBehind;
  final void Function(TreeRow row, Offset at) onMenu;

  /// Blank space above the first row, as in Details.
  static const double top = 4;

  @override
  State<ExplorerTreeView> createState() => ExplorerTreeViewState();
}

class ExplorerTreeViewState extends State<ExplorerTreeView> {
  final _typing = TypeToFind();
  bool _ring = false;
  String? _hover;

  /// Where a selection made with Shift starts.
  String? _anchor;

  /// The row a mouse button went down on, and what its release still has to do.
  /// Only a mouse drags: a finger scrolls, and holding it picks the row.
  ({TreeRow row, Offset at, bool drags, VoidCallback? onUp})? _press;
  ({String path, Duration time})? _click;

  BrowserState get _now => widget.now?.call() ?? widget.state;
  TreeState get _tree => _now.tree;
  BrowserController get _pane => widget.pane;

  static bool get _toggles => primaryPressed();
  bool get _boxes => widget.options.checkBoxes && !widget.touch;

  int _indexOf(String? path) => path == null
      ? -1
      : widget.rows.indexWhere((r) => r.isEntry && r.path == path);

  /// The folder at [y] from the top of the view.
  TreeRow? folderAt(double y) {
    final i =
        (y + widget.scroll.offset - ExplorerTreeView.top) / widget.rowHeight;
    if (i < 0 || i >= widget.rows.length) return null;
    final row = widget.rows[i.floor()];
    return row.isDir ? row : null;
  }

  /// Rows are being picked with fingers: a tap picks one more or lets it go.
  bool get _picking => widget.touch && _pickMode && _tree.selected.isNotEmpty;
  late bool _pickMode = _tree.selected.length > 1;

  @override
  void didUpdateWidget(ExplorerTreeView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.place != widget.place) {
      // The same path can be here too.
      _press = null;
      _click = null;
      _anchor = null;
      _onArrow = null;
      _typing.reset();
      _pickMode = _tree.selected.length > 1;
    }
    if (_tree.selected.isEmpty) _pickMode = false;
    if (oldWidget.state.tree.cursor != _tree.cursor) {
      _reveal(_indexOf(_tree.cursor));
    }
  }

  void _reveal(int i) {
    if (i < 0) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !widget.scroll.hasClients) return;
      final p = widget.scroll.position;
      final top = i == 0 ? 0.0 : ExplorerTreeView.top + i * widget.rowHeight;
      final bottom = ExplorerTreeView.top + (i + 1) * widget.rowHeight;
      final to = top < p.pixels
          ? top
          : bottom > p.pixels + p.viewportDimension
          ? bottom - p.viewportDimension
          : p.pixels;
      if (to != p.pixels) p.jumpTo(to.clamp(0, p.maxScrollExtent));
    });
  }

  // ---- Selecting ----

  void _selectOnly(String path) {
    _anchor = path;
    _pane.selectTreeOnly(path);
  }

  /// Everything from the anchor to [path], which gets the keyboard.
  void _selectTo(String path) {
    final from = _indexOf(_anchor ?? _tree.cursor);
    final to = _indexOf(path);
    if (from < 0 || to < 0) return _selectOnly(path);
    _anchor = widget.rows[from].path;
    _pane.setTreeSelection({
      for (var i = math.min(from, to); i <= math.max(from, to); i++)
        if (widget.rows[i].isEntry) widget.rows[i].path,
    }, cursor: path);
  }

  void _open(TreeRow row) =>
      row.isDir ? _pane.toggleExpand(row.path) : widget.onOpenFile(row);

  // ---- Pointer ----

  void _down(TreeRow row, PointerDownEvent e) {
    widget.onFocus();
    _typing.reset();
    if (_ring) setState(() => _ring = false);
    final path = row.path;
    if (e.buttons == kSecondaryMouseButton) {
      _click = null;
      if (!_now.isTreeSelected(path)) _selectOnly(path);
      return;
    }
    if (e.buttons == kMiddleMouseButton) {
      if (row.isDir) {
        _press = (
          row: row,
          at: e.position,
          drags: false,
          onUp: () => widget.onOpenBehind(row),
        );
      }
      return;
    }
    if (e.buttons != kPrimaryButton) return;
    // With an Apple keyboard, Ctrl and a click is a right click.
    if (isAppleKeys && HardwareKeyboard.instance.isControlPressed) {
      _click = null;
      _press = (
        row: row,
        at: e.position,
        drags: false,
        onUp: () => _menu(row, e.position),
      );
      return;
    }
    final toggle = _toggles;
    final extend = HardwareKeyboard.instance.isShiftPressed;
    final last = _click;
    _click = toggle || extend ? null : (path: path, time: e.timeStamp);
    final twice =
        _click != null &&
        last?.path == path &&
        e.timeStamp - last!.time <= const Duration(milliseconds: 500);
    if (twice) _click = null;
    if (touchesScreen(e.kind)) {
      // A finger may be about to scroll, so it does things when lifted.
      _press = (
        row: row,
        at: e.position,
        drags: false,
        onUp: () => _picking
            ? _pick(path)
            : twice
            ? _open(row)
            : _selectOnly(path),
      );
      return;
    }
    if (twice) return _open(row);
    final selected = _now.isTreeSelected(path);
    void pick() {
      if (extend) return _selectTo(path);
      if (!toggle) return _selectOnly(path);
      _anchor = path;
      _pane.toggleTreeSelect(path);
    }

    // Dragging takes the whole selection, so only a release narrows it.
    final later = selected && !extend;
    if (!later) pick();
    _press = (row: row, at: e.position, drags: true, onUp: later ? pick : null);
  }

  void _up(TreeRow row, PointerUpEvent e) {
    final press = _press;
    _press = null;
    if (!widget.seen()) return;
    if (press == null || press.row.path != row.path) return;
    press.onUp?.call();
  }

  /// A finger that scrolls does nothing when it is lifted, also not back where
  /// it began.
  void _move(PointerMoveEvent e) {
    final press = _press;
    if (press == null || !touchesScreen(e.kind)) return;
    if ((e.position - press.at).distance > fingerSlop(context)) {
      _press = _click = null;
    }
  }

  void _held(TreeRow row, LongPressStartDetails d) {
    _press = _click = null;
    if (!widget.seen()) return;
    if (widget.touch) {
      HapticFeedback.selectionClick();
      final more = _picking;
      setState(() => _pickMode = true);
      if (_now.isTreeSelected(row.path)) return;
      return more ? _pick(row.path) : _selectOnly(row.path);
    }
    _menu(row, d.globalPosition);
  }

  void _pick(String path) {
    _anchor = path;
    _pane.toggleTreeSelect(path);
  }

  void _menu(TreeRow row, Offset at) {
    if (!widget.seen()) return;
    if (!_now.isTreeSelected(row.path)) _selectOnly(row.path);
    widget.onMenu(row, at);
  }

  bool get canDrag => _press?.drags ?? false;

  /// What a drag from the pressed row carries: the selected rows, each from the
  /// folder it is in.
  PaneDragData? startDrag() {
    final row = _press?.row;
    _press = _click = null;
    final remote = widget.state.remote;
    if (row == null || remote == null || !widget.seen()) return null;
    final picked = _now.selectedTreeRows;
    return dragOf(
      remote,
      row,
      picked.any((r) => r.path == row.path) ? picked : [row],
    );
  }

  // ---- Keyboard ----

  /// The next entry after [from], over the lines that are not one, or -1.
  int _next(int from, int by) {
    for (var i = from + by; i >= 0 && i < widget.rows.length; i += by) {
      if (widget.rows[i].isEntry) return i;
    }
    return -1;
  }

  void _moveTo(int i) {
    if (i < 0) return;
    setState(() => _ring = true);
    final path = widget.rows[i].path;
    HardwareKeyboard.instance.isShiftPressed
        ? _selectTo(path)
        : _toggles
        ? _pane.setTreeCursor(path)
        : _selectOnly(path);
  }

  /// Whether [e] was for the tree. Alt and Backspace never get here.
  bool key(KeyEvent e) {
    final rows = widget.rows;
    final at = _indexOf(_tree.cursor);
    final row = at < 0 ? null : rows[at];
    final page = widget.scroll.hasClients
        ? widget.scroll.position.viewportDimension ~/ widget.rowHeight - 1
        : 1;
    int jump(int by) {
      var i = at;
      for (var n = 0; n < math.max(1, page); n++) {
        final next = _next(i, by);
        if (next < 0) break;
        i = next;
      }
      return i;
    }

    switch (e.logicalKey) {
      case LogicalKeyboardKey.arrowDown:
        _moveTo(_next(at, 1));
      case LogicalKeyboardKey.arrowUp:
        _moveTo(_next(at < 0 ? rows.length : at, -1));
      case LogicalKeyboardKey.home:
        _moveTo(_next(-1, 1));
      case LogicalKeyboardKey.end:
        _moveTo(_next(rows.length, -1));
      case LogicalKeyboardKey.pageDown:
        _moveTo(jump(1));
      case LogicalKeyboardKey.pageUp:
        _moveTo(jump(-1));
      case LogicalKeyboardKey.arrowRight when row != null && !_toggles:
        if (!row.isDir) return true;
        if (!_tree.expanded.contains(row.path)) {
          _pane.expandNode(row.path);
        } else if (_next(at, 1) case final i
            when i >= 0 && rows[i].depth > row.depth) {
          _moveTo(i);
        }
      case LogicalKeyboardKey.arrowLeft when row != null && !_toggles:
        if (row.isDir && _tree.expanded.contains(row.path)) {
          _pane.collapseNode(row.path);
        } else if (row.depth > 0) {
          _moveTo(_indexOf(row.parentPath));
        }
      case LogicalKeyboardKey.space when row != null && !_typing.isActive:
        setState(() => _ring = true);
        _anchor = row.path;
        if (_toggles || !_now.isTreeSelected(row.path)) {
          _pane.toggleTreeSelect(row.path);
        }
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter
          when row != null && !_toggles:
        // Holding the key down must not fold and unfold.
        if (e is KeyDownEvent) _open(row);
      default:
        return !_toggles && _type(e.character);
    }
    return true;
  }

  bool _type(String? character) => _found(
    _typing.type(
      character ?? '',
      count: widget.rows.length,
      nameAt: _nameAt,
      current: _cursor,
    ),
  );

  /// Takes back the last letter typed. False when nothing is being typed.
  bool untype() =>
      _typing.isActive &&
      _found(
        _typing.backspace(
          count: widget.rows.length,
          nameAt: _nameAt,
          current: _cursor,
        ),
      );

  String? _nameAt(int i) => widget.rows[i].entry?.name;
  int? get _cursor => switch (_indexOf(_tree.cursor)) {
    -1 => null,
    final i => i,
  };

  bool _found(TypeToFindResult? found) {
    if (found?.index case final i?) {
      setState(() => _ring = true);
      _selectOnly(widget.rows[i].path);
    }
    return found != null;
  }

  /// The row the keyboard is on, for the menu key, and where it is.
  (TreeRow, Offset)? get cursorRow {
    final i = _indexOf(_tree.cursor);
    if (i < 0 || !_now.isTreeSelected(widget.rows[i].path)) return null;
    final box = context.findRenderObject()! as RenderBox;
    final y =
        ExplorerTreeView.top + i * widget.rowHeight - widget.scroll.offset;
    return (
      widget.rows[i],
      box.localToGlobal(Offset(40, y.clamp(0, box.size.height) + 20)),
    );
  }

  // ---- Drawing ----

  Widget _arrowOf(ExplorerStyle s, TreeRow row) {
    final path = row.path;
    final open = _tree.expanded.contains(path);
    final Widget glyph;
    if (!row.isDir) {
      glyph = const SizedBox();
    } else if (_tree.loading.contains(path)) {
      glyph = SizedBox.square(
        dimension: 10,
        child: CircularProgressIndicator(
          strokeWidth: 1.5,
          color: s.c.primary,
          semanticsLabel: 'Loading',
        ),
      );
    } else {
      glyph = Icon(
        open
            ? FluentIcons.chevron_down_12_regular
            : FluentIcons.chevron_right_12_regular,
        size: 10,
        color: _tree.errors.containsKey(path) ? s.c.error : s.c.textMuted,
      );
    }
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (e) {
        if (!row.isDir || e.buttons != kPrimaryButton) return;
        _onArrow = e.pointer;
        widget.onFocus();
        if (!touchesScreen(e.kind)) {
          _pane.toggleExpand(path);
          return;
        }
        _press = (
          row: row,
          at: e.position,
          drags: false,
          onUp: () => _pane.toggleExpand(path),
        );
      },
      child: SizedBox(
        width: _arrow,
        height: double.infinity,
        child: Center(child: glyph),
      ),
    );
  }

  /// The pointer that went down on an arrow or a menu button, which selects
  /// nothing.
  int? _onArrow;

  Widget _entry(ExplorerStyle s, TreeRow row) {
    final path = row.path;
    final name = widget.columns[ExplorerColumn.name]!;
    final selected = widget.state.isTreeSelected(path);
    final onIt = widget.focused && _tree.cursor == path;
    return Listener(
      onPointerDown: (e) => e.pointer == _onArrow ? null : _down(row, e),
      onPointerMove: _move,
      onPointerUp: (e) => _up(row, e),
      onPointerCancel: (_) => _press = null,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = path),
        onExit: (_) => _hover == path ? setState(() => _hover = null) : null,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onSecondaryTapUp: (d) => _menu(row, d.globalPosition),
          child: GestureDetector(
            excludeFromSemantics: true,
            supportedDevices: touchDevices,
            onLongPressStart: (d) => _held(row, d),
            child: ExplorerFileItem(
              file: row.file,
              sizeAt: (remote: widget.state.remote!, path: path),
              view: ExplorerView.details,
              art: widget.artOf(row),
              name: shownName(row.file, widget.options),
              hidden: widget.state.isHidden(row.parentPath, row.file),
              box: _boxes,
              onBox: (e) {
                if (e.buttons != kPrimaryButton || touchesScreen(e.kind)) {
                  return;
                }
                _onArrow = e.pointer;
                _click = null;
                widget.onFocus();
                _pick(path);
              },
              columns: widget.columns,
              leading: Row(
                children: [
                  SizedBox(width: explorerTreeIndent(row, name) - _arrow),
                  _arrowOf(s, row),
                ],
              ),
              leadingWidth: explorerTreeIndent(row, name),
              expanded: row.isDir ? _tree.expanded.contains(path) : null,
              selected: selected,
              ticked: _picking ? selected : null,
              corner: !widget.touch
                  ? null
                  : ExplorerItemCorner(
                      name: shownName(row.file, widget.options),
                      ticked: _picking ? selected : null,
                      onDown: (e) {
                        _onArrow = e.pointer;
                        widget.onFocus();
                      },
                      onMenu: (at) => _menu(row, at),
                    ),
              onKeyboard: onIt,
              focused: _ring && onIt,
              hovered: _hover == path,
              dropTarget: widget.dropTarget == path,
              faded: widget.cut.contains(path),
              active: widget.active,
              onSelect: () {
                if (!widget.seen()) return;
                widget.onFocus();
                _picking ? _pick(path) : _selectOnly(path);
              },
              onOpen: () => widget.seen() ? _open(row) : null,
            ),
          ),
        ),
      ),
    );
  }

  Widget _line(ExplorerStyle s, TreeRow row) {
    final bad = row.kind == TreeRowKind.error;
    final why = redactSensitive(row.message);
    final text = Text(
      !bad
          ? emptyFolderText(widget.state.leftOutIn(row.parentPath))
          : row.stale
          ? 'May be out of date. Could not refresh this folder: $why'
          : 'Could not show this folder: $why',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: 12, color: bad ? s.c.error : s.c.textMuted),
    );
    return Padding(
      padding: EdgeInsets.only(
        left: 8 + explorerTreeIndent(row, widget.columns[ExplorerColumn.name]!),
        right: 8,
      ),
      child: Align(
        alignment: Alignment.centerLeft,
        child: bad ? Tooltip(message: why, child: text) : text,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = ExplorerStyle.of(context);
    return ListView.builder(
      controller: widget.scroll,
      padding: EdgeInsets.fromLTRB(
        explorerDetailsInset,
        ExplorerTreeView.top,
        explorerDetailsInset + widget.beside,
        28,
      ),
      itemExtent: widget.rowHeight,
      itemCount: widget.rows.length,
      itemBuilder: (_, i) {
        final row = widget.rows[i];
        return KeyedSubtree(
          key: ValueKey(row.key),
          child: row.isEntry ? _entry(s, row) : _line(s, row),
        );
      },
    );
  }
}

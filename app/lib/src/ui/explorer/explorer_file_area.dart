import 'dart:async';
import 'dart:math' as math;

import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/models/job.dart';
import '../../rclone/models/remote.dart';
import '../../state/browser_controller.dart';
import '../../state/clipboard_controller.dart';
import '../../state/cloud_placeholder.dart';
import '../../state/engine_controller.dart';
import '../../state/entry_selection.dart';
import '../../state/explorer_view.dart';
import '../../state/file_ops.dart';
import '../../state/folder_outcome.dart';
import '../../state/list_navigation.dart';
import '../../state/remote_features.dart';
import '../../state/thumbnail_prefs.dart';
import '../../state/type_to_find.dart';
import '../browser_pane.dart' show buildThumbRequest;
import '../browser_transfer_actions.dart';
import '../column_header.dart' show SortKey;
import '../commands/entry_target.dart';
import '../commands/file_actions.dart';
import '../commands/window_scope.dart';
import '../file_icon.dart' show kOnlineOnlyIcon;
import '../folder_thumbnail.dart';
import '../listing_notices.dart';
import '../media_gallery.dart';
import '../native_drag.dart';
import '../op_failure.dart';
import '../pane_drag.dart';
import '../pane_search_box.dart';
import '../paste_action.dart';
import '../reveal_row.dart';
import '../theme/tokens.dart';
import '../thumbnail_image.dart';
import '../touch.dart';
import 'explorer_compact_row.dart';
import 'explorer_compact_search.dart';
import 'explorer_compact_sheet.dart';
import 'explorer_file_area_details.dart';
import 'explorer_file_area_drag.dart';
import 'explorer_file_area_failed.dart';
import 'explorer_file_area_layout.dart';
import 'explorer_file_area_rename.dart';
import 'explorer_file_area_tile.dart';
import 'explorer_file_area_touch.dart';
import 'explorer_file_area_tree.dart';
import 'explorer_form.dart';
import 'explorer_icons.dart';
import 'explorer_search_results.dart';
import 'explorer_style.dart';

/// Opens the menu of an entry at a global position. The entry is selected
/// already, so a menu for a part of the selection acts on all of it.
typedef ExplorerItemMenu = void Function(EntryLoc item, Offset at);

/// Opens the menu of the open folder at a global position.
typedef ExplorerFolderMenu = void Function(Offset at);

/// The files of pane [pane] in the Explorer layout: every view, selection, the
/// keyboard, dragging, renaming in place, and what to say when there is nothing
/// to show.
///
/// It draws nothing for a pane without a folder (This PC) or with a console.
///
/// **What is highlighted is the pane's own selection**, read back from the pane
/// on every change and never kept here, because Delete and Cut act on that.
/// Kept here is only where the keyboard is.
class ExplorerFileArea extends ConsumerStatefulWidget {
  const ExplorerFileArea({
    super.key,
    required this.pane,
    required this.onItemMenu,
    required this.onFolderMenu,
  });

  final int pane;
  final ExplorerItemMenu onItemMenu;
  final ExplorerFolderMenu onFolderMenu;

  /// How long a folder may take to list before that is mentioned.
  static const quiet = Duration(milliseconds: 300);

  @override
  ConsumerState<ExplorerFileArea> createState() => _ExplorerFileAreaState();
}

/// One tab at one folder.
typedef _Place = (Object tab, String? fs, String path);

/// Starts a folder at its remembered place, with no jump on screen.
class _Scroll extends ScrollController {
  double start = 0;
  @override
  double get initialScrollOffset => start;
}

/// A mouse button, or a finger, that is down.
class _Press {
  _Press({
    required this.pointer,
    required this.global,
    required this.content,
    this.id,
    this.touch = false,
    this.menu = false,
    this.drags = false,
    this.boxFrom,
    this.onUp,
  });

  final int pointer;
  final Offset global;

  /// Where it went down, in scrolled coordinates.
  final Offset content;

  /// The item it went down on.
  final String? id;
  final bool touch;
  final bool menu;

  /// Moving drags the selected items.
  final bool drags;

  /// Moving draws a selection box, starting from this selection. Null: no box.
  final EntrySelection? boxFrom;

  /// Left for the release, because a drag may follow instead.
  final VoidCallback? onUp;
}

class _ExplorerFileAreaState extends ConsumerState<ExplorerFileArea> {
  final _node = FocusNode(debugLabel: 'explorer files');
  final _areaKey = GlobalKey();
  final _body = GlobalKey();
  final _scroll = _Scroll();

  /// Details scrolls sideways when its columns do not fit: the rows and the
  /// titles above them, always together.
  final _across = _Scroll();
  final _titles = _Scroll();
  final _results = ScrollController();

  final _navigator = ListNavigator();
  final _typing = TypeToFind();

  // The rows on screen. An id is the name, made unique where a remote has
  // several entries with one name.
  List<RcloneFile> _files = const [];
  List<String> _ids = const [];
  Map<String, int> _at = const {};
  Object? _rowsKey;

  late _Place _place = _placeOf(_state);

  /// The folder just left for one above it, to put the keyboard on.
  String? _cameFrom;

  /// Where the keyboard was when this step of the history was left.
  String? _wasOn;
  String? _anchor;
  String? _focus;
  bool _ring = false; // the keyboard ring, only after keyboard use
  bool _selecting = false;
  bool _wasActive = false;

  Timer? _quietTimer;
  bool _slow = false;

  /// Where each folder was scrolled to, and in which view that was.
  final _offsets = <_Place, (ExplorerView, double)>{};
  ExplorerItemLayout? _layout;
  _Place? _laidOut;
  bool _keepPicked = false;
  double _wheel = 0;
  double _width = 0;

  Offset? _pointer; // the mouse, while it hovers
  int? _hover;
  _Press? _press;

  /// Files that were moving by themselves came to rest just now.
  bool _halted = false;

  /// The finger that is down made them do so, which is all it is there for.
  bool _halting = false;
  ({String id, Duration time, Offset at})? _click;
  Rect? _box; // in scrolled coordinates
  EntrySelection _boxFrom = EntrySelection.empty;
  Offset _boxPointer = Offset.zero;
  Timer? _edgeTimer;
  Offset _edgeSpeed = Offset.zero;

  ExplorerDropTarget? _drop;

  /// The last one before the pointer left, which is what a drop goes by.
  ExplorerDropTarget? _lastDrop;
  Offset? _dropAt;

  String? _renaming;

  /// Of the name box, which goes on in another kind of row when the form
  /// changes under it. A new one for every rename.
  GlobalKey _editor = GlobalKey();

  /// New names on their way to the remote, by the old one.
  final _renames = <String, String>{};
  (_Place, String)? _renamed;

  /// Names that were put here and are to be selected as they come in.
  Set<String> _added = const {};

  /// Files were deleted, so the next one is to be selected.
  bool _deleted = false;

  int get _pane => widget.pane;

  /// For everything that asks or transfers: this view goes away with its folder,
  /// tab or split, and the work must not.
  WindowScope get _window => windowOf(context, ref);
  BrowserState get _state => ref.read(paneProvider(_pane));
  BrowserController get _ctrl => ref.read(paneProvider(_pane).notifier);
  ExplorerViews get _views => ref.read(explorerViewProvider.notifier);
  ExplorerView get _view => _views.viewOf(_state);
  bool get _details => _view == ExplorerView.details;

  /// One narrow column: Details has two lines instead of columns.
  bool get _compact =>
      ExplorerFormScope.read(context).form == ExplorerForm.compact;

  /// Used with fingers: a long press starts picking items, and then a tap picks
  /// one more or lets it go.
  bool get _touch => ExplorerFormScope.read(context).touch;

  /// One narrow column under fingers, where a tap opens.
  bool get _fingers => _compact && _touch;

  /// Items are being picked, which they say themselves. With one column that is
  /// whenever something is selected. Where a tap selects it is not: there it
  /// takes a long press, or a command that selects several.
  bool get _picking => _touch && _state.hasSelection && (_compact || _pickMode);
  bool _pickMode = false;

  /// The pointer that went down on the menu button of an item.
  int? _onCorner;

  /// The view with items this class lays out itself is on screen.
  bool get _flat => _view.isFlat && !_state.search.inSubfolders;
  bool get _inTree => _view == ExplorerView.tree && !_state.search.inSubfolders;

  final _treeRows = ExplorerTreeRows();
  final _treeKey = GlobalKey<ExplorerTreeViewState>();

  _Place _placeOf(BrowserState s) => (_ctrl.currentTab, s.remote?.fs, s.path);

  static bool get _isMac => defaultTargetPlatform == TargetPlatform.macOS;
  HardwareKeyboard get _keys => HardwareKeyboard.instance;
  bool get _toggle => _isMac ? _keys.isMetaPressed : _keys.isControlPressed;
  bool get _shift => _keys.isShiftPressed;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_scrolled);
    _across.addListener(() => _slid(_across, _titles));
    _titles.addListener(() => _slid(_titles, _across));
    _node.addListener(_focusChanged);
    _wasOn = _ctrl.place.focused;
    _scroll.start = _ctrl.place.scroll;
    _pickMode = _state.selected.length > 1;
    _readRows(_state);
    _landed();
    _watchLoading(_state);
    _wasActive = ref.read(activePaneProvider) == _pane;
    final pane = _pane;
    final views = _views;
    scheduleMicrotask(() {
      if (mounted) views.fit(pane);
    });
    _afterFrame(_takeFocus);
    // Over from "This PC" in another tab: these rows may be old.
    _afterFrame(() => unawaited(_ctrl.catchUp()));
  }

  @override
  void didUpdateWidget(ExplorerFileArea old) {
    super.didUpdateWidget(old);
    if (old.pane != _pane) _arrive(_state);
  }

  @override
  void dispose() {
    _quietTimer?.cancel();
    _edgeTimer?.cancel();
    _node.dispose();
    _scroll.dispose();
    _across.dispose();
    _titles.dispose();
    _results.dispose();
    super.dispose();
  }

  void _afterFrame(VoidCallback run) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) run();
    });
  }

  // ---- Following the pane ----

  void _paneChanged(BrowserState? was, BrowserState now) {
    if (_selecting) return;
    if (now.selected.isEmpty) _pickMode = false;
    final sameTab = identical(_place.$1, _ctrl.currentTab);
    _views.follow(_pane, was, now, sameTab: sameTab);
    if (_place != _placeOf(now)) {
      _arrive(now);
    } else {
      _rowsChanged(now);
      _selectionChanged(was, now);
    }
    _watchLoading(now);
  }

  /// The other side of a split was listed again. When it shows this folder too
  /// and found something else in it, this side follows: a file that was deleted
  /// or renamed over there must not stay here to be acted on.
  void _otherChanged(BrowserState? was, BrowserState now) {
    if (!(was?.loading ?? false) || now.loading || now.error != null) return;
    if (ref.read(activePaneProvider) == _pane) return;
    final s = _state;
    if (s.remote?.fs != now.remote?.fs || s.path != now.path) return;
    Set<Object> rows(BrowserState s) => {
      for (final f in s.entries) (f.name, f.isDir, f.size, f.modTime),
    };
    if (setEquals(rows(s), rows(now))) return;
    _afterFrame(() => unawaited(_ctrl.catchUp(always: true)));
  }

  /// Another folder or tab is on screen.
  void _arrive(BrowserState now) {
    // A tab that was in the background may show what is no longer there.
    _afterFrame(() => unawaited(_ctrl.catchUp()));
    final from = _place;
    final to = _place = _placeOf(now);
    final below = to.$3.isEmpty ? '' : '${to.$3}/';
    _cameFrom =
        from.$1 == to.$1 &&
            from.$2 == to.$2 &&
            from.$3 != to.$3 &&
            from.$3.startsWith(below)
        ? from.$3.substring(below.length).split('/').first
        : null;
    _wasOn = _ctrl.place.focused;
    if (_offsets.length > 200) _offsets.clear();
    _anchor = _focus = null;
    _added = const {};
    _deleted = false;
    _press = null;
    _hover = null;
    _renaming = null;
    _pickMode = now.selected.length > 1;
    _slow = false;
    _quietTimer?.cancel();
    _quietTimer = null;
    _forgetClick();
    _typing.reset();
    _endBox();
    _readRows(now);
    _startAtRememberedPlace();
    _landed();
    // An address bar lets go of the keyboard just after it opens a folder.
    _afterFrame(() {
      final at = FocusManager.instance.primaryFocus;
      if (_node.hasFocus || at == null || at is FocusScopeNode) _takeFocus();
    });
  }

  void _startAtRememberedPlace() => _scroll.start = switch (_offsets[_place]) {
    (final view, final at) when view == _view => at,
    // Another page was here in between.
    null => _ctrl.place.scroll,
    _ => 0,
  };

  void _rowsChanged(BrowserState now) {
    final before = _ids;
    _readRows(now);
    if (identical(before, _ids)) return;
    final moved = EntrySelection(
      anchor: _anchor,
      focus: _focus,
    ).retain(_ids, previous: before);
    // After a delete the keyboard is on a row that is not selected; show it.
    // Fingers have no use for that.
    if (moved.focus != _focus && moved.focus != null) {
      _ring = _ring || !_touch;
      _afterFrame(_revealFocused);
      if (_deleted) _selectSoon({moved.focus!});
    }
    _deleted = false;
    _anchor = moved.anchor;
    _focus = moved.focus;
    if (_box != null) _boxFrom = _boxFrom.retain(_ids);
    if (_renaming != null && !_at.containsKey(_renaming)) _renaming = null;
    _landed();
  }

  /// Rows came in: put the keyboard where the user left off.
  void _landed() {
    if (_ids.isEmpty) return;
    if (_cameFrom case final folder? when _at.containsKey(folder)) {
      _focus ??= folder;
      _afterFrame(_revealFocused);
      _selectSoon({folder});
    }
    _cameFrom = null;
    if (_at.containsKey(_wasOn)) _focus ??= _wasOn;
    _wasOn = null;
    if (_renamed case (
      final place,
      final name,
    ) when place == _place && _at.containsKey(name)) {
      _renamed = null;
      _selectSoon({name});
    }
    _selectAdded();
  }

  /// Selects [ids] once the pane is done telling what changed, unless something
  /// was picked meanwhile.
  void _selectSoon(Set<String> ids) {
    // A finger would find itself picking files.
    if (_fingers) {
      return _afterFrame(() => _reveal(_at[ids.firstOrNull] ?? -1));
    }
    final place = _place;
    scheduleMicrotask(() {
      if (!mounted || place != _place || _state.hasSelection) return;
      final there = [
        for (final id in _ids)
          if (ids.contains(id)) id,
      ];
      if (!_flat || there.isEmpty) return;
      _select(
        EntrySelection(
          selected: there,
          anchor: there.first,
          focus: there.first,
        ),
      );
      _afterFrame(_revealFocused);
    });
  }

  /// Something the user did is done, or on its way, in some folder.
  void _outcome(FolderOutcome? o) {
    if (o == null || _renaming != null) return;
    if (_place != (_ctrl.currentTab, o.fs, o.path)) return;
    if (o.added.isEmpty) {
      _deleted = true;
      return;
    }
    // Delete must not take the originals of a copy.
    if (_state.hasSelection) _ctrl.clearSelection();
    if (_state.viewMode == ViewMode.tree && o.added.length > 1) return;
    _added = o.added;
    _selectAdded();
  }

  /// Selects what has come in of [_added], next to what already had.
  void _selectAdded() {
    if (_added.isEmpty) return;
    final place = _place;
    scheduleMicrotask(() {
      if (!mounted || place != _place || _renaming != null) return;
      final there = [
        for (var i = 0; i < _ids.length; i++)
          if (_added.contains(_files[i].name)) _ids[i],
      ];
      if (there.isEmpty) return;
      final added = _added;
      if (_inTree) {
        _added = const {};
        return _ctrl.selectOnly(there.first);
      }
      if (_fingers || !_flat || _touch && there.length > 1) {
        _added = const {};
        return _reveal(_at[there.first]!);
      }
      final first = !_state.hasSelection;
      _select(
        EntrySelection(
          selected: there,
          anchor: there.first,
          focus: there.first,
        ),
      );
      if (first) _afterFrame(_revealFocused);
      _added = there.length < added.length ? added : const {};
    });
  }

  /// Something else changed the selection: a menu, "Show in folder", a filter.
  void _selectionChanged(BrowserState? was, BrowserState now) {
    if (identical(was?.selected, now.selected) || now.selected.isEmpty) return;
    // A listing only takes away. The user picked something else.
    if (!(was?.selected.containsAll(now.selected) ?? false)) _added = const {};
    if (now.selected.length > 1) _pickMode = true;
    final focus = _at[_focus];
    if (focus != null && now.isSelected(_files[focus].name)) return;
    final first = _files.indexWhere((f) => now.isSelected(f.name));
    if (first < 0) return;
    _focus = _anchor = _ids[first];
    _ctrl.rememberPlace(_ctrl.place.visit, focused: _focus);
    if (now.selected.length == 1) _afterFrame(_revealFocused);
  }

  void _watchLoading(BrowserState now) {
    if (!now.loading || now.visibleEntries.isNotEmpty) {
      _quietTimer?.cancel();
      _quietTimer = null;
      _slow = false;
    } else if (!_slow) {
      _quietTimer ??= Timer(ExplorerFileArea.quiet, () {
        if (mounted) setState(() => _slow = true);
      });
    }
  }

  void _readRows(BrowserState s) {
    final byType = _views.byTypeIn(s);
    final key = (
      // Compared by identity: a listing is replaced, never changed.
      identityHashCode(s.entries),
      s.entries.length,
      s.filter,
      s.sortKey,
      s.ascending,
      byType,
    );
    if (_rowsKey == key && identical(_listing, s.entries)) return;
    _rowsKey = key;
    _listing = s.entries;
    _files = explorerOrder(
      s.visibleEntries,
      key: s.sortKey,
      ascending: s.ascending,
      byType: byType,
    );
    final at = <String, int>{};
    for (var i = 0; i < _files.length; i++) {
      final name = _files[i].name;
      var id = name;
      // No name holds this character.
      for (var n = 2; at.containsKey(id); n++) {
        id = '$name\u0000$n';
      }
      at[id] = i;
    }
    _at = at;
    _ids = at.keys.toList();
  }

  List<RcloneFile>? _listing;

  // ---- Focus ----

  /// Focus for the active pane, unless a text box or a dialog is in use.
  void _takeFocus() {
    if (ref.read(activePaneProvider) != _pane || _renaming != null) return;
    if (textEditingHasFocus() || _state.remote == null) return;
    if (ModalRoute.of(context)?.isCurrent ?? true) _node.requestFocus();
  }

  void _activate() {
    final active = ref.read(activePaneProvider.notifier);
    if (active.state != _pane) active.state = _pane;
  }

  void _focusChanged() {
    if (_node.hasPrimaryFocus) _activate();
    if (mounted) setState(() {});
  }

  void _asked((ExplorerFileAsk, int)? ask) {
    switch (ask?.$1) {
      case null:
        return;
      case ExplorerFileAsk.rename:
        _startRename();
      case ExplorerFileAsk.focus:
        _node.requestFocus();
      case ExplorerFileAsk.focusFirst:
        _node.requestFocus();
        if (_state.search.inSubfolders) {
          if (_state.search.selectedPath == null) _moveInResults(ListMove.home);
        } else if (_flat && _ids.isNotEmpty && !_state.hasSelection) {
          _showRing();
          _select(EntrySelection.only(_ids.first));
          _reveal(0);
        }
    }
  }

  // ---- Selection ----

  EntrySelection get _selection {
    final s = _state;
    return EntrySelection(
      selected: s.selected.isEmpty
          ? const []
          : [
              for (var i = 0; i < _ids.length; i++)
                if (s.isSelected(_files[i].name)) _ids[i],
            ],
      anchor: _anchor,
      focus: _focus,
    );
  }

  /// Makes [next] the pane's selection. With [toggled], that row was clicked to
  /// change sides; rows that share its name go with it, because the pane selects
  /// by name.
  void _select(EntrySelection next, {String? toggled}) {
    final names = {
      for (final id in next.selected)
        if (_at[id] case final i?) _files[i].name,
    };
    _added = const {};
    if (names.isEmpty) _pickMode = false;
    if (_at[toggled] case final i? when !next.contains(toggled!)) {
      names.remove(_files[i].name);
    }
    _selecting = true;
    try {
      selectExactly(_ctrl, _state.selected, names);
    } finally {
      _selecting = false;
    }
    setState(() {
      _anchor = next.anchor;
      _focus = next.focus;
    });
    _ctrl.rememberPlace(_ctrl.place.visit, focused: _focus);
  }

  // ---- Scrolling ----

  double get _offset => _scroll.hasClients ? _scroll.offset : 0;

  /// From a point in the view to the same point in the scrolled area.
  Offset get _shifted => _layout?.sideways ?? false
      ? Offset(_offset, 0)
      : Offset(
          _details && !_compact && _across.hasClients ? _across.offset : 0,
          _offset,
        );

  void _revealFocused() => _reveal(_at[_focus] ?? -1);

  void _reveal(int index) {
    final layout = _layout;
    if (index < 0 || layout == null || !_scroll.hasClients) return;
    final r = layout.rect(index);
    final p = _scroll.position;
    var to = p.pixels;
    if (layout.startOf(r) < to) {
      to = index < layout.lanes ? 0 : layout.startOf(r);
    } else if (layout.endOf(r) > to + p.viewportDimension) {
      to = layout.endOf(r) - p.viewportDimension;
    }
    to = to.clamp(0, p.maxScrollExtent);
    if (to != p.pixels) _scroll.jumpTo(to);
  }

  // The list can correct its own position while it is being laid out.
  bool get _layingOut =>
      SchedulerBinding.instance.schedulerPhase ==
      SchedulerPhase.persistentCallbacks;

  void _scrolled() {
    if (_layingOut) return;
    if (_ids.isNotEmpty) {
      _offsets[_place] = (_view, _offset);
      _ctrl.rememberPlace(_ctrl.place.visit, scroll: _offset);
    }
    _updateHover();
    if (_box != null) _updateBox();
  }

  /// The rows or the titles moved sideways, so the others follow.
  void _slid(ScrollController moved, ScrollController other) {
    if (_layingOut) return;
    final at = moved.offset;
    _across.start = _titles.start = at;
    if (other.hasClients && other.offset != at) other.jumpTo(at);
    _updateHover();
    if (_box != null) _updateBox();
  }

  void _scrollBy(Offset by) {
    void move(ScrollController c, double by) {
      if (by == 0 || !c.hasClients) return;
      final p = c.position;
      final to = (p.pixels + by).clamp(0.0, p.maxScrollExtent);
      if (to != p.pixels) c.jumpTo(to);
    }

    move(_scroll, _layout?.sideways ?? false ? by.dx : by.dy);
    if (_details || _inTree) move(_across, by.dx);
  }

  /// Keeps the same items on screen when the view or the width changes.
  void _setLayout(ExplorerItemLayout next) {
    final old = _layout;
    final stayed = _laidOut == _place;
    _layout = next;
    _laidOut = _place;
    final keepPicked = _keepPicked;
    _keepPicked = false;
    if (old == null || !stayed || !_scroll.hasClients || _ids.isEmpty) return;
    if (old.sameLinesAs(next)) return;
    final first = math.min(old.firstAt(_offset), _ids.length - 1);
    final to = first == 0 ? 0.0 : next.startOf(next.rect(first)) - next.lead;
    _scroll.start = to; // for a view that scrolls the other way
    _afterFrame(() {
      if (!_scroll.hasClients) return;
      _scroll.jumpTo(to.clamp(0, _scroll.position.maxScrollExtent));
      if (keepPicked) {
        _reveal(_files.indexWhere((f) => _state.isSelected(f.name)));
      }
      if (_at[_renaming] case final i?) _reveal(i);
    });
  }

  /// Ctrl and the wheel step through the views, larger when rolled forward. In
  /// List the plain wheel goes sideways, the only way there is to go.
  void _wheelTurned(PointerSignalEvent e) {
    if (e is! PointerScrollEvent) return;
    final by = e.scrollDelta.dy;
    if (!_toggle) _wheel = 0;
    if (by == 0 || !(_toggle || (_layout?.sideways ?? false))) return;
    GestureBinding.instance.pointerSignalResolver.register(e, (_) {
      if (!_toggle) return _scrollBy(Offset(by, 0));
      // Touchpads send many small steps.
      _wheel += by;
      if (_wheel.abs() < 50) return;
      final to = _view.step(_wheel.sign.toInt());
      _wheel = 0;
      _activate();
      if (to == null) return;
      _keepPicked = true;
      _views.choose(_pane, to);
    });
  }

  void _updateHover() {
    final p = _pointer;
    final next = p == null ? null : _itemAt(p);
    if (next != _hover && mounted) setState(() => _hover = next);
  }

  int? _itemAt(Offset local) =>
      _flat ? _layout?.indexAt(local + _shifted, _ids.length) : null;

  /// Scrolls by itself while a drag or a selection box is near an edge.
  void _edgeScroll(Offset at) {
    final area = _areaBox?.size ?? Size.zero;
    double speed(double at, double size) => at < 24
        ? (at < 0 ? -28 : -14)
        : at > size - 24
        ? (at > size ? 28 : 14)
        : 0;
    _edgeSpeed = Offset(speed(at.dx, area.width), speed(at.dy, area.height));
    if (_edgeSpeed == Offset.zero) return _stopEdgeScroll();
    _edgeTimer ??= Timer.periodic(
      const Duration(milliseconds: 30),
      (_) => _scrollBy(_edgeSpeed),
    );
  }

  void _stopEdgeScroll() {
    _edgeTimer?.cancel();
    _edgeTimer = null;
  }

  RenderBox? get _areaBox =>
      _areaKey.currentContext?.findRenderObject() as RenderBox?;

  // ---- Pointer ----

  bool _inNameBox(Offset global) {
    if (_renaming == null || !textEditingHasFocus()) return false;
    final box = FocusManager.instance.primaryFocus?.context?.findRenderObject();
    return box is RenderBox &&
        (Offset.zero & box.size).inflate(6).contains(box.globalToLocal(global));
  }

  /// Ends a rename because of a click elsewhere. False when the click belongs to
  /// the name box.
  bool _finishRename(Offset global) {
    if (_renaming == null) return true;
    if (_inNameBox(global)) return false;
    if (textEditingHasFocus()) {
      // The box commits when it loses focus. Do that now, so the click below
      // works on the list as it is after.
      _node.requestFocus();
      FocusManager.instance.applyFocusChangesIfNeeded();
    }
    if (_renaming != null) setState(() => _renaming = null);
    return true;
  }

  void _down(PointerDownEvent e) {
    if (_press != null) return;
    if (e.pointer == _onCorner) {
      _forgetClick();
      _halting = _halted;
      _finishRename(e.position);
      return;
    }
    if (e.buttons == kBackMouseButton || e.buttons == kForwardMouseButton) {
      return; // The window handles these for every region.
    }
    // The button of a pen is a right click.
    final finger = explorerTouches(e.kind) && e.buttons & kSecondaryButton == 0;
    final renaming = _renaming != null;
    if (finger ? _inNameBox(e.position) : !_finishRename(e.position)) return;
    // A finger can scroll the files without ending a rename.
    if (!finger || !renaming) _node.requestFocus();
    _typing.reset();
    if (_ring) setState(() => _ring = false);

    final index = _itemAt(e.localPosition);
    final content = e.localPosition + _shifted;
    final id = index == null ? null : _ids[index];
    final before = _selection;

    if (finger) {
      _halting = _halted;
      if (_halting) return _forgetClick();
      // A finger may be about to scroll, so it selects when lifted.
      _press = _Press(
        pointer: e.pointer,
        global: e.position,
        content: content,
        id: id,
        touch: true,
        onUp: () {
          if (renaming) {
            _finishRename(e.position);
            _node.requestFocus();
            if (_fingers) return;
          }
          if (_fingers || _picking) return _tapped(id);
          if (id == null) return _select(_selection.clear());
          if (_isDoubleClick(id, e)) return _open(id);
          _select(EntrySelection.only(id));
        },
      );
      return;
    }

    // On a Mac, Ctrl and a click is a right click.
    final secondary =
        e.buttons == kSecondaryMouseButton ||
        explorerTouches(e.kind) ||
        _isMac && e.buttons == kPrimaryButton && _keys.isControlPressed;
    if (secondary) {
      _forgetClick();
      _select(id == null ? before.clear() : before.forMenu(id));
      _press = _Press(
        pointer: e.pointer,
        global: e.position,
        content: content,
        id: id,
        menu: true,
      );
      return;
    }
    if (e.buttons != kPrimaryButton) return;

    final toggle = _toggle;
    final extend = _shift;
    if (id == null) {
      _forgetClick();
      if (!toggle && !extend) _select(before.clear());
      _press = _Press(
        pointer: e.pointer,
        global: e.position,
        content: content,
        boxFrom: toggle || extend ? before : _selection,
      );
      return;
    }
    if (toggle || extend) {
      _forgetClick();
    } else if (_isDoubleClick(id, e)) {
      return _open(id);
    }

    final wasSelected = before.contains(id);
    // In Details the room beside the name of an unselected row acts as blank
    // space for a drag: it draws a box.
    final onItem =
        wasSelected ||
        !_details ||
        _compact ||
        content.dx <
            explorerNameEnd(
              context,
              _files[index!].name,
              ref
                  .read(explorerColumnsProvider(_pane))
                  .fit(ExplorerColumns.roomIn(_width))[ExplorerColumn.name]!,
            );
    void pick() => _select(
      _selection.click(_ids, id, toggle: toggle, extend: extend),
      toggled: toggle && !extend ? id : null,
    );
    // Dragging takes the whole selection, so only a release narrows it.
    final later = wasSelected && !extend;
    if (!later) pick();
    _press = _Press(
      pointer: e.pointer,
      global: e.position,
      content: content,
      id: id,
      drags: onItem,
      boxFrom: onItem ? null : before,
      onUp: later ? pick : null,
    );
  }

  void _move(PointerMoveEvent e) {
    final press = _press;
    if (press == null || e.pointer != press.pointer) return;
    final far = (e.position - press.global).distance;
    if (press.touch) {
      if (far > explorerSlop(context)) {
        _press = null;
        _forgetClick();
      }
      return;
    }
    _boxPointer = e.localPosition;
    if (_box == null) {
      if (press.boxFrom == null || far <= 4 || _ids.isEmpty) return;
      _boxFrom = press.boxFrom!;
      _forgetClick();
    }
    _updateBox();
    _edgeScroll(e.localPosition);
  }

  void _up(PointerUpEvent e) {
    final press = _press;
    if (press == null || e.pointer != press.pointer) return;
    _press = null;
    if (_box != null) return _endBox();
    press.onUp?.call();
    if (press.menu) _openMenu(press.id, e.position);
  }

  void _cancel(PointerCancelEvent e) {
    if (e.pointer != _press?.pointer) return;
    _press = null;
    _endBox();
  }

  void _updateBox() {
    final start = _press?.content;
    final layout = _layout;
    if (start == null || layout == null) return;
    final area = _areaBox?.size ?? Size.zero;
    // The box stays inside the view; the edge scroll makes it longer.
    final end =
        Offset(
          _boxPointer.dx.clamp(0, area.width),
          _boxPointer.dy.clamp(0, area.height),
        ) +
        _shifted;
    final box = Rect.fromPoints(start, end);
    setState(() => _box = box);
    _select(
      _boxFrom.box(
        [for (final i in layout.inside(box, _ids.length)) _ids[i]],
        mode: _toggle
            ? BoxMode.toggle
            : _shift
            ? BoxMode.add
            : BoxMode.replace,
      ),
    );
  }

  void _endBox() {
    _stopEdgeScroll();
    if (_box == null) return;
    _box = null;
    if (mounted) setState(() {});
  }

  /// Remembers this click and says whether it follows one on the same item.
  bool _isDoubleClick(String id, PointerDownEvent e) {
    final last = _click;
    _click = (id: id, time: e.timeStamp, at: e.position);
    if (last == null ||
        last.id != id ||
        e.timeStamp - last.time > const Duration(milliseconds: 500) ||
        (e.position - last.at).distance >
            (explorerTouches(e.kind) ? kDoubleTapSlop : 6)) {
      return false;
    }
    _forgetClick();
    return true;
  }

  void _forgetClick() => _click = null;

  EntryLoc _locOf(int index) => EntryLoc(
    parentPath: _state.path,
    file: _files[index],
    siblings: _state.entries,
    visibleSiblings: _files,
  );

  void _open(String id) {
    final i = _at[id];
    if (i == null) return;
    _files[i].isDir ? _ctrl.enterDir(_files[i]) : _preview(_locOf(i));
  }

  void _preview(EntryLoc loc) {
    final w = _window;
    previewEntry(w.context, _state, loc, ref: w.ref, index: _pane);
  }

  /// The menu of an entry of the tree or of the search results.
  void _itemMenu(EntryLoc item, Offset at) => _fingers
      ? showExplorerCompactItemMenu(context, ref, pane: _pane, item: item)
      : widget.onItemMenu(item, at);

  void _openMenu(String? id, Offset global) {
    if (_state.remote == null) return;
    if (id == null) return widget.onFolderMenu(global);
    if (_at[id] case final i?) widget.onItemMenu(_locOf(i), global);
  }

  bool _scrollChanged(ScrollNotification n) {
    if (n is ScrollEndNotification) {
      // Told while the finger that stops them goes down, before [_down].
      _halted = true;
      scheduleMicrotask(() => _halted = false);
    }
    return false;
  }

  /// A finger in one narrow column opens the item, and in any form while some are
  /// picked picks it as well. Beside the items it does nothing, for that is where one
  /// misses.
  void _tapped(String? id) {
    if (id == null) return;
    _state.hasSelection ? _pickToo(id) : _open(id);
  }

  void _pickToo(String id) {
    _pickMode = true;
    _select(_selection.click(_ids, id, toggle: true), toggled: id);
  }

  /// The menu button of an item, which is there under fingers only.
  void _cornerMenu(String id, Offset at) {
    if (_halting) return;
    _node.requestFocus();
    _select(_selection.forMenu(id));
    _openMenu(id, at);
  }

  void _touchMenu(LongPressStartDetails d) {
    if (_halting || !_finishRename(d.globalPosition)) return;
    _press = null;
    final i = _itemAt(d.localPosition);
    if (_touch && i != null) {
      HapticFeedback.selectionClick();
      if (!_state.isSelected(_files[i].name)) return _pickToo(_ids[i]);
      return setState(() => _pickMode = true);
    }
    if (_fingers) return;
    if (i != null) _select(_selection.forMenu(_ids[i]));
    _openMenu(i == null ? null : _ids[i], d.globalPosition);
  }

  // ---- Keyboard ----

  KeyEventResult _key(FocusNode node, KeyEvent e) {
    if (e is KeyUpEvent || textEditingHasFocus()) return KeyEventResult.ignored;
    // A button in here handles its own keys.
    if (!node.hasPrimaryFocus) return KeyEventResult.ignored;
    if (_state.remote == null) return KeyEventResult.ignored;
    return _goByKey(e.logicalKey) || _handleKey(e)
        ? KeyEventResult.handled
        : KeyEventResult.ignored;
  }

  /// Keys that leave the folder; the same in every view.
  bool _goByKey(LogicalKeyboardKey key) {
    if (_keys.isAltPressed) {
      if (_keys.isControlPressed || _keys.isMetaPressed) return false;
      switch (key) {
        case LogicalKeyboardKey.arrowUp:
          _ctrl.upOrHome();
        case LogicalKeyboardKey.arrowLeft:
          _ctrl.back();
        case LogicalKeyboardKey.arrowRight:
          _ctrl.forward();
        default:
          return false;
      }
      return true;
    }
    if (key != LogicalKeyboardKey.backspace) return false;
    if (_keys.isControlPressed || _keys.isMetaPressed) return false;
    if (_inTree && (_treeKey.currentState?.untype() ?? false)) return true;
    if (_flat && _typing.isActive) {
      _found(
        _typing.backspace(
          count: _files.length,
          nameAt: (i) => _files[i].name,
          current: _at[_focus],
        ),
      );
    } else {
      _ctrl.back();
    }
    return true;
  }

  /// Moving, selecting and opening. Keys that change files (Delete, the
  /// clipboard, New folder) go on to the window's commands, which check first
  /// whether they can run.
  bool _handleKey(KeyEvent e) {
    final key = e.logicalKey;
    if (_keys.isAltPressed) return false;
    if (key == LogicalKeyboardKey.f2) {
      if (e is KeyDownEvent) _startRename();
      return true;
    }
    final enter =
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter;
    if (enter && !_toggle && !_inTree) {
      if (e is KeyDownEvent) _openSelected();
      return true;
    }
    if (key == LogicalKeyboardKey.escape) {
      _typing.reset();
      _press = null;
      _added = const {};
      final search = _state.search;
      if (_box != null) {
        _endBox();
        _select(_boxFrom);
      } else if (search.inSubfolders && search.selectedPath != null) {
        _ctrl.selectSearchHit(null);
      } else if (_state.hasSelection) {
        _ctrl.clearSelection();
      } else {
        _ctrl.stepOutOfSearch();
      }
      return true;
    }
    if (key == LogicalKeyboardKey.contextMenu ||
        key == LogicalKeyboardKey.f10 && _shift) {
      _keyMenu();
      return true;
    }
    final move = _moves[key];
    if (_state.search.inSubfolders) {
      return move != null && !_toggle && _moveInResults(move);
    }
    if (key == LogicalKeyboardKey.keyA && _toggle && !_shift) {
      _typing.reset();
      if (_flat) {
        _select(_selection.selectAll(_ids));
      } else {
        _ctrl.selectAll();
      }
      return true;
    }
    if (_inTree) return _treeKey.currentState?.key(e) ?? false;
    if (!_flat) return false;
    if (move != null) return _moveBy(move);
    if (key == LogicalKeyboardKey.space && !_typing.isActive) {
      if (!_at.containsKey(_focus)) return true;
      _showRing();
      _toggle
          ? _select(_selection.toggleFocused(), toggled: _focus)
          : _select(_selection.selectFocused());
      return true;
    }
    if (_keys.isControlPressed || _keys.isMetaPressed) {
      _typing.reset();
      return false;
    }
    final typed = _typing.type(
      e.character ?? '',
      count: _files.length,
      nameAt: (i) => _files[i].name,
      current: _at[_focus],
    );
    _found(typed);
    return typed != null;
  }

  static final _moves = {
    LogicalKeyboardKey.arrowUp: ListMove.up,
    LogicalKeyboardKey.arrowDown: ListMove.down,
    LogicalKeyboardKey.arrowLeft: ListMove.left,
    LogicalKeyboardKey.arrowRight: ListMove.right,
    LogicalKeyboardKey.home: ListMove.home,
    LogicalKeyboardKey.end: ListMove.end,
    LogicalKeyboardKey.pageUp: ListMove.pageUp,
    LogicalKeyboardKey.pageDown: ListMove.pageDown,
  };

  void _showRing() {
    if (!_ring) setState(() => _ring = true);
  }

  void _found(TypeToFindResult? found) {
    final index = found?.index;
    if (index == null) return;
    _showRing();
    _select(EntrySelection.only(_ids[index]));
    _reveal(index);
  }

  bool _moveBy(ListMove move) {
    _typing.reset();
    final layout = _layout;
    if (layout == null) return true;
    if (_details && (move == ListMove.left || move == ListMove.right)) {
      _scrollBy(Offset(move == ListMove.left ? -60 : 60, 0));
      return true;
    }
    final page = _scroll.hasClients
        ? (_scroll.position.viewportDimension / layout.stride).floor() - 1
        : 1;
    final to = _navigator.move(
      // In List a line is a column, so the arrows trade places.
      !layout.sideways
          ? move
          : switch (move) {
              ListMove.up => ListMove.left,
              ListMove.down => ListMove.right,
              ListMove.left => ListMove.up,
              ListMove.right => ListMove.down,
              _ => move,
            },
      current: _at[_focus],
      count: _ids.length,
      columns: _details ? null : layout.lanes,
      pageRows: page,
    );
    if (to == null) return true;
    _showRing();
    _select(_selection.moveTo(_ids, _ids[to], keep: _toggle, extend: _shift));
    _reveal(to);
    return true;
  }

  SearchHit? get _hit {
    final search = _state.search;
    if (!search.inSubfolders || search.selectedPath == null) return null;
    return search.hits
        .where((h) => h.absPath == search.selectedPath)
        .firstOrNull;
  }

  bool _moveInResults(ListMove move) {
    final hits = _state.search.hits;
    final row = _rowHeight;
    final now = hits.indexWhere((h) => h.absPath == _state.search.selectedPath);
    final to = _navigator.move(
      move,
      current: now < 0 ? null : now,
      count: hits.length,
      pageRows: _results.hasClients
          ? (_results.position.viewportDimension / row).floor() - 1
          : 1,
    );
    if (to == null) return true;
    _ctrl.selectSearchHit(hits[to].absPath);
    revealRow(context, _results, index: to, rowHeight: row);
    return true;
  }

  /// Enter opens the item the keyboard is on, or the first selected one.
  void _openSelected() {
    if (_hit case final hit?) return _openHit(hit);
    final s = _state;
    if (_flat) {
      final at = _at[_focus];
      if (at != null && s.isSelected(_files[at].name)) return _open(_focus!);
      final first = _files.indexWhere((f) => s.isSelected(f.name));
      if (first >= 0) _open(_ids[first]);
      return;
    }
    // The gallery: files only.
    final file = s.selectedEntries.firstOrNull;
    if (file != null) _preview(_galleryLoc(s, file));
  }

  void _openHit(SearchHit h) => h.entry.isDir
      ? _ctrl.navigateTo(h.absPath)
      : _preview(searchHitLoc(ref, _pane, h));

  void _keyMenu() {
    final area = _areaBox;
    if (_hit case final hit?) {
      return widget.onItemMenu(
        searchHitLoc(ref, _pane, hit),
        _corner(area ?? context.findRenderObject()! as RenderBox),
      );
    }
    if (_inTree) {
      return switch (_treeKey.currentState?.cursorRow) {
        (final row, final at) => widget.onItemMenu(treeLoc(_state, row), at),
        null => widget.onFolderMenu(
          _corner(context.findRenderObject()! as RenderBox),
        ),
      };
    }
    if (area == null || !_flat) return;
    final i = _at[_focus];
    if (i == null || !_state.isSelected(_files[i].name)) {
      return _openMenu(null, _corner(area));
    }
    _reveal(i);
    final at = _layout!.rect(i).topLeft + const Offset(28, 20) - _shifted;
    _openMenu(
      _ids[i],
      area.localToGlobal(Offset(math.max(8, at.dx), math.max(8, at.dy))),
    );
  }

  static Offset _corner(RenderBox box) =>
      box.localToGlobal(const Offset(28, 20));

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
      );
      return;
    }
    // In a dialog the on-screen keyboard cannot cover the name.
    if (!_flat || _fingers) {
      renameSelection(w.context, w.ref, _pane);
      return;
    }
    if (s.selectedEntries.length != 1) return;
    final i = _files.indexWhere((f) => s.isSelected(f.name));
    if (i < 0 || _renames.containsKey(_files[i].name)) return;
    _activate();
    _editor = GlobalKey(debugLabel: 'name');
    setState(() => _renaming = _focus = _ids[i]);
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
    if (tries == 0) return;
    _afterFrame(() => _focusName(tries - 1));
    SchedulerBinding.instance.scheduleFrame();
  }

  /// The checks of the shared rename dialog, and of the rename itself where they
  /// need nothing from the remote.
  String? _problemWith(RcloneFile file, String name) {
    if (name == file.name) return null;
    if (name == '.' || name == '..' || name.contains('/')) {
      return '"$name" cannot be used as a name.';
    }
    return _state.entries.any((e) => e.name == name)
        ? 'A file or folder named "$name" already exists here.'
        : null;
  }

  Future<void> _rename(RcloneFile file, String? name) async {
    setState(() => _renaming = null);
    if (!textEditingHasFocus() || _node.hasFocus) _node.requestFocus();
    if (name == null || name == file.name) return;
    // All taken now: another tab may be in front before the remote answers.
    final s = _state;
    final ctrl = _ctrl;
    final place = _place;
    final ops = ref.read(fileOpsProvider);
    setState(() => _renames[file.name] = name);
    final done = await runOrReport(
      _window.context,
      "Couldn't rename ${file.name}",
      () => ops.rename(
        s.remote!,
        joinPath(s.path, file.name),
        name,
        isDir: file.isDir,
      ),
    );
    if (done) _renamed = (place, name);
    // Also after a failure: what was in the way may not be on screen yet.
    await ctrl.reloadFolders([s.path], tab: place.$1);
    if (mounted) setState(() => _renames.remove(file.name));
  }

  // ---- Dragging ----

  PaneDragData? _startDrag() {
    _press = null;
    _forgetClick();
    final s = _state;
    if (s.remote == null || !_flat || !s.hasSelection) return null;
    return PaneDragData(s.remote!, s.path, [
      for (final f in _files)
        if (s.isSelected(f.name)) f,
    ]);
  }

  void _dragOver(ExplorerDropTarget? target, Offset? at) {
    at == null ? _stopEdgeScroll() : _edgeScroll(at);
    if (at != null) _lastDrop = target;
    if (target != _drop || at != _dropAt) {
      setState(() {
        _drop = target;
        _dropAt = at;
      });
    }
  }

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
      );
    }
    // What the label said is what happens.
    final target = _lastDrop;
    if (target == null || target.remote != to) return;
    _activate();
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

  void _dropInto(PaneDragData files, String folder) {
    final w = _window;
    dropOnto(w.context, w.ref, _pane, files, _state.remote!, folder);
  }

  /// Where files from another app go.
  (Remote, String) get _uploadTo =>
      switch (_flat || _inTree ? _lastDrop : null) {
        final t? => (t.remote, t.path),
        null => (_state.remote!, _state.path),
      };

  // ---- Building ----

  EntryLoc _galleryLoc(BrowserState s, RcloneFile f) => EntryLoc(
    parentPath: s.path,
    file: f,
    siblings: s.entries,
    visibleSiblings: s.visibleEntries,
  );

  bool _thumbsOn(BrowserState s) =>
      thumbnailsOn(s.remote!, ref.watch(thumbnailsDisabledProvider));

  Widget _art(BrowserState s, RcloneFile f, double size) {
    final remote = s.remote!;
    final icon = ExplorerFileIcon(file: f, size: size);
    final away = wouldHydrateOnRead(remote, joinPath(s.path, f.name), entry: f);
    Widget art = icon;
    // Below this a picture is a smudge.
    if (size >= 40 && _thumbsOn(s)) {
      final request = buildThumbRequest(
        s,
        ref.read(engineControllerProvider).client,
        f,
        hydrationAllowed: ref.watch(thumbnailOptInProvider),
      );
      if (request != null) {
        art = ClipRRect(
          borderRadius: BorderRadius.circular(Radii.sm),
          child: ThumbnailImage(
            request: request,
            placeholder: Center(child: icon),
          ),
        );
      } else if (f.isDir && !away) {
        art = FolderThumbnail(
          remote: remote,
          parentPath: s.path,
          folder: f,
          placeholder: Center(child: icon),
        );
      }
    }
    if (!away) return SizedBox.square(dimension: size, child: art);
    // Its contents are not on this device; opening it downloads them.
    final c = AircloneTheme.of(context);
    final badge = size < 48 ? 10.0 : 18.0;
    return SizedBox.square(
      dimension: size,
      child: Stack(
        fit: StackFit.expand,
        children: [
          art,
          Align(
            alignment: Alignment.bottomLeft,
            child: Tooltip(
              message: 'Online only',
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: c.surface,
                  borderRadius: BorderRadius.circular(badge / 2),
                ),
                child: Icon(kOnlineOnlyIcon, size: badge, color: c.primary),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _item(
    BrowserState s,
    ExplorerView view,
    Map<ExplorerColumn, double> columns,
    Set<String> cut,
    int i,
  ) {
    final f = _files[i];
    final id = _ids[i];
    final renaming = _renaming == id;
    final compact = _compact;
    final picking = _picking;
    final Widget item = ExplorerFileItem(
      file: f,
      view: view,
      compact: compact,
      ticked: picking ? s.isSelected(f.name) : null,
      tapOpens: _fingers && !picking,
      corner: !_touch || compact || renaming
          ? null
          : ExplorerItemCorner(
              name: f.name,
              ticked: picking ? s.isSelected(f.name) : null,
              onDown: (e) => _onCorner = e.pointer,
              onMenu: (at) => _cornerMenu(id, at),
            ),
      art: _art(
        s,
        f,
        compact && view == ExplorerView.details
            ? ExplorerCompactRow.artSize
            : ExplorerFileItem.artSize(view),
      ),
      name: _renames[f.name] ?? f.name,
      columns: columns,
      selected: s.isSelected(f.name),
      focused: _ring && _node.hasFocus && _focus == id,
      hovered: _hover == i && _box == null,
      dropTarget: _drop?.item == id,
      faded: cut.contains(f.name),
      active: ref.watch(activePaneProvider) == _pane,
      onKeyboard: _node.hasFocus && _focus == id,
      onSelect: () {
        _node.requestFocus();
        _fingers || _picking ? _pickToo(id) : _select(EntrySelection.only(id));
      },
      onOpen: () => _open(id),
      editor: !renaming
          ? null
          : ExplorerRenameField(
              key: _editor,
              file: f,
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
              problemWith: (name) => _problemWith(f, name),
              onDone: (name) => _rename(f, name),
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

  Widget _items(BrowserState s, ExplorerView view) {
    final layout = _layout!;
    final columns = view == ExplorerView.details && !_compact
        ? _columns
        : const <ExplorerColumn, double>{};
    final clip = ref.watch(clipboardControllerProvider);
    final cut = {
      if (clip.isCut && clip.remote == s.remote && clip.parentPath == s.path)
        for (final f in clip.files) f.name,
    };
    final besideRows = view == ExplorerView.details
        ? _rowsWidth - _rowWidth
        : 0.0;
    Widget list = CustomScrollView(
      key: ValueKey((_place, layout.axis)),
      controller: _scroll,
      scrollDirection: layout.axis,
      // Few files can be pulled down too.
      physics: _fingers && !layout.sideways
          ? const AlwaysScrollableScrollPhysics()
          : null,
      slivers: [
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
            child: IgnorePointer(
              child: DecoratedBox(
                key: const ValueKey('explorer selection box'),
                decoration: BoxDecoration(
                  color: c.primary.withValues(alpha: .18),
                  border: Border.all(color: c.primary),
                ),
              ),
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
          32 * math.max(1, MediaQuery.textScalerOf(context).scale(12) / 12),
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
          filtered ? 'No matches' : 'This folder is empty.',
          style: TextStyle(color: c.textMuted, fontSize: 12),
        ),
      ),
    );
  }

  /// The flat views, with everything a mouse does in them.
  Widget _flatArea(BrowserState s, ExplorerView view) {
    var message = _message(s, empty: _files.isEmpty);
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
          _pointer = e.localPosition;
          _updateHover();
        },
        onExit: (_) {
          _pointer = null;
          _updateHover();
        },
        child: GestureDetector(
          key: _areaKey,
          behavior: HitTestBehavior.opaque,
          supportedDevices: explorerTouchDevices,
          onLongPressStart: _touchMenu,
          child: NotificationListener<ScrollNotification>(
            onNotification: _scrollChanged,
            child: message ?? _items(s, view),
          ),
        ),
      ),
    );
    return _dropArea(
      s,
      folderAt: (at) {
        final i = _itemAt(at);
        return i == null || !_files[i].isDir
            ? null
            : (id: _ids[i], path: joinPath(s.path, _files[i].name));
      },
      child: _scrollbars(
        rows: rows,
        wide: rows && view == ExplorerView.details && !_compact,
        child: ExplorerFilesDraggable(
          canStart: () => _press?.drags ?? false,
          start: _startDrag,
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

  /// Says over [child] where a drop would go and what it would do.
  Widget _dropArea(
    BrowserState s, {
    required ({String id, String path})? Function(Offset at) folderAt,
    required Widget child,
  }) {
    final c = AircloneTheme.of(context);
    final canMove =
        ref.watch(remoteFeaturesProvider(s.remote!.fs)).valueOrNull?['Move'] ==
        true;
    final at = _dropAt;
    return ExplorerDropMonitor(
      remote: s.remote!,
      path: s.path,
      movesItself: canMove,
      folderAt: folderAt,
      onOver: _dragOver,
      child: Stack(
        fit: StackFit.expand,
        children: [
          child,
          if (_drop case final drop? when at != null) ...[
            if (drop.item == null)
              IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border.all(color: c.primary, width: 2),
                  ),
                ),
              ),
            CustomSingleChildLayout(
              delegate: ExplorerNearPointer(at),
              child: IgnorePointer(child: ExplorerDropLabel(drop)),
            ),
          ],
        ],
      ),
    );
  }

  /// Under a finger, [files] are listed again when they are pulled down.
  Widget _pulling(Widget files) => _fingers
      ? RefreshIndicator(onRefresh: _ctrl.refresh, child: files)
      : files;

  Widget _gallery(BrowserState s) => MediaGallery(
    entries: s.visibleEntries,
    state: s,
    remote: s.remote!,
    gridSize: s.gridSize,
    onOpen: _ctrl.enterDir,
    onToggle: (f) => _toggle || _touch && s.hasSelection
        ? _ctrl.toggleSelect(f.name)
        : _ctrl.selectOnly(f.name),
    onSwitchToList: () => _views.choose(_pane, ExplorerView.details),
    onPreview: (f) => _preview(_galleryLoc(s, f)),
    onContextMenu: (f, at) {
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
    return _dropArea(
      s,
      folderAt: (at) => switch (_treeKey.currentState?.folderAt(at.dy)) {
        final row? => (id: row.path, path: row.path),
        null => null,
      },
      child: _scrollbars(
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
                  child: ExplorerFilesDraggable(
                    canStart: () => _treeKey.currentState?.canDrag ?? false,
                    start: () => _treeKey.currentState?.startDrag(),
                    child: ExplorerTreeView(
                      key: _treeKey,
                      pane: _ctrl,
                      state: s,
                      rows: rows,
                      columns: _columns,
                      rowHeight: _rowHeight,
                      beside: _rowsWidth - _rowWidth,
                      scroll: _scroll,
                      active: ref.watch(activePaneProvider) == _pane,
                      focused: _node.hasFocus,
                      touch: ExplorerFormScope.of(context).touch,
                      cut: {
                        if (clip.isCut && clip.remote == s.remote)
                          for (final f in clip.files)
                            joinPath(clip.parentPath, f.name),
                      },
                      dropTarget: _drop?.item,
                      artOf: (row) => _art(
                        s.copyWith(path: row.parentPath),
                        row.file,
                        ExplorerFileItem.artSize(ExplorerView.details),
                      ),
                      onFocus: _node.requestFocus,
                      onPreview: (row) => _preview(treeLoc(s, row)),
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
          controller: _results,
          artOf: (h) => _art(
            s.copyWith(path: h.parentPath),
            h.entry,
            ExplorerCompactRow.artSize,
          ),
          onOpen: _openHit,
          onMenu: (h, at) => _itemMenu(searchHitLoc(ref, _pane, h), at),
        )
      : ExplorerSearchResults(
          state: s,
          controller: _results,
          rowHeight: _rowHeight,
          artOf: (h) => _art(
            s.copyWith(path: h.parentPath),
            h.entry,
            ExplorerFileItem.artSize(ExplorerView.details),
          ),
          active: ref.watch(activePaneProvider) == _pane,
          focused: _node.hasFocus,
          onSelect: (h) => _ctrl.selectSearchHit(h.absPath),
          onOpen: _openHit,
          onMenu: (h, at) {
            _ctrl.selectSearchHit(h.absPath);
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
    return ExplorerDetailsHeader(
      files: entries == null ? _files : [for (final r in entries) r.file],
      indentOf: entries == null
          ? null
          : (i) => explorerTreeIndent(entries[i], name),
      columns: ref.read(explorerColumnsProvider(_pane)),
      width: _width,
      scroll: _titles,
      sorted: byType != null
          ? ExplorerColumn.type
          : switch (s.sortKey) {
              SortKey.name => ExplorerColumn.name,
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
      onResized: () => setState(() {}),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(paneProvider(_pane), _paneChanged);
    ref.listen(paneProvider(1 - _pane), _otherChanged);
    ref.listen(explorerFileAskProvider(_pane), (_, ask) => _asked(ask));
    ref.listen(folderOutcomeProvider, (_, o) => _outcome(o));
    ref.listen(activePaneProvider, (_, active) {
      if (active == _pane && !_wasActive) _afterFrame(_takeFocus);
      _wasActive = active == _pane;
    });
    ref.listen(explorerViewProvider, (_, _) {
      final pane = _pane;
      final views = _views;
      // The saved choices came in, or the other pane shows the same remote.
      scheduleMicrotask(() {
        if (mounted) views.fit(pane);
      });
    });
    ref.watch(explorerViewProvider);
    final compact = ExplorerFormScope.of(context).form == ExplorerForm.compact;
    final s = ref.watch(paneProvider(_pane));
    final style = ExplorerStyle.of(context);
    ref.read(explorerColumnsProvider(_pane)).textScale = explorerTextScale(
      context,
    );
    if (s.remote == null || s.activeIsConsole) {
      return ColoredBox(color: style.content, child: const SizedBox.expand());
    }
    _readRows(s);
    final view = _views.viewOf(s);
    final inResults = s.search.inSubfolders;
    final flat = view.isFlat && !inResults;
    final tree = view == ExplorerView.tree && !inResults;
    if (!flat) _layout = null;

    return LayoutBuilder(
      builder: (context, box) {
        _width = box.maxWidth;
        final List<TreeRow> treeRows = tree
            ? _treeRows.of(s, byType: _views.byTypeIn(s))
            : const [];
        final Widget body;
        if (flat) {
          body = LayoutBuilder(
            builder: (context, area) {
              _setLayout(
                view == ExplorerView.details
                    ? ExplorerItemLayout.details(_rowWidth, _rowHeight)
                    : ExplorerItemLayout.of(
                        view,
                        area.biggest,
                        fill: _compact,
                        corners: _touch && !_compact,
                        denseRow: ExplorerSizing.of(context).denseRow,
                      ),
              );
              return _flatArea(s, view);
            },
          );
        } else {
          body = Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: (_) => _node.requestFocus(),
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onSecondaryTapUp: (d) => widget.onFolderMenu(d.globalPosition),
              child: inResults
                  ? _searchResults(s)
                  : tree
                  ? _tree(s, treeRows)
                  : _message(s, empty: s.visibleEntries.isEmpty) ?? _gallery(s),
            ),
          );
        }
        final c = AircloneTheme.of(context);
        final searching = s.filter.trim().isNotEmpty;
        return Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (_) => _activate(),
          child: Material(
            color: style.content,
            child: NativePaneDropRegion(
              onDrop: _dropped,
              onOsFiles: (paths) {
                final (remote, path) = _uploadTo;
                final w = _window;
                uploadLocal(w.context, w.ref, paths, remote, path);
              },
              onOsFileData: (file) {
                final (remote, path) = _uploadTo;
                final w = _window;
                return uploadDroppedBytes(w.context, w.ref, file, remote, path);
              },
              // The flat views show the target themselves, in detail.
              highlightColor: flat || tree ? Colors.transparent : c.primary,
              child: Focus(
                focusNode: _node,
                onKeyEvent: _key,
                // The item the keyboard is on says that it is; see below.
                includeSemantics: false,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Elsewhere the search box says how far it reaches, and the
                    // status bar what was found.
                    if (compact &&
                        (inResults || s.search.open || s.filter.isNotEmpty))
                      ExplorerCompactSearchStrip(pane: _pane, state: s),
                    if (view == ExplorerView.details && !inResults && !compact)
                      _header(s),
                    if (tree) _header(s, treeRows),
                    if (!inResults &&
                        s.hiddenUndecryptable > 0 &&
                        s.visibleEntries.isNotEmpty)
                      hiddenNamesBanner(c, s.hiddenUndecryptable),
                    if (!inResults && s.isStale)
                      staleListingBar(context, ref, _pane, s),
                    Expanded(
                      key: const ValueKey('files'),
                      child: Semantics(
                        container: true,
                        explicitChildNodes: true,
                        label:
                            '${inResults ? 'Search results' : 'Files'} in '
                            '${s.path.isEmpty ? s.remote!.name : s.path.split('/').last}',
                        focusable: true,
                        focused: _node.hasPrimaryFocus && !_onItem(s),
                        child: _pulling(KeyedSubtree(key: _body, child: body)),
                      ),
                    ),
                    if (!inResults && searching)
                      SearchSubfoldersRow(
                        query: s.filter,
                        onTap: () =>
                            _ctrl.setSearchScope(SearchScope.subfolders),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Makes exactly [to] the selection of a pane that has [from] selected. Nothing
/// is told when they are the same.
void selectExactly(BrowserController pane, Set<String> from, Set<String> to) {
  if (setEquals(from, to)) return;
  to.isEmpty ? pane.clearSelection() : pane.setSelection(to);
}

class _KeepAlive extends StatefulWidget {
  const _KeepAlive({required this.child});
  final Widget child;

  @override
  State<_KeepAlive> createState() => _KeepAliveState();
}

class _KeepAliveState extends State<_KeepAlive>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return widget.child;
  }
}

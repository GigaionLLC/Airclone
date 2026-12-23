import 'dart:async';
import 'dart:math' as math;

import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/models/job.dart';
import '../../rclone/models/remote.dart';
import '../../state/browser_controller.dart';
import '../../state/clipboard_controller.dart';
import '../../state/entry_selection.dart';
import '../../state/explorer_view.dart'
    show ExplorerFileAsk, explorerFileAskProvider;
import '../../state/file_ops.dart';
import '../../state/folder_outcome.dart';
import '../../state/layout_options.dart';
import '../../state/linux_options.dart';
import '../../state/list_navigation.dart';
import '../../state/reconnect.dart';
import '../../state/remote_features.dart';
import '../../state/same_disk.dart';
import '../../state/window_tabs.dart';
import '../browser_pane.dart' show BrowserPane;
import '../browser_transfer_actions.dart';
import '../change_failure.dart';
import '../commands/app_commands.dart';
import '../commands/entry_target.dart';
import '../commands/file_actions.dart';
import '../commands/primary_key.dart';
import '../commands/window_scope.dart';
import '../layout_kit/box_select.dart';
import '../layout_kit/drag.dart';
import '../layout_kit/drag_keys.dart';
import '../layout_kit/places.dart';
import '../layout_kit/press_gate.dart';
import '../layout_kit/text_size.dart';
import '../layout_kit/touch.dart';
import '../listing_notices.dart';
import '../native_drag.dart';
import '../op_failure.dart';
import '../pane_drag.dart';
import '../paste_action.dart';
import '../theme/tokens.dart';
import '../touch.dart';
import 'linux_drag.dart';
import 'linux_grid_tile.dart';
import 'linux_grid_view.dart';
import 'linux_item.dart';
import 'linux_items_layout.dart';
import 'linux_list_header.dart';
import 'linux_list_row.dart';
import 'linux_list_view.dart';
import 'linux_menus.dart';
import 'linux_message.dart';
import 'linux_pill.dart';
import 'linux_rename_bubble.dart';
import 'linux_rows.dart';
import 'linux_search_field.dart';
import 'linux_search_results.dart';
import 'linux_spec.dart' show linuxIconSteps;
import 'linux_style.dart';
import 'linux_touch.dart';

part 'linux_file_area_drag.dart';
part 'linux_file_area_follow.dart';
part 'linux_file_area_keys.dart';
part 'linux_file_area_pointer.dart';
part 'linux_file_area_views.dart';

/// The panes whose files are on the screen here, with who draws them. In a
/// narrow window another layout does, and asks of its own are all it answers.
final _shownProvider = Provider<Map<int, Object>>((_) => {});

/// Whether the name [s] is about can be edited where it is, for `linuxSpec`. A
/// rename then comes as `ExplorerFileAsk.rename`, and is for the selected entry:
/// no for one that was only clicked. No asks in a dialog.
bool linuxRenamesInPlace(CommandScope s) {
  final state = s.state;
  final one = s.one;
  if (one == null || s.place != null || state.viewMode == ViewMode.media) {
    return false;
  }
  if (!s.ref.read(_shownProvider).containsKey(s.pane)) return false;
  final picked = state.search.inSubfolders
      ? state.search.isSelectedAs(one.path, one.file.isDir)
      : state.viewMode.byPath
      ? state.isTreeSelected(one.path)
      : one.parentPath == state.path && state.isSelected(one.file.name);
  return picked &&
      (state.search.inSubfolders ||
          selectionGroups(state).fold(0, (n, g) => n + g.files.length) == 1);
}

/// The files of [pane], which has a remote open, in the view it is set to. It
/// answers `explorerFileAskProvider(pane)`: focus and rename.
///
/// The rows are those of the pane in its order ([LinuxRows]), and **what is
/// selected is the pane's own selection**, read back from it on every change and
/// never kept here, because Delete and Cut act on that. Kept here is only where
/// the keyboard is.
class LinuxFileArea extends ConsumerStatefulWidget {
  const LinuxFileArea({super.key, required this.pane});
  final int pane;

  /// How long a folder may take to list before that shows.
  static const quiet = Duration(milliseconds: 300);

  /// Between letting go of a key and of the mouse, meant as one.
  static const handSpread = Duration(milliseconds: 200);

  @override
  ConsumerState<LinuxFileArea> createState() => _LinuxFileAreaState();
}

/// One tab at one folder.
typedef _Place = (Object tab, String? fs, String path);

/// A search in one tab, and how its folder was before it began.
class _Search {
  _Search(this.place, this.selection, this.scroll);
  final _Place place;
  final EntrySelection selection;
  final double scroll;

  /// The result that was selected without anybody asking for it.
  String? first;
}

/// The last press in the window, and what the panes had open then. The second of
/// two quick clicks on something that opens at the first, such as a card of All
/// locations, comes down on a file that nobody pointed at.
class LinuxLastPress {
  Duration _time = Duration.zero;
  Offset _at = Offset.zero;
  List<_Place> _places = const [];

  /// Called once the files have heard of [e].
  void note(WidgetRef ref, PointerDownEvent e) {
    _time = e.timeStamp;
    _at = e.position;
    _places = [
      for (final pane in [0, 1]) _placeIn(ref, pane),
    ];
  }

  static _Place _placeIn(WidgetRef ref, int pane) {
    final s = ref.read(paneProvider(pane));
    return (
      ref.read(paneProvider(pane).notifier).currentTab,
      s.remote?.fs,
      s.path,
    );
  }

  /// Whether [e] belongs to a double click that began on what [pane] showed
  /// before.
  bool _ledHere(WidgetRef ref, int pane, PointerDownEvent e) =>
      _places.isNotEmpty &&
      _places[pane] != _placeIn(ref, pane) &&
      e.timeStamp - _time <= _doubleClick &&
      (e.position - _at).distance <= 6;
}

const _doubleClick = Duration(milliseconds: 500);

final linuxLastPressProvider = Provider((_) => LinuxLastPress());

/// By tab. A tab with All locations takes the files off the screen, and a search
/// in the tab behind it goes on.
final _searchesProvider = Provider<Expando<_Search>>((_) => Expando());

/// Starts a folder at its remembered place, with no jump on screen.
class _Scroll extends ScrollController {
  double start = 0;
  @override
  double get initialScrollOffset => start;
}

/// A mouse button, or a finger, that is down.
class _Press {
  _Press(
    PointerDownEvent e, {
    required this.content,
    this.id,
    this.touch = false,
    this.drags = false,
    this.boxFrom,
    this.onUp,
  }) : pointer = e.pointer,
       global = e.position;

  final int pointer;
  final Offset global;

  /// Where it went down, in scrolled coordinates.
  final Offset content;

  /// The item it went down on.
  final String? id;
  final bool touch;

  /// Moving drags the selected items.
  final bool drags;

  /// Moving draws a selection box, starting from this selection. Null: no box.
  final EntrySelection? boxFrom;

  /// Left for the release, because a drag may follow instead.
  final VoidCallback? onUp;
}

/// The files as they were drawn last.
typedef _Drawn = ({
  _Place place,
  BrowserState state,
  LinuxRows rows,
  LinuxItemsLayout layout,
  LinuxListFit? list,
});

class _LinuxFileAreaState extends ConsumerState<LinuxFileArea> {
  final _node = FocusNode(debugLabel: 'linux files');
  final _areaKey = GlobalKey();
  final _paneKey = GlobalKey();
  final _scroll = _Scroll();
  final _navigator = ListNavigator();
  late final Map<int, Object> _shown = ref.read(_shownProvider);

  LinuxRows _rows = LinuxRows.none;
  late _Place _place = _placeOf(_state);

  /// The folder just left for one above it, to go on from.
  String? _cameFrom;

  /// Where the keyboard was when this step of the history was left.
  String? _wasOn;
  String? _anchor;
  String? _focus;

  /// A key was used last, so where the keyboard is shows.
  bool _framed = false;
  bool _selecting = false;
  bool _wasActive = false;

  Timer? _quietTimer;
  bool _slow = false;
  _Drawn? _drawn;

  /// The place and the rows that are on the screen.
  (_Place, LinuxRows)? _shows;

  /// What is on screen is still what the pane has open. In the moment between a
  /// change and the picture of it an item is not where it is seen, and a file of
  /// its name can be in the other folder too: a press then is about nothing.
  bool get _seen =>
      _shows?.$1 == _placeOf(_state) && identical(_shows?.$2, _rows);

  LinuxItemsLayout? _layout;
  LinuxListFit? _list;
  _Place? _laidOut;
  double _wheel = 0;

  final _pointer = ValueNotifier<Offset?>(null);
  final _hover = ValueNotifier<int?>(null);
  _Press? _press;

  /// What the finger came down on, for when it turns out to be held.
  ({_Place place, String? id})? _finger;
  ({String id, Duration time, Offset at})? _click;
  Rect? _box; // in scrolled coordinates
  EntrySelection _boxFrom = EntrySelection.empty;
  Offset _boxPointer = Offset.zero;
  late final _edge = KitEdgeScroll(_scrollBy);

  // Kept, because every mention of a method of an extension is another one, and
  // what was added could not be taken away again.
  late final KeyEventCallback _onAnyKey = _heldKeyChanged;
  late final PointerRoute _onAnyPointer = _pointerAnywhere;

  // ---- A search ----

  /// The searches of the tabs, for as long as those are there.
  late final Expando<_Search> _searches = ref.read(_searchesProvider);

  /// The place of the result that was deleted.
  int? _nextResult;

  /// The result that was selected when the folders were looked through again,
  /// and whether nobody had asked for it: it was only the first.
  ({String path, bool? isDir, bool first})? _keptResult;

  // ---- A drag ----

  KitDropTarget? _drop;

  /// The last one before the pointer left, which is what a drop goes by.
  KitDropTarget? _lastDrop;

  /// What the label said until a key was let go of a moment ago.
  KitDropTarget? _saidWithKey;
  Timer? _beforeKey;
  bool _dragSeen = false;
  Offset? _dropAt;
  PaneDragData? _dragged;
  Timer? _hold;

  /// The folder that opens when the files stay over it, or null.
  String? _holding;

  /// Where the pointer was when a folder opened under it. Until it moves, what
  /// has come under it does not count.
  Offset? _openedAt;

  /// Where the drag was before it opened folders, and the last of those.
  ({int step, _Place now})? _heldFrom;

  // ---- Changes ----

  /// The path of the item whose bubble is open.
  String? _renaming;
  final _renameAt = ValueNotifier<Rect?>(null);
  final _renameRules = ValueNotifier<LinuxNameRules?>(null);
  (_Place, String)? _renamed;

  /// Names that were put into [_addedTo] and are to be selected as they come in.
  Set<String> _added = const {};
  String _addedTo = '';

  /// Files were deleted, so the next one is to be selected.
  bool _deleted = false;

  /// What took the place of the item with the keyboard, which went away before
  /// anybody said that it was deleted.
  String? _wasNext;

  int get _pane => widget.pane;

  /// For everything that asks or transfers: this view goes away with its folder,
  /// tab or split, and the work must not.
  WindowScope get _window => windowOf(context, ref);
  BrowserState get _state => ref.read(paneProvider(_pane));
  BrowserController get _ctrl => ref.read(paneProvider(_pane).notifier);

  bool get _tree =>
      _state.viewMode == ViewMode.tree && !_state.search.inSubfolders;
  bool get _results => _state.search.inSubfolders;
  bool get _isGrid => _state.viewMode == ViewMode.grid;
  LinuxInput get _input => LinuxScope.read(context).input;

  /// Another layout's view: photos by date.
  static bool _isMedia(BrowserState s) =>
      s.viewMode == ViewMode.media && !s.search.inSubfolders;

  _Place _placeOf(BrowserState s) => (_ctrl.currentTab, s.remote?.fs, s.path);

  bool get _toggle => primaryPressed();
  bool get _shift => HardwareKeyboard.instance.isShiftPressed;

  @override
  void initState() {
    super.initState();
    _shown[_pane] = this;
    _scroll.addListener(_scrolled);
    _node.addListener(_focusChanged);
    HardwareKeyboard.instance.addHandler(_onAnyKey);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onAnyPointer);
    _wasOn = _ctrl.place.focused;
    _scroll.start = _ctrl.place.scroll;
    _rows = LinuxRows.of(_state, _rows);
    _landed();
    _watchLoading(_state);
    _wasActive = ref.read(activePaneProvider) == _pane;
    _afterFrame(_takeFocus);
    // Over from All locations in another tab: these rows may be old.
    _afterFrame(() => unawaited(_ctrl.catchUp()));
  }

  @override
  void didUpdateWidget(LinuxFileArea old) {
    super.didUpdateWidget(old);
    if (old.pane == _pane) return;
    if (identical(_shown[old.pane], this)) _shown.remove(old.pane);
    _shown[_pane] = this;
    _arrive(_state);
  }

  @override
  void dispose() {
    if (identical(_shown[_pane], this)) _shown.remove(_pane);
    HardwareKeyboard.instance.removeHandler(_onAnyKey);
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onAnyPointer);
    _quietTimer?.cancel();
    _hold?.cancel();
    _beforeKey?.cancel();
    _edge.stop();
    _node.dispose();
    _scroll.dispose();
    _pointer.dispose();
    _hover.dispose();
    _renameAt.dispose();
    _renameRules.dispose();
    super.dispose();
  }

  void _afterFrame(VoidCallback run) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) run();
    });
  }

  /// `setState` for the parts of this class in other files.
  void _redraw([VoidCallback? change]) => setState(change ?? () {});

  @override
  Widget build(BuildContext context) {
    ref.listen(paneProvider(_pane), _paneChanged);
    ref.listen(paneProvider(1 - _pane), _otherChanged);
    ref.listen(explorerFileAskProvider(_pane), (_, ask) => _asked(ask));
    ref.listen(folderOutcomeProvider, (_, o) => _outcome(o));
    ref.listen(sameDiskProvider, (_, _) => _diskKnown());
    ref.watch(linuxSelectModeProvider(_pane));
    ref.listen(activePaneProvider, (_, active) {
      if (active == _pane && !_wasActive) _afterFrame(_takeFocus);
      _wasActive = active == _pane;
    });
    final s = ref.watch(paneProvider(_pane));
    final style = LinuxStyle.of(context);
    if (s.remote == null || s.activeIsConsole) {
      return ColoredBox(
        color: style.color.content,
        child: const SizedBox.expand(),
      );
    }
    _rows = LinuxRows.of(s, _rows);
    if (_renaming != null) _afterFrame(_followRename);
    // Files of another app all go where the label says when they are let go of,
    // though the last can come in minutes after the first, with another folder
    // open or this view gone. Every drag draws this anew.
    final drop = _lastDrop;
    final w = _window;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _activate(),
      child: Material(
        color: style.color.content,
        child: NativePaneDropRegion(
          onDrop: _dropped,
          onOsFiles: (paths) {
            _heldFrom = null;
            if (drop == null) return;
            uploadLocal(w.context, w.ref, paths, drop.remote, drop.path);
          },
          onOsFileData: (file) async {
            _heldFrom = null;
            if (drop == null) return;
            await uploadDroppedBytes(
              w.context,
              w.ref,
              file,
              drop.remote,
              drop.path,
            );
          },
          // The files show the target themselves.
          highlightColor: Colors.transparent,
          // All that takes a drop is watched, so there is none without a label.
          child: KitDragWatch(
            onOver: (files, at, _) => _dragOver(files, at),
            onLeft: _dragLeft,
            child: Stack(
              key: _paneKey,
              fit: StackFit.passthrough,
              children: [
                Focus(
                  focusNode: _node,
                  onKeyEvent: _key,
                  // The item the keyboard is on says that it is.
                  includeSemantics: false,
                  child: _isMedia(s) ? _media(s) : _files(s),
                ),
                if ((_drop, _dropAt) case (final drop?, final at?))
                  Positioned.fill(child: _dropLabel(s, drop, at)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

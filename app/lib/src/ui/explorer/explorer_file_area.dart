import 'dart:async';
import 'dart:math' as math;

import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/display_name.dart';
import '../../rclone/models/job.dart';
import '../../rclone/models/remote.dart';
import '../../state/browser_controller.dart';
import '../../state/clipboard_controller.dart';
import '../../state/cloud_placeholder.dart';
import '../../state/engine_controller.dart';
import '../../state/entry_selection.dart';
import '../../state/explorer_groups.dart';
import '../../state/explorer_view.dart';
import '../../state/file_ops.dart';
import '../../state/folder_outcome.dart';
import '../../state/hidden_files.dart';
import '../../state/layout_options.dart';
import '../../state/list_navigation.dart';
import '../../state/reconnect.dart' show remoteUsesSignInProvider;
import '../../state/remote_features.dart';
import '../../state/thumbnail_prefs.dart';
import '../../state/type_to_find.dart';
import '../../state/window_tabs.dart';
import '../thumb_request.dart' show buildThumbRequest;
import '../browser_transfer_actions.dart';
import '../change_failure.dart';
import '../column_header.dart' show SortKey;
import '../commands/entry_target.dart';
import '../commands/file_actions.dart';
import '../commands/primary_key.dart';
import '../commands/thumbnail_commands.dart' show refreshPane;
import '../commands/window_scope.dart';
import '../layout_kit/box_select.dart';
import '../layout_kit/drag.dart';
import '../layout_kit/item_layout.dart';
import '../layout_kit/press_gate.dart';
import '../layout_kit/rename_field.dart';
import '../layout_kit/text_size.dart';
import '../layout_kit/touch.dart';
import '../big_folder_notice.dart';
import '../listing_notices.dart';
import '../media_gallery.dart';
import '../native_drag.dart';
import '../op_failure.dart';
import '../pane_drag.dart';
import '../pane_search_box.dart';
import '../paste_action.dart';
import '../reveal_row.dart';
import '../theme/tokens.dart';
import '../touch.dart';
import 'explorer_compact_row.dart';
import 'explorer_compact_search.dart';
import 'explorer_compact_sheet.dart';
import 'explorer_file_area_details.dart';
import 'explorer_file_area_drag.dart';
import 'explorer_file_area_failed.dart';
import 'explorer_file_area_layout.dart';
import 'explorer_file_area_tile.dart';
import 'explorer_file_area_touch.dart';
import 'explorer_file_area_tree.dart';
import 'explorer_form.dart';
import 'explorer_item_art.dart';
import 'explorer_search_results.dart';
import 'explorer_style.dart';
import '../big_folder_scroll.dart';

part 'explorer_file_area_changes.dart';
part 'explorer_file_area_follow.dart';
part 'explorer_file_area_keyboard.dart';
part 'explorer_file_area_pointer.dart';
part 'explorer_file_area_views.dart';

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

  /// The clock that groups by date go by.
  @visibleForTesting
  static DateTime Function() now = DateTime.now;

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
  final _paneKey = GlobalKey();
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
  List<RcloneFile>? _listing;

  /// The headings between the rows, when there are any. The rows of a folded
  /// one are not among [_files], so nothing here can get at them.
  List<ExplorerGroup> _groups = const [];
  Set<String> _folded = const {};
  ExplorerGroupBy _groupedBy = ExplorerGroupBy.none;
  int _firstWeekday = 0;

  /// The heading the keyboard is on, instead of [_focus].
  String? _onHeading;
  int? _hoverHeading;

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
  KitItemLayout? _layout;
  _Place? _laidOut;

  /// The rows on screen and their ids. [_files] can be a frame ahead of them,
  /// and a press is about what was seen.
  List<RcloneFile> _drawn = const [];
  List<String> _drawnIds = const [];

  /// The place and the view on screen. See [_seen].
  (_Place, ExplorerView, bool)? _shows;
  bool _keepPicked = false;
  double _wheel = 0;
  double _width = 0;

  Offset? _pointer; // the mouse on the screen, while it hovers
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
  late final _edge = KitEdgeScroll(_scrollBy);

  KitDropTarget? _drop;

  final _lastDrop = KitLastDrop();

  /// What was open then. An earlier drag says nothing about another folder.
  _Place? _lastDropIn;
  Offset? _dropAt;

  String? _renaming;

  /// What is not shown of the name being edited, and put back behind it.
  String _renamingEnd = '';

  /// Of the name box, which goes on in another kind of row when the form
  /// changes under it. A new one for every rename.
  GlobalKey _editor = GlobalKey();

  /// New names on their way to the remote, by the place and the old one.
  final _renames = <(String?, String, String), String>{};
  (_Place, String)? _renamed;

  /// Names that were put here and are to be selected as they come in.
  Set<String> _added = const {};

  /// The keyboard is to go to the first result once the search has found some.
  bool _toFirstHit = false;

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
  LayoutOptions get _options => ref.read(layoutOptionsProvider);

  /// Items have a box to tick, for a mouse.
  bool get _boxes => _options.checkBoxes && !_touch;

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

  /// The pointer that went down on the menu button of an item, and on its box.
  int? _onCorner;
  int? _onBox;

  /// The view with items this class lays out itself is on screen.
  bool get _flat => _view.isFlat && !_state.search.inSubfolders;
  bool get _inTree => _view == ExplorerView.tree && !_state.search.inSubfolders;

  final _treeRows = ExplorerTreeRows();
  final _treeKey = GlobalKey<ExplorerTreeViewState>();

  _Place _placeOf(BrowserState s) => (_ctrl.currentTab, s.remote?.fs, s.path);

  (_Place, ExplorerView, bool) _showing(BrowserState s) =>
      (_placeOf(s), _views.viewOf(s), s.search.inSubfolders);

  /// What is on screen is still what the pane has open. For a moment after
  /// another tab, folder or view was chosen it is not, and what is pressed then
  /// was meant for what is seen: a file of that name can be in both.
  bool get _seen => _shows == _showing(_state);

  HardwareKeyboard get _keys => HardwareKeyboard.instance;
  bool get _toggle => primaryPressed();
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
  void didChangeDependencies() {
    super.didChangeDependencies();
    _firstWeekday = MaterialLocalizations.of(context).firstDayOfWeekIndex;
  }

  @override
  void didUpdateWidget(ExplorerFileArea old) {
    super.didUpdateWidget(old);
    if (old.pane != _pane) _arrive(_state);
  }

  @override
  void dispose() {
    _quietTimer?.cancel();
    _lastDrop.forget();
    _edge.stop();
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

  /// `setState` for the parts of this class in other files.
  void _redraw([VoidCallback? change]) => setState(change ?? () {});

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
    ref.watch(layoutOptionsProvider);
    final compact = ExplorerFormScope.of(context).form == ExplorerForm.compact;
    final s = ref.watch(paneProvider(_pane));
    final style = ExplorerStyle.of(context);
    ref.watch(explorerColumnChoiceProvider);
    ref.read(explorerColumnsProvider(_pane))
      ..textScale = textScaleOf(context)
      ..touch = ExplorerSizing.of(context).touch;
    if (s.remote == null || s.activeIsConsole) {
      return ColoredBox(color: style.content, child: const SizedBox.expand());
    }
    _readRows(s);
    final view = _views.viewOf(s);
    final inResults = s.search.inSubfolders;
    final flat = view.isFlat && !inResults;
    final tree = view == ExplorerView.tree && !inResults;
    if (!flat) _layout = null;
    _shows = _showing(s);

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
                _groups.isNotEmpty
                    ? ExplorerGroupsLayout(
                        _lineWidth(view),
                        _lineHeight(view),
                        head: ExplorerGroupHeading.heightOf(
                          context,
                          compact: identical(
                            ExplorerSizing.of(context),
                            ExplorerSizing.compactMouse,
                          ),
                        ),
                        counts: [
                          for (final g in _groups)
                            _folded.contains(g.title) ? 0 : g.files.length,
                        ],
                      )
                    : view.canGroup
                    ? explorerRowsLayout(_lineWidth(view), _lineHeight(view))
                    : explorerCellsLayout(
                        view,
                        area.biggest,
                        fill: _compact,
                        corners: _touch && !_compact,
                        denseRow: ExplorerSizing.of(context).denseRow,
                        tile: ExplorerSizing.of(context).tile,
                        text: textScaleOf(context),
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
              onSecondaryTapUp: (d) {
                if (_seen) widget.onFolderMenu(d.globalPosition);
              },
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
          child: BigFolderScroll(
            pane: _pane,
            child: Material(
              color: style.content,
              child: NativePaneDropRegion(
                onDrop: _dropped,
                onOsDrop: () {
                  // All files of one drop go to one folder, also when the last
                  // comes minutes later, with another one open or this view gone.
                  final (w, remote, path) = _uploadTo(_state);
                  return (
                    paths: (paths) => uploadLocal(
                      w.context,
                      w.ref,
                      paths,
                      remote,
                      path,
                      destinationPartial:
                          s.isBigFolderIncomplete && path == s.path,
                    ),
                    data: (file) => uploadDroppedBytes(
                      w.context,
                      w.ref,
                      file,
                      remote,
                      path,
                    ),
                  );
                },
                // The flat views show the target themselves, in detail.
                highlightColor: flat || tree ? Colors.transparent : c.primary,
                child: Focus(
                  focusNode: _node,
                  onKeyEvent: _key,
                  // The item the keyboard is on says that it is; see below.
                  includeSemantics: false,
                  child: _dropArea(
                    s,
                    says: flat || tree,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Elsewhere the search box says how far it reaches, and the
                        // status bar what was found.
                        if (compact &&
                            (inResults || s.search.open || s.filter.isNotEmpty))
                          ExplorerCompactSearchStrip(pane: _pane, state: s),
                        if (view == ExplorerView.details &&
                            !inResults &&
                            !compact)
                          _header(s),
                        if (tree) _header(s, treeRows),
                        if (!inResults &&
                            s.hiddenUndecryptable > 0 &&
                            s.visibleEntries.isNotEmpty)
                          hiddenNamesBanner(c, s.hiddenUndecryptable),
                        if (!inResults)
                          ?quickConnectBar(context, ref, s.remote),
                        if (!inResults && s.isStale)
                          staleListingBar(context, ref, _pane, s),
                        if (!inResults) BigFolderNotice(pane: _pane),
                        Expanded(
                          key: const ValueKey('files'),
                          child: Semantics(
                            container: true,
                            explicitChildNodes: true,
                            label:
                                '${inResults ? 'Search results' : 'Files'} in '
                                '${displayName(s.path.isEmpty ? s.remote!.name : s.path.split('/').last)}',
                            focusable: true,
                            focused: _node.hasPrimaryFocus && !_onItem(s),
                            child: _pulling(
                              KeyedSubtree(
                                key: _body,
                                child: KitPressGate(
                                  open: () => _seen,
                                  child: body,
                                ),
                              ),
                            ),
                          ),
                        ),
                        ?googleSignInBar(context, ref, s.remote),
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

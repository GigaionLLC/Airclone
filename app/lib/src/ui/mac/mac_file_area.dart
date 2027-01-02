import 'dart:async';
import 'dart:math';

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
import '../../state/cloud_placeholder.dart' show thumbnailOptInProvider;
import '../../state/engine_controller.dart';
import '../../state/entry_selection.dart';
import '../../state/explorer_view.dart'
    show ExplorerFileAsk, askExplorerFiles, explorerFileAskProvider;
import '../../state/file_ops.dart';
import '../../state/folder_outcome.dart';
import '../../state/hidden_files.dart' show takenNameText;
import '../../state/layout_options.dart';
import '../../state/list_navigation.dart';
import '../../state/remote_features.dart';
import '../../state/thumbnail_prefs.dart';
import '../../state/type_to_find.dart';
import '../thumb_request.dart' show buildThumbRequest;
import '../browser_transfer_actions.dart';
import '../column_header.dart' show SortKey;
import '../commands/app_commands.dart';
import '../commands/entry_target.dart';
import '../commands/file_actions.dart' show dropOnto, hiddenOf, uploadLocal;
import '../commands/window_scope.dart';
import '../commands/thumbnail_commands.dart' show refreshPane;
import '../layout_kit/back.dart';
import '../layout_kit/box_select.dart';
import '../layout_kit/drag.dart';
import '../layout_kit/finger_drag.dart';
import '../layout_kit/item_layout.dart';
import '../layout_kit/press_gate.dart';
import '../layout_kit/rename_field.dart';
import '../layout_kit/text_size.dart';
import '../layout_kit/touch.dart';
import '../big_folder_notice.dart';
import '../big_folder_scroll.dart';
import '../listing_notices.dart';
import '../media_gallery.dart';
import '../native_drag.dart';
import '../new_folder_action.dart';
import '../op_failure.dart';
import '../pane_drag.dart';
import '../pane_search_box.dart' show SearchSubfoldersRow;
import '../paste_action.dart';
import '../theme/tokens.dart' show Space;
import '../touch.dart';
import 'mac_columns.dart';
import 'mac_compact_head.dart';
import 'mac_compact_row.dart';
import 'mac_entries.dart';
import 'mac_gallery_view.dart';
import 'mac_icon_view.dart';
import 'mac_icons.dart';
import 'mac_item.dart';
import 'mac_list_header.dart';
import 'mac_list_row.dart';
import 'mac_list_view.dart';
import 'mac_menus.dart';
import 'mac_message.dart';
import 'mac_search_results.dart';
import 'mac_status_bar.dart' show macHiddenCount;
import 'mac_style.dart';
import 'mac_touch_form.dart';
import 'mac_touch_select.dart';

part 'mac_file_area_changes.dart';
part 'mac_file_area_follow.dart';
part 'mac_file_area_keyboard.dart';
part 'mac_file_area_pointer.dart';
part 'mac_file_area_touch.dart';
part 'mac_file_area_views.dart';

/// Whether the name [s] is about can be edited where it is, for `macSpec`. A
/// rename then comes as `ExplorerFileAsk.rename`, and is for the selected entry:
/// no for one that was only clicked. No asks in a dialog.
bool macRenamesInPlace(CommandScope s) {
  final st = s.state;
  // What was found is in another folder than the one that is open. A keyboard on
  // the screen would cover half of the files, so fingers are asked in a dialog.
  if (st.search.inSubfolders || macIsTouch(s.ref)) return false;
  if (st.viewMode == ViewMode.columns) return macColumnsRenameInPlace(s);
  final one = s.one;
  // A window too narrow for this layout has other views.
  if (one == null || !_editsNames(s.pane, st)) return false;
  return switch (selectionGroups(st)) {
    [EntryGroup(:final parentPath, files: [final file])] =>
      joinPath(parentPath, file.name) == one.path,
    _ => false,
  };
}

final _onScreen = <_MacFileAreaState>{};

bool _editsNames(int pane, BrowserState s) =>
    (MacView.of(s) != null || s.viewMode == ViewMode.columns) &&
    _onScreen.any((a) => a._pane == pane);

/// New Folder, for `macSpec`: it is made at once under a name that is free, and
/// that name is then edited where it stands. Where it cannot be, the name is
/// asked for first.
Future<void> macNewFolder(CommandScope s) async {
  final st = s.state;
  final remote = st.remote;
  if (remote == null) return;
  // A filter would hide the new one.
  if (macIsTouch(s.ref) ||
      _Following._searches(st) ||
      !_editsNames(s.pane, st)) {
    return createFolderIn(s.context, s.ref, s.pane);
  }
  // All taken now: another tab may be in front before the remote has answered.
  final ctrl = s.controller;
  final tab = ctrl.currentTab;
  final folder = st.openFolder;
  // What is selected from now on was picked by the user.
  ctrl.clearSelection();
  // A new bucket has rules for its name, and cannot be renamed.
  final ops = s.ref.read(fileOpsProvider);
  if (await ops.bucketIn(remote, folder) != null) {
    // The dialog is for the folder that is open.
    if (!s.context.mounted || !identical(ctrl.currentTab, tab)) return;
    final now = s.ref.read(paneProvider(s.pane));
    if (now.remote != remote || now.openFolder != folder) return;
    return createFolderIn(s.context, s.ref, s.pane);
  }
  if (!s.context.mounted) return;
  final noting = ops.newFolderNote(remote, folder);
  final path = await _makeFolder(s, remote, folder);
  if (path == null) return;
  final note = await noting;
  if (note != null && s.context.mounted) {
    ScaffoldMessenger.maybeOf(
      s.context,
    )?.showSnackBar(SnackBar(content: Text(displayText(note))));
  }
  await ctrl.reloadFolders([folder], tab: tab);
  if (!s.context.mounted || !identical(ctrl.currentTab, tab)) return;
  final now = s.ref.read(paneProvider(s.pane));
  if (now.remote != remote || now.openFolder != folder || now.hasSelection) {
    return;
  }
  if (_Following._searches(now) || !_editsNames(s.pane, now)) return;
  final name = leafOf(path);
  if (!(now.childrenOf(folder) ?? const []).any((f) => f.name == name)) {
    if (now.openError == null) {
      ScaffoldMessenger.maybeOf(s.context)?.showSnackBar(
        SnackBar(
          content: Text(
            '"${displayName(name)}" was made, but ${displayName(remote.name)} does not show it. Some '
            'remotes keep no empty folders.',
          ),
        ),
      );
    }
    return;
  }
  // By path: the first column is not the folder it was made in.
  now.viewMode.byPath ? ctrl.selectTreeOnly(path) : ctrl.selectOnly(name);
  askExplorerFiles(s.ref, s.pane, ExplorerFileAsk.rename);
}

/// The path of the folder that was made in [folder], or null.
Future<String?> _makeFolder(
  CommandScope s,
  Remote remote,
  String folder,
) async {
  final ops = s.ref.read(fileOpsProvider);
  final client = s.ref.read(engineControllerProvider).client;
  String? made;
  await runOrReport(s.context, "Couldn't make a folder", () async {
    // Making one that exists changes nothing and fails nowhere, and the rename
    // that follows would then be of somebody's folder.
    final there = client == null
        ? null
        : await RcApi(
            client,
          ).operations.listOrNull(remote.listFs, folder, opt: Remote.namesOpt);
    if (there == null) {
      throw RcloneException(
        'operations/mkdir',
        'Could not check which names are free.',
      );
    }
    final taken = {for (final f in there) f.name.toLowerCase()};
    const base = 'untitled folder';
    var name = base;
    for (var n = 2; taken.contains(name); n++) {
      name = '$base $n';
    }
    await ops.newFolder(remote, folder, name);
    made = joinPath(folder, name);
  });
  return made;
}

/// The files of [pane], which has a remote open, in the view it is set to. It
/// answers `explorerFileAskProvider(pane)`: focus, rename and the menu.
///
/// The list, the icons, the gallery and the search results are drawn by widgets
/// of their own; everything the mouse and the keyboard do in them is here, once.
/// **What is highlighted is the pane's own selection**, read back from the pane
/// and never kept here, because Delete and Cut act on that. Kept here is only
/// where the keyboard is.
class MacFileArea extends ConsumerStatefulWidget {
  const MacFileArea({super.key, required this.pane});
  final int pane;

  @override
  ConsumerState<MacFileArea> createState() => _MacFileAreaState();
}

bool get _isMac => defaultTargetPlatform == TargetPlatform.macOS;

/// One tab at one folder, in one view.
typedef _Place = (Object tab, String? fs, String path, MacView? view);

/// Starts a folder at its remembered place, with no jump on screen.
class _Scroll extends ScrollController {
  double start = 0;
  @override
  double get initialScrollOffset => start;
}

/// Where on an item a point is.
enum _Part {
  /// The arrow that folds it.
  arrow,

  /// Its picture.
  item,
  name,

  /// The room beside its name in a list: a click selects the row, and a drag
  /// draws a box.
  rest,
}

/// A mouse button, or a finger, that is down.
class _Press {
  _Press({
    required this.pointer,
    required this.global,
    required this.content,
    this.id,
    this.dir,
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

  /// The item it went down on, and whether that was a folder.
  final String? id;
  final bool? dir;
  final bool touch;
  final bool menu;

  /// Moving drags the selected items.
  final bool drags;

  /// Moving draws a selection box, starting from this selection. Null: no box.
  final EntrySelection? boxFrom;

  /// Left for the release, because a drag may follow instead.
  final VoidCallback? onUp;
}

/// What a tab looked like before something was searched in it.
class _BeforeSearch {
  _BeforeSearch(this.fs, this.path, this.selected, this.focus, this.scroll);
  final String? fs;
  final String path;

  /// Full paths.
  final Set<String> selected;
  final String? focus;
  final double scroll;
}

/// By tab, so it also outlasts a look at the start page in another one.
final _beforeSearch = Expando<_BeforeSearch>();

class _MacFileAreaState extends ConsumerState<MacFileArea> {
  final _node = FocusNode(debugLabel: 'files');
  final _areaKey = GlobalKey();
  final _bodyKey = GlobalKey();
  final _scroll = _Scroll();
  final _across = ScrollController();

  final _navigator = ListNavigator();
  final _typing = TypeToFind();

  // The rows on screen, by id: see MacRows.idsOf.
  final _source = MacRows();
  List<TreeRow> _rows = const [];
  Map<String, int> _at = const {};
  List<String> _ids = const [];

  /// Without the lines that are no entry.
  List<String> _entries = const [];
  MacResultSort _resultSort = MacResultSort.best;
  bool _resultsUp = true;

  late _Place _place = _placeOf(_state);

  /// Where the keyboard was when this step of the history was left, or the
  /// folder that was just left for the one above it.
  String? _wasOn;
  String? _anchor;
  String? _focus;
  bool _selecting = false;
  bool _wasActive = false;

  /// The last change of what the keyboard is on came from a key.
  bool _byKey = false;

  final _offsets = <_Place, double>{};
  KitItemLayout? _layout;
  _Place? _laidOut;

  /// The rows on screen and their ids. [_rows] can be a frame ahead of them, and
  /// a press is about what was seen.
  List<TreeRow> _drawn = const [];
  List<String> _drawnIds = const [];
  Map<MacListColumn, double> _columns = const {};
  double _wheel = 0;

  _Press? _press;

  /// Files that were moving by themselves came to rest just now.
  bool _halted = false;

  /// A menu is open because a finger rests on something.
  bool _heldMenu = false;
  ({String id, Duration time, Offset at})? _click;

  /// Runs after a second, slow click on a name.
  Timer? _slowClick;
  Rect? _box; // in scrolled coordinates
  EntrySelection _boxFrom = EntrySelection.empty;
  Offset _boxPointer = Offset.zero;
  late final _edge = KitEdgeScroll(_scrollBy);

  /// The row a menu is open for although it is not selected.
  String? _ringed;

  KitDropTarget? _drop;

  /// The last one before the pointer left, which is what a drop goes by.
  final _lastDrop = KitLastDrop();
  Offset? _dropAt;

  /// Opens the folder a drag rests on.
  Timer? _hold;

  /// Puts back what that opened, once the drag has gone.
  Timer? _back;
  final _heldOpen = <String>{};
  (Object tab, int step)? _heldFrom;

  /// The name being edited.
  String? _renaming;

  /// What to begin with, when it is not the name there is now.
  String? _typed;

  /// A new one for every rename.
  GlobalKey _editor = GlobalKey();

  /// New names on their way to the remote, by the remote and the old path.
  final _renames = <(String, String), String>{};

  /// Paths that were put here and are to be selected as they come in, and where.
  (_Place, Set<String>)? _added;

  int get _pane => widget.pane;

  /// For everything that asks or transfers: this view goes away with its folder,
  /// tab or split, and the work must not.
  WindowScope get _window => windowOf(context, ref);
  BrowserState get _state => ref.read(paneProvider(_pane));
  BrowserController get _ctrl => ref.read(paneProvider(_pane).notifier);
  MacView? get _view => _place.$4;
  bool get _folds => _view == MacView.list && _state.viewMode.byPath;

  _Place _placeOf(BrowserState s) =>
      (_ctrl.currentTab, s.remote?.fs, s.path, MacView.of(s));

  HardwareKeyboard get _keys => HardwareKeyboard.instance;
  bool get _toggle => _isMac ? _keys.isMetaPressed : _keys.isControlPressed;
  bool get _shift => _keys.isShiftPressed;

  /// A name as it is shown: without its ending where the user has those off.
  LayoutOptions get _options => ref.read(layoutOptionsProvider);
  String _shown(RcloneFile f) => shownName(f, _options);

  @override
  void initState() {
    super.initState();
    _onScreen.add(this);
    _scroll.addListener(_scrolled);
    _node.addListener(_focusChanged);
    _wasOn = _ctrl.place.focused;
    _scroll.start = _ctrl.place.scroll;
    _readRows(_state);
    _landed();
    _wasActive = ref.read(activePaneProvider) == _pane;
    _afterFrame(_takeFocus);
    // Over from the start page in another tab: these rows may be old.
    _afterFrame(() => unawaited(_ctrl.catchUp()));
  }

  @override
  void didUpdateWidget(MacFileArea old) {
    super.didUpdateWidget(old);
    if (old.pane != _pane) _arrive(_state);
  }

  @override
  void dispose() {
    _onScreen.remove(this);
    _slowClick?.cancel();
    _hold?.cancel();
    _back?.cancel();
    _lastDrop.forget();
    _edge.stop();
    _node.dispose();
    _scroll.dispose();
    _across.dispose();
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
    ref.listen(explorerFileAskProvider(_pane), (_, ask) => _asked(ask?.$1));
    ref.listen(folderOutcomeProvider, (_, o) => _outcome(o));
    ref.listen(activePaneProvider, (_, active) {
      if (active == _pane && !_wasActive) _afterFrame(_takeFocus);
      _wasActive = active == _pane;
    });
    ref.watch(layoutOptionsProvider);
    final s = ref.watch(paneProvider(_pane));
    if (s.remote == null || s.activeIsConsole) return const SizedBox.expand();
    final view = MacView.of(s);
    // What a search in the columns finds is a list here. They come back after.
    if (view == null && s.viewMode == ViewMode.columns) {
      return MacColumns(pane: _pane);
    }
    _readRows(s);
    return BigFolderScroll(pane: _pane, child: _whole(s, view));
  }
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

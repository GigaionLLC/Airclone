import 'dart:async';
import 'dart:math' as math;

import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/models/job.dart';
import '../../rclone/models/remote.dart';
import '../../state/browser_controller.dart';
import '../../state/clipboard_controller.dart';
import '../../state/column_view.dart';
import '../../state/display_name.dart';
import '../../state/column_widths.dart';
import '../../state/entry_selection.dart';
import '../../state/explorer_view.dart'
    show ExplorerFileAsk, explorerFileAskProvider;
import '../../state/file_ops.dart';
import '../../state/folder_outcome.dart';
import '../../state/hidden_files.dart' show takenNameText;
import '../../state/layout_options.dart';
import '../../state/list_navigation.dart';
import '../../state/remote_features.dart';
import '../../state/shell_layout.dart';
import '../../state/type_to_find.dart';
import '../browser_transfer_actions.dart';
import '../commands/app_commands.dart';
import '../commands/entry_target.dart';
import '../commands/file_actions.dart';
import '../commands/window_scope.dart';
import '../inspector_panel.dart' show inspectorVisibleProvider;
import '../layout_kit/box_select.dart';
import '../layout_kit/back.dart';
import '../layout_kit/drag.dart';
import '../layout_kit/finger_drag.dart';
import '../layout_kit/menu.dart';
import '../layout_kit/rename_field.dart';
import '../layout_kit/touch.dart';
import '../native_drag.dart';
import '../op_failure.dart';
import '../pane_drag.dart';
import '../paste_action.dart';
import '../touch.dart' show dragsInApp, textEditingHasFocus;
import 'mac_column.dart';
import 'mac_column_grip.dart';
import 'mac_column_strip.dart';
import 'mac_icons.dart';
import 'mac_item.dart';
import 'mac_menu.dart';
import 'mac_menus.dart';
import 'mac_message.dart';
import 'mac_preview.dart';
import 'mac_style.dart';
import 'mac_touch_select.dart';

part 'mac_columns_changes.dart';
part 'mac_columns_pointer.dart';
part 'mac_columns_touch.dart';

/// The columns on screen, by pane, for [macColumnsRenameInPlace].
final _shownProvider = Provider<Set<int>>((_) => {});

/// As `macRenamesInPlace`, for the columns: whether the one entry [s] is about
/// is the selected one, in a column that is there to edit it in.
bool macColumnsRenameInPlace(CommandScope s) =>
    s.ref.read(_shownProvider).contains(s.pane) &&
    !s.state.search.inSubfolders &&
    s.state.tree.selected.length == 1 &&
    s.one != null &&
    s.state.isTreeSelected(s.one!.path);

/// The folders of [pane] side by side, and the preview as the last column while
/// that is switched on: `MacShell` leaves it to this view. It answers
/// `explorerFileAskProvider(pane)` as `MacFileArea` does.
///
/// What is selected, which folder is open and what is listed is up to the pane's
/// [ColumnView]. Kept here is only how it looks: positions, widths, a rename, a
/// drag.
class MacColumns extends ConsumerStatefulWidget {
  const MacColumns({super.key, required this.pane});
  final int pane;

  @override
  ConsumerState<MacColumns> createState() => _MacColumnsState();
}

/// A mouse button, or a finger, that is down.
class _Press {
  _Press({
    required this.pointer,
    required this.at,
    required this.column,
    this.path,
    this.view,
    this.from,
    this.drags = false,
    this.boxFrom,
    this.onUp,
  });

  final int pointer;
  final Offset at;
  final MacColumnState column;
  final String? path;

  /// The columns it is about, for a finger.
  final ColumnView? view;

  /// Where it went down, in scrolled coordinates of [column].
  final Offset? from;
  final bool drags;

  /// Moving draws a selection box, starting from this selection. Null: no box.
  final EntrySelection? boxFrom;

  /// Left for the release, because a drag may follow instead.
  final VoidCallback? onUp;
}

class _MacColumnsState extends ConsumerState<MacColumns> {
  final _node = FocusNode(debugLabel: 'columns');
  final _area = GlobalKey();
  final _columns = <String, GlobalKey<MacColumnState>>{};

  /// Which tab and remote [_columns] are of. Others have folders of the same name.
  (Object, String)? _columnsOf;
  final _typing = TypeToFind();
  late final Set<int> _shown = ref.read(_shownProvider);

  /// The one in front.
  late Object _tab = _ctrl.currentTab;

  /// How far each column was scrolled, and the strip of each tab.
  final _tops = <(Object, String, String), double>{};
  final _lefts = <Object, double>{};

  /// The width of a column while its edge is dragged.
  (int, double)? _sizing;
  double _sizedFrom = 0;

  /// Widths fitted to names, by position. Made once for each column, when its
  /// first rows are there: the next sibling gets the same.
  final _fitted = <int, double>{};
  bool _fits = false;

  _Press? _press;

  /// Columns that were moving by themselves came to rest just now.
  bool _halted = false;

  /// A menu is open because a finger rests on something.
  bool _heldMenu = false;
  ({String path, Duration time, Offset at})? _click;
  Timer? _slow;
  (String, Rect)? _box;
  Offset _boxPointer = Offset.zero;
  late final _edge = KitEdgeScroll(_scrollBy);

  /// The row a menu is open for, when it is not selected.
  String? _ringed;

  String? _renaming;

  KitDropTarget? _drop;

  /// The last one before the pointer left, which is what a drop goes by.
  final _lastDrop = KitLastDrop();
  Offset? _dropAt;
  Timer? _spring;
  String? _springOn;

  /// The columns from before a drag opened others.
  ({ColumnView view, String open, EntrySelection selection, ColumnState after})?
  _beforeSpring;
  Timer? _springBack;

  int get _pane => widget.pane;
  BrowserState get _state => ref.read(paneProvider(_pane));
  BrowserController get _ctrl => ref.read(paneProvider(_pane).notifier);
  ColumnView? get _view => _ctrl.columnView;

  /// For everything that asks or transfers: this view goes away with its tab or
  /// split, and the work must not.
  WindowScope get _window => windowOf(context, ref);

  HardwareKeyboard get _keys => HardwareKeyboard.instance;
  bool get _isMac => defaultTargetPlatform == TargetPlatform.macOS;
  bool get _toggle => _isMac ? _keys.isMetaPressed : _keys.isControlPressed;
  bool get _shift => _keys.isShiftPressed;
  bool get _rightToLeft => Directionality.of(context) == TextDirection.rtl;

  @override
  void initState() {
    super.initState();
    _shown.add(_pane);
    _node.addListener(_focusChanged);
    _afterFrame(_takeFocus);
  }

  @override
  void didUpdateWidget(MacColumns old) {
    super.didUpdateWidget(old);
    if (old.pane == _pane) return;
    _tab = _ctrl.currentTab;
    _shown
      ..remove(old.pane)
      ..add(_pane);
  }

  @override
  void dispose() {
    _shown.remove(_pane);
    _slow?.cancel();
    _spring?.cancel();
    _springBack?.cancel();
    _lastDrop.forget();
    _edge.stop();
    _node.dispose();
    super.dispose();
  }

  void _afterFrame(VoidCallback run) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) run();
    });
  }

  /// `setState` for the parts of this class in other files.
  void _redraw([VoidCallback? change]) => setState(change ?? () {});

  // ── focus ──────────────────────────────────────────────────────────────────

  void _activate() {
    final active = ref.read(activePaneProvider.notifier);
    if (active.state != _pane) active.state = _pane;
  }

  void _focusChanged() {
    if (_node.hasPrimaryFocus) _activate();
  }

  /// Focus for the active pane, unless a text box or a dialog is in use.
  void _takeFocus() {
    if (ref.read(activePaneProvider) != _pane || _renaming != null) return;
    if (textEditingHasFocus()) return;
    if (ModalRoute.of(context)?.isCurrent ?? true) _node.requestFocus();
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
        if (!_state.hasSelection) _view?.move(ListMove.home);
    }
  }

  // ── keyboard ───────────────────────────────────────────────────────────────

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

  /// Moving and picking. Everything else, such as Delete and Enter, goes on to
  /// the commands of the window.
  KeyEventResult _key(FocusNode node, KeyEvent e) {
    if (e is KeyUpEvent || !node.hasPrimaryFocus) return KeyEventResult.ignored;
    final view = _view;
    if (view == null) {
      // Another view is about to be drawn. An arrow would take the keyboard out
      // of the files.
      return _moves.containsKey(e.logicalKey)
          ? KeyEventResult.handled
          : KeyEventResult.ignored;
    }
    return _handleKey(view, e)
        ? KeyEventResult.handled
        : KeyEventResult.ignored;
  }

  bool _handleKey(ColumnView view, KeyEvent e) {
    final key = e.logicalKey;
    // Also Delete and other commands: no name box behind their question.
    _slow?.cancel();
    // The name box is on its way. A Delete or a letter is meant for the name,
    // and must not reach the files.
    if (_renaming != null) {
      if (key == LogicalKeyboardKey.escape) _redraw(() => _renaming = null);
      return true;
    }
    final chord =
        _keys.isAltPressed || _keys.isControlPressed || _keys.isMetaPressed;
    if (_moves[key] case final move? when !chord) {
      _stopWaiting();
      final into = _rightToLeft ? ListMove.left : ListMove.right;
      if (move == into) {
        _ctrl.enterColumn();
      } else {
        view.move(
          move,
          extend: _shift,
          pageRows:
              _columns[view.state.activeFolder]?.currentState?.pageRows ?? 1,
          rightToLeft: _rightToLeft,
        );
      }
      return true;
    }
    if (key == LogicalKeyboardKey.escape && !chord) {
      _stopWaiting();
      if (_box != null) {
        final from = _press?.boxFrom;
        final folder = _box!.$1;
        _endBox();
        _press = null;
        if (from != null) view.selectIn(folder, from);
      } else if (!view.cancelEntering()) {
        _state.hasSelection ? _ctrl.clearSelection() : _ctrl.stepOutOfSearch();
      }
      return true;
    }
    if (key == LogicalKeyboardKey.contextMenu ||
        key == LogicalKeyboardKey.f10 && _shift) {
      _keyMenu(view);
      return true;
    }
    if (chord) {
      _typing.reset();
      return false;
    }
    final folder = view.state.activeFolder;
    final rows = view.state.rowsIn(folder) ?? const <RcloneFile>[];
    final current = view.focusedRow(folder);
    final found = key == LogicalKeyboardKey.backspace && _typing.isActive
        ? _typing.backspace(
            count: rows.length,
            nameAt: (i) => rows[i].name,
            current: current,
          )
        : _typing.type(
            e.character ?? '',
            count: rows.length,
            nameAt: (i) => rows[i].name,
            current: current,
          );
    if (found == null) return false;
    if (found.index case final i?) {
      view.click(view.state.listings[folder]!.paths[i], keyboard: true);
    }
    return true;
  }

  void _keyMenu(ColumnView view) {
    final now = view.state;
    final folder = now.activeFolder;
    final column = _columns[folder]?.currentState;
    final area = column?.area;
    if (area == null) return;
    final row = now.selection.isEmpty ? null : view.focusedRow(folder);
    final at = row == null
        ? const Offset(28, 20)
        : Offset(28, (row + .5) * column!.rowHeight - column.offset);
    final path = row == null ? null : now.listings[folder]!.paths[row];
    unawaited(_openMenu(folder, path, area.localToGlobal(at), row: row));
  }

  /// Whatever the user does ends a wait for a second click.
  void _stopWaiting() {
    _slow?.cancel();
    _slow = null;
    _click = null;
    _typing.reset();
  }

  // ── widths ─────────────────────────────────────────────────────────────────

  double _widthOf(ColumnWidthPref pref, int depth) => _sizing?.$1 == depth
      ? _sizing!.$2
      : pref.byDepth[depth] ??
            (pref.fitNames ? _fitted[depth] : null) ??
            pref.all ??
            MacStyle.of(context).size.columnWidth;

  /// Without its ending where the user has those off.
  String _shownAs(RcloneFile f) =>
      shownName(f, ref.read(layoutOptionsProvider));

  double _limit(double width) => width.clamp(kColumnMinWidth, kColumnMaxWidth);

  /// As wide as the rows on screen need, or null without any.
  double? _fit(Iterable<RcloneFile> rows) {
    if (rows.isEmpty) return null;
    final style = MacStyle.of(context).text(13);
    final widest = rows.fold(
      0.0,
      (most, f) => math.max(most, macTextWidth(context, _shownAs(f), style)),
    );
    // A pixel for the line, and one because widths are rounded.
    return _limit(
      (widest + MacColumnRow.nameStart + MacColumnRow.nameEnd + 2)
          .ceilToDouble(),
    );
  }

  void _fitNew(ColumnState now, bool on) {
    if (on != _fits) _fitted.clear();
    _fits = on;
    _fitted.removeWhere((depth, _) => depth >= now.folders.length);
    if (!on) return;
    for (final (depth, folder) in now.folders.indexed) {
      if (_fitted.containsKey(depth)) continue;
      final width = _fit((now.rowsIn(folder) ?? const []).take(60));
      if (width != null) _fitted[depth] = width;
    }
  }

  void _setWidth(int depth, double width) => unawaited(
    ref
        .read(columnWidthsProvider.notifier)
        .setWidth(_state.remote!.fs, depth, width),
  );

  void _fitColumn(int depth, String folder) {
    final column = _columns[folder]?.currentState;
    final width = _fit(column?.inView ?? const []);
    if (width != null) _setWidth(depth, width);
  }

  void _gripMenu(int depth, String folder, double width, Offset at) {
    final fs = _state.remote!.fs;
    final memory = ref.read(columnWidthsProvider.notifier);
    final fits = memory.of(fs).fitNames;
    final folders = _state.columnPaths;
    unawaited(
      showMacMenuRows(context, [
        KitMenuItem(
          label: 'Fit this column to its names',
          onSelected: () => _fitColumn(depth, folder),
        ),
        KitMenuItem(
          label: 'Fit all columns to their names',
          onSelected: () {
            for (final (i, f) in folders.indexed) {
              _fitColumn(i, f);
            }
          },
        ),
        KitMenuItem(
          label: 'Make all columns this wide',
          onSelected: () => unawaited(memory.setAll(fs, width)),
        ),
        const KitMenuSeparator(),
        KitMenuItem(
          label: 'Always fit new columns to their names',
          mark: CommandMark.check,
          on: fits,
          onSelected: () => unawaited(memory.setFitNames(fs, !fits)),
        ),
      ], at: at),
    );
  }

  // ── drawing ────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    ref.listen(explorerFileAskProvider(_pane), (_, ask) => _asked(ask));
    ref.watch(layoutOptionsProvider);
    ref.listen(folderOutcomeProvider, (_, o) => _outcome(o));
    ref.listen(paneProvider(_pane), _paneChanged);
    ref.listen(activePaneProvider, (was, now) {
      if (now == _pane && was != _pane) _afterFrame(_takeFocus);
    });
    final s = ref.watch(paneProvider(_pane));
    final now = _view?.state;
    if (now == null) return const SizedBox.expand();
    final remote = s.remote!;
    final tab = _ctrl.currentTab;
    final pref =
        ref.watch(columnWidthsProvider)[remote.fs] ?? const ColumnWidthPref();
    _fitNew(now, pref.fitNames);
    if (_columnsOf != (tab, remote.fs)) _columns.clear();
    _columnsOf = (tab, remote.fs);
    _columns.removeWhere((folder, _) => !now.folders.contains(folder));

    final previewOn =
        ref.watch(previewPaneVisibleProvider) &&
        !ref.watch(inspectorVisibleProvider);
    final picked = previewOn && now.selection.length == 1
        ? now.selectedRows
        : const <TreeRow>[];
    final preview = picked.length == 1 && !picked.single.isDir;
    final style = MacStyle.of(context);
    final canMove =
        ref.watch(remoteFeaturesProvider(remote.fs)).valueOrNull?['Move'] ==
        true;

    final strip = LayoutBuilder(
      builder: (context, box) {
        final widths = [
          for (var i = 0; i < now.folders.length; i++) _widthOf(pref, i),
        ];
        final total = widths.fold(0.0, (sum, w) => sum + w);
        return MacColumnStrip(
          key: _stripKeyOf(tab),
          widths: [
            ...widths,
            if (preview) math.max(MacSizes.preview, box.maxWidth - total),
          ],
          last: now.folders.length - 1,
          active: math.max(0, now.folders.indexOf(now.activeFolder)),
          shown: (now.first, now.openFolder, now.activeFolder, now.selection),
          after: previewOn ? MacSizes.preview : 0,
          held: _drop != null || _box != null || _sizing != null,
          start: _lefts[tab],
          onScrolled: (at) => _lefts[tab] = at,
          onInView: (seen) {
            final folders = _view?.state.folders ?? const <String>[];
            _view?.setInView({
              for (final i in seen)
                if (i < folders.length) folders[i],
            });
          },
          children: [
            for (final (i, folder) in now.folders.indexed)
              KeyedSubtree(
                key: ValueKey(i),
                child: _column(s, now, i, folder, widths[i], style),
              ),
            if (preview) MacPreview(key: const ValueKey(-1), pane: _pane),
          ],
        );
      },
    );

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _activate(),
      child: Material(
        color: style.content,
        child: NativePaneDropRegion(
          onDrop: _dropped,
          onOsDrop: () {
            final (to, path) = _uploadTo;
            final w = _window;
            return (
              paths: (paths) => uploadLocal(
                w.context,
                w.ref,
                paths,
                to,
                path,
                destinationPartial:
                    _state.isBigFolderIncomplete && path == _state.path,
              ),
              data: (file) =>
                  uploadDroppedBytes(w.context, w.ref, file, to, path),
            );
          },
          highlightColor: Colors.transparent,
          child: Focus(
            focusNode: _node,
            onKeyEvent: _key,
            // The rows and columns say what they are.
            includeSemantics: false,
            child: KitDropMonitor(
              key: _area,
              remote: remote,
              path: now.openFolder,
              movesItself: canMove,
              folderAt: _folderAt,
              onOver: _dragOver,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Listener(
                    onPointerMove: _move,
                    onPointerUp: _up,
                    onPointerCancel: _cancel,
                    child: KitFilesDraggable(
                      canStart: () => _press?.drags ?? false,
                      start: _startDrag,
                      picture: (files) => KitDragPicture(
                        count: files.count,
                        icon: MacFileIcon(file: files.files.first, size: 44),
                        badge: style.accent,
                        badgeText: Colors.white,
                        badgeRadius: 9,
                      ),
                      child: KitFingerDraggable(
                        enabled: dragsInApp && _fingers,
                        onHold: _fingerHeld,
                        onDrag: _draggedOn,
                        picture: (files) => KitDragPicture(
                          count: files.files.length,
                          icon: MacFileIcon(file: files.files.first, size: 44),
                          badge: style.accent,
                          badgeText: Colors.white,
                          badgeRadius: 9,
                        ),
                        child: NotificationListener<ScrollNotification>(
                          onNotification: _scrollEnded,
                          child: strip,
                        ),
                      ),
                    ),
                  ),
                  if ((_drop, _dropAt) case (final drop?, final at?))
                    CustomSingleChildLayout(
                      delegate: KitNearPointer(at),
                      child: IgnorePointer(
                        child: KitDropLabel(
                          drop,
                          background: style.menu,
                          border: style.menuLine,
                          text: style.name,
                          accent: style.accent,
                          moveIcon: Icons.arrow_forward,
                          copyIcon: Icons.add,
                          radius: MacSizes.columnRadius,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  final _strips = <Object, GlobalKey<MacColumnStripState>>{};

  /// Each tab has a position of its own.
  GlobalKey<MacColumnStripState> _stripKeyOf(Object tab) {
    if (_strips.length > 50) _strips.removeWhere((t, _) => t != tab);
    return _strips[tab] ??= GlobalKey<MacColumnStripState>();
  }

  Widget _column(
    BrowserState s,
    ColumnState now,
    int depth,
    String folder,
    double width,
    MacStyle style,
  ) {
    final place = (_ctrl.currentTab, s.remote!.fs, folder);
    final listing = now.listings[folder];
    final open = now.openIn(folder);
    final name = folder.isEmpty ? s.remote!.name : folder.split('/').last;
    final active = folder == now.activeFolder;
    // Fingers have a handle at the end of the line instead of all of it, which
    // is beside the arrows of the rows.
    final touch = style.size.input == MacInput.touch;
    final grip = touch ? MacSizes.finger : style.size.grip;
    final clip = ref.watch(clipboardControllerProvider);
    return Stack(
      fit: StackFit.expand,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.only(end: 1),
          child: MacColumn(
            // Another folder in the same frame begins at its own place.
            key: _columns[folder] ??= GlobalKey<MacColumnState>(),
            remote: s.remote!,
            folder: folder,
            name: name,
            number: depth + 1,
            listing: listing,
            selected: now.isSelected,
            open: open,
            focused: active ? _view!.focusedRow(folder) : null,
            ringed: _ringed,
            dropOn: _drop?.item,
            takesDrop: _drop?.item == _emptyOf(folder),
            notice: _notice(style, folder, listing),
            message: s.shownIn(folder, listing?.files ?? const []).isNotEmpty
                ? const MacMessage(glyph: Glyph.search, title: 'No names match')
                : MacFolderMessage(pane: _pane, folder: folder),
            start: _tops[place] ?? 0,
            onScrolled: (at) {
              if (_tops.length > 500) _tops.clear();
              _tops[place] = at;
              if (_box != null) _updateBox();
            },
            box: _box?.$1 == folder ? _box!.$2 : null,
            renaming: _renaming,
            editor: (file) => _editor(style, folder, file),
            nameOf: _shownAs,
            isFaded: (file) =>
                clip.cuts(s.remote, folder, file.name) ||
                s.isHidden(folder, file),
            onPress: _down,
            // Where it can also be the start of a drag, that hears of it.
            onHold: dragsInApp && touch ? null : (_, at) => _held(at),
            onOpenRow: () => _view?.showColumn(open!),
            onSelect: (path) {
              if (_fingers) return _tapped(folder, path);
              // What is selected is what the keys are for, on this side too.
              _node.requestFocus();
              _activate();
              _ctrl.clickInColumns(path);
            },
          ),
        ),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: SizedBox(
            width: 1,
            height: double.infinity,
            child: ColoredBox(color: style.line),
          ),
        ),
        PositionedDirectional(
          end: 0,
          top: touch ? null : 0,
          bottom: 0,
          width: grip,
          height: touch ? MacSizes.finger : null,
          child: MacColumnGrip(
            name: name,
            width: width,
            onStart: () => _redraw(() {
              _sizedFrom = width;
              _sizing = (depth, width);
            }),
            onDrag: (by) =>
                _redraw(() => _sizing = (depth, _limit(_sizedFrom + by))),
            onEnd: () {
              final sized = _sizing;
              if (sized == null) return;
              _setWidth(sized.$1, sized.$2);
              _redraw(() => _sizing = null);
            },
            onStep: (by) => _setWidth(depth, width + by),
            onFit: () => _fitColumn(depth, folder),
            onMenu: (at) => _gripMenu(depth, folder, width, at),
          ),
        ),
      ],
    );
  }

  /// What the rows below it do not tell.
  Widget? _notice(MacStyle style, String folder, ColumnListing? listing) {
    if (listing == null || listing.files == null) return null;
    final hidden = listing.hiddenNames;
    final String text;
    if (listing.isStale) {
      text = 'Could not refresh. This may be out of date.';
    } else if (hidden > 0 && listing.files!.isNotEmpty) {
      text = hidden == 1
          ? '1 name could not be decrypted.'
          : '$hidden names could not be decrypted.';
    } else {
      return null;
    }
    return Semantics(
      liveRegion: true,
      container: true,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: MacSizes.columnInset,
          vertical: 4,
        ),
        decoration: BoxDecoration(
          color: style.app.warningBg,
          border: Border(bottom: BorderSide(color: style.line)),
        ),
        child: Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(text, style: style.text(11, color: style.app.text)),
            if (listing.isStale)
              InkWell(
                onTap: () => _view?.retry(folder),
                child: Text(
                  'Try again',
                  style: style.text(
                    11,
                    color: style.app.text,
                    weight: FontWeight.w600,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

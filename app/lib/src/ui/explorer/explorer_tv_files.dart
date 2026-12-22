import 'dart:async';
import 'dart:math';

import 'package:airclone_rc/airclone_rc.dart' show RcloneFile;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/models/remote.dart';
import '../../state/browser_controller.dart';
import '../../state/clipboard_controller.dart';
import '../../state/cloud_placeholder.dart';
import '../../state/engine_controller.dart';
import '../../state/explorer_view.dart';
import '../../state/pane_layout.dart';
import '../../state/reconnect.dart';
import '../../state/thumbnail_prefs.dart';
import '../../state/window_tabs.dart';
import '../add_remote_dialog.dart';
import '../browser_pane.dart' show buildThumbRequest;
import '../commands/app_commands.dart';
import '../commands/entry_target.dart';
import '../commands/file_actions.dart';
import '../commands/side_panes.dart';
import '../commands/window_scope.dart';
import '../folder_thumbnail.dart';
import '../format.dart';
import '../listing_notices.dart';
import '../pane_drag.dart' show joinPath;
import '../pane_search_box.dart';
import '../theme/tokens.dart';
import '../thumbnail_image.dart';
import '../touch.dart' show textEditingHasFocus;
import 'explorer_file_area.dart' show ExplorerFileArea;
import 'explorer_file_area_details.dart' show explorerDate;
import 'explorer_file_area_failed.dart' show explorerFailureReason;
import 'explorer_icons.dart';
import 'explorer_style.dart';
import 'explorer_tv_commands.dart';
import 'explorer_tv_home.dart' show ExplorerTvHint;
import 'explorer_tv_menu.dart';
import 'explorer_tv_parts.dart';

/// A row, whether of the folder or of a search in its subfolders.
typedef _Row = ({String id, RcloneFile file, SearchHit? hit});

/// The files of a pane on a television, as rows or as pictures.
///
/// Every file is something the focus can be on, unlike in the area made for a
/// mouse and a keyboard, and what has the focus is not selected: OK opens it.
/// Only after "Select" in its menu does OK add to and take from the selection,
/// until Back ends that.
class ExplorerTvFiles extends ConsumerStatefulWidget {
  const ExplorerTvFiles({super.key, required this.pane});
  final int pane;

  @override
  ConsumerState<ExplorerTvFiles> createState() => _ExplorerTvFilesState();
}

class _ExplorerTvFilesState extends ConsumerState<ExplorerTvFiles> {
  final _nodes = <String, FocusNode>{};
  final _message = FocusNode(debugLabel: 'tv message');
  final _scroll = ScrollController();

  List<_Row> _rows = const [];
  Map<String, int> _at = const {};
  int _columns = 1;
  double _extent = 60;

  late (Object, String?, String) _place;

  /// The focus still has to be put on a row, once there are rows.
  bool _landing = true;

  /// The row it goes to; else the first.
  String? _want;

  /// On the way to it, which takes a frame when it has to be scrolled to.
  bool _going = false;
  String? _focused;

  Timer? _quiet;
  bool _slow = false;

  /// While one item is selected only to show its details: what was selected
  /// before, to go back to.
  Set<String>? _before;
  bool get _looking => _before != null;

  int get _pane => widget.pane;
  BrowserState get _state => ref.read(paneProvider(_pane));
  BrowserController get _ctrl => ref.read(paneProvider(_pane).notifier);
  ExplorerViews get _views => ref.read(explorerViewProvider.notifier);

  /// For what asks or transfers: this page goes away with its folder.
  WindowScope get _window => windowOf(context, ref);

  (Object, String?, String) _placeOf(BrowserState s) =>
      (_ctrl.currentTab, s.remote?.fs, s.path);

  @override
  void initState() {
    super.initState();
    _place = _placeOf(_state);
    _want = _ctrl.place.focused;
    _watchLoading(_state);
    _fit();
  }

  @override
  void dispose() {
    _quiet?.cancel();
    for (final n in _nodes.values) {
      n.dispose();
    }
    _message.dispose();
    _scroll.dispose();
    super.dispose();
  }

  /// The view remembered for the remote. The tree has a selection of its own
  /// kind and the gallery leaves files out; neither has a place here.
  void _fit() => scheduleMicrotask(() {
    if (!mounted) return;
    _views.fit(_pane);
    final view = _views.viewOf(_state);
    if (view.isFlat || _state.remote == null) return;
    _views.choose(
      _pane,
      view == ExplorerView.gallery ? ExplorerView.large : ExplorerView.details,
    );
  });

  // ---- Following the pane ----

  void _changed(BrowserState? was, BrowserState now) {
    final to = _placeOf(now);
    _views.follow(_pane, was, now, sameTab: _place.$1 == to.$1);
    if (_place != to) {
      final from = _place;
      _place = to;
      final below = now.path.isEmpty ? '' : '${now.path}/';
      _want =
          from.$1 == to.$1 &&
              from.$2 == to.$2 &&
              from.$3 != to.$3 &&
              from.$3.startsWith(below)
          // Out of a folder: back on it.
          ? from.$3.substring(below.length).split('/').first
          : _ctrl.place.focused;
      _landing = true;
      _focused = null;
      _slow = false;
      _quiet?.cancel();
      _quiet = null;
      if (_scroll.hasClients) _scroll.jumpTo(0);
      _fit();
    } else if (was?.search.open != now.search.open &&
        (_nodes[_focused]?.hasPrimaryFocus ?? false)) {
      // The box takes room from the rows, or gives it back.
      _want = _focused;
      _landing = true;
    }
    _watchLoading(now);
  }

  void _watchLoading(BrowserState now) {
    if (!now.loading) {
      _quiet?.cancel();
      _quiet = null;
      _slow = false;
    } else if (!_slow) {
      _quiet ??= Timer(ExplorerFileArea.quiet, () {
        if (mounted) setState(() => _slow = true);
      });
    }
  }

  void _readRows(BrowserState s) {
    final before = _rows;
    final rows = <_Row>[
      if (s.search.inSubfolders)
        for (final h in s.search.hits) (id: h.absPath, file: h.entry, hit: h)
      else
        for (final f in _dotLast(
          explorerOrder(
            s.visibleEntries,
            key: s.sortKey,
            ascending: s.ascending,
            byType: _views.byTypeIn(s),
          ),
        ))
          (id: f.name, file: f, hit: null),
    ];
    final at = <String, int>{};
    _rows = [
      for (final (i, r) in rows.indexed)
        () {
          var id = r.id;
          // Some remotes have several entries with one name. No name holds this
          // character.
          for (var n = 2; at.containsKey(id); n++) {
            id = '${r.id}\u0000$n';
          }
          at[id] = i;
          return (id: id, file: r.file, hit: r.hit);
        }(),
    ];
    _at = at;

    // Other rows around the one with the focus can move it out of what is
    // built, and then it would lose the focus.
    if (_focused case final id?
        when at.containsKey(id) &&
            before.indexWhere((r) => r.id == id) != at[id] &&
            FocusScope.of(context, createDependency: false).focusedChild ==
                _nodes[id]) {
      _want = id;
      _landing = true;
    }
    final gone = [
      for (final id in _nodes.keys)
        if (!at.containsKey(id)) id,
    ];
    if (gone.isEmpty) return;
    if (_focused case final id? when gone.contains(id)) {
      // Deleted, moved or filtered away. Its neighbor takes over, unless the
      // focus had gone somewhere else, such as the search box.
      _focused = null;
      if (FocusScope.of(context, createDependency: false).focusedChild ==
              _nodes[id] &&
          _rows.isNotEmpty) {
        final was = before.indexWhere((r) => r.id == id);
        _want = _rows[was.clamp(0, _rows.length - 1)].id;
        _landing = true;
      }
    }
    final nodes = [for (final id in gone) _nodes.remove(id)!];
    // Their rows still hold them until this frame is done.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      for (final n in nodes) {
        n.dispose();
      }
    });
  }

  /// What the system keeps for itself, such as ".thumbnails", after the rest:
  /// OK opens the first row, and that should be a film.
  static List<RcloneFile> _dotLast(List<RcloneFile> files) => [
    for (final last in [false, true])
      for (final f in files)
        if (f.name.startsWith('.') == last) f,
  ];

  // ---- Focus ----

  void _check(bool lost) {
    final scope = FocusScope.of(context, createDependency: false);
    final here = scope.hasFocus || ExplorerTvFresh.of(context);
    if (_going || !lost && !(_landing && here)) return;
    if (textEditingHasFocus()) return;
    if (_rows.isNotEmpty) {
      final last = _at.containsKey(_focused) ? _focused : null;
      return _goTo(_at[_want] ?? _at[last] ?? 0);
    }
    if (!(_message.context?.mounted ?? false)) return;
    // While the folder loads, its first row is still to come.
    _landing = _state.loading;
    if (!_message.hasFocus) _message.requestFocus();
  }

  /// Puts the focus on a row, which may first have to be scrolled to: rows that
  /// are far away do not exist.
  void _goTo(int index, [int tries = 3]) {
    final i = index.clamp(0, _rows.length - 1);
    final node = _node(_rows[i].id);
    // A row that is gone still has its old context.
    if (node.context?.mounted ?? false) {
      _landing = _going = false;
      if (node.hasPrimaryFocus) {
        _want = null;
        // The rows around it changed, and it did not have to move for that.
        return explorerTvReveal(node.context!);
      }
      // Until it has the focus, which is after this frame, it stays wanted.
      _want = _rows[i].id;
      // The arrows remember the way they came, and the next one would first go
      // back to where that began: often this very row.
      if (node.context case final at? when node.enclosingScope != null) {
        FocusTraversalGroup.maybeOf(
          at,
        )?.invalidateScopeData(node.enclosingScope!);
      }
      return node.requestFocus();
    }
    _going = tries > 0 && _scroll.hasClients;
    if (!_going) return;
    final p = _scroll.position;
    p.jumpTo(
      (i ~/ _columns * _extent - (p.viewportDimension - _extent) / 2).clamp(
        0,
        max(0, _rowCount * _extent - p.viewportDimension),
      ),
    );
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        _going = false;
        if (mounted && _rows.isNotEmpty) _goTo(i, tries - 1);
      })
      ..scheduleFrame();
  }

  int get _rowCount => (_rows.length + _columns - 1) ~/ _columns;

  FocusNode _node(String id) => _nodes.putIfAbsent(
    id,
    () => FocusNode(debugLabel: 'file ${id.split('\u0000').first}'),
  );

  static final _pages = {
    LogicalKeyboardKey.pageDown: 1,
    LogicalKeyboardKey.channelDown: 1,
    LogicalKeyboardKey.pageUp: -1,
    LogicalKeyboardKey.channelUp: -1,
  };

  KeyEventResult _key(KeyEvent e) {
    if (e is KeyUpEvent || textEditingHasFocus()) return KeyEventResult.ignored;
    final at = _at[_focused];
    if (_pages[e.logicalKey] case final by?
        when at != null && _scroll.hasClients) {
      final lines = max(1, _scroll.position.viewportDimension ~/ _extent - 1);
      _goTo(at + by * lines * _columns);
      return KeyEventResult.handled;
    }
    // Someone who walks on while a folder loads stays where they went.
    _landing = false;
    _want = null;
    return KeyEventResult.ignored;
  }

  // ---- What the rows do ----

  EntryLoc _locOf(_Row r) => r.hit != null
      ? searchHitLoc(ref, _pane, r.hit!)
      : EntryLoc(
          parentPath: _state.path,
          file: r.file,
          siblings: _state.entries,
          visibleSiblings: [for (final x in _rows) x.file],
        );

  bool get _selecting =>
      _state.hasSelection && !_looking && !_state.search.inSubfolders;

  void _open(_Row r) {
    if (_selecting) return _ctrl.toggleSelect(r.file.name);
    _play(r);
  }

  void _play(_Row r) {
    if (r.file.isDir) {
      final hit = r.hit;
      hit == null ? _ctrl.enterDir(r.file) : _ctrl.navigateTo(hit.absPath);
      return;
    }
    final w = _window;
    unawaited(
      previewEntry(w.context, _state, _locOf(r), ref: w.ref, index: _pane),
    );
  }

  void _menu(_Row? r) => showExplorerTvItemMenu(
    context,
    ref,
    pane: _pane,
    clicked: r == null ? null : _locOf(r),
    onDetails: () => _details(r),
    onSelect: r == null || r.hit != null
        ? null
        : () => _ctrl.toggleSelect(r.file.name),
    onSearch: _search,
  );

  void _details(_Row? r) {
    if (r != null) {
      if (r.hit case final hit?) {
        _ctrl.selectSearchHit(hit.absPath);
      } else if (!_state.isSelected(r.file.name)) {
        _before ??= _state.selected;
        _ctrl.selectOnly(r.file.name);
      }
    }
    ref.read(sidePanesProvider.notifier).show(SidePane.details, true);
  }

  void _folderMenu() => showExplorerTvMenu(
    context,
    title: _nameOf(_state),
    rows: explorerTvFolderRows(context, ref, onSearch: _search),
  );

  void _search() => _ctrl.openSearchBox();

  void _asked((ExplorerFileAsk, int)? ask) {
    if (ask == null) return;
    if (ask.$1 == ExplorerFileAsk.rename) {
      final w = _window;
      renameSelection(w.context, w.ref, _pane);
    } else {
      _landing = true;
      FocusScope.of(context, createDependency: false).requestFocus();
    }
  }

  static String _nameOf(BrowserState s) =>
      s.path.isEmpty ? s.remote?.name ?? '' : s.path.split('/').last;

  // ---- Building ----

  @override
  Widget build(BuildContext context) {
    ref.listen(paneProvider(_pane), _changed);
    ref.listen(explorerFileAskProvider(_pane), (_, ask) => _asked(ask));
    ref.listen(sidePanesProvider.select((p) => p.open), (was, _) {
      if (was != SidePane.details) return;
      if (_before case final before?) {
        _before = null;
        final place = _place;
        scheduleMicrotask(() {
          if (!mounted || _place != place) return;
          before.isEmpty ? _ctrl.clearSelection() : _ctrl.setSelection(before);
        });
      }
    });
    ref.watch(explorerViewProvider);
    final s = ref.watch(paneProvider(_pane));
    if (s.remote == null) return const SizedBox.expand();
    _readRows(s);
    final style = ExplorerStyle.of(context);
    final searching =
        s.search.open || s.filter.isNotEmpty || s.search.inSubfolders;
    return ExplorerTvKeeper(
      onCheck: _check,
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: (_, e) => _key(e),
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              searching
                  ? Padding(
                      padding: const EdgeInsets.only(bottom: Space.x2),
                      child: PaneSearchBox(index: _pane, touch: true),
                    )
                  : _header(s),
              if (searching) SearchStrip(index: _pane, state: s),
              if (!s.search.inSubfolders) ...[
                if (s.hiddenUndecryptable > 0 && s.visibleEntries.isNotEmpty)
                  hiddenNamesBanner(style.c, s.hiddenUndecryptable),
                if (s.isStale) staleListingBar(context, ref, _pane, s),
              ],
              Expanded(child: _rows.isEmpty ? _nothing(s) : _list(s)),
              if (s.filter.trim().isNotEmpty && !s.search.inSubfolders)
                SearchSubfoldersRow(
                  query: s.filter,
                  onTap: () => _ctrl.setSearchScope(SearchScope.subfolders),
                ),
              ExplorerTvHint(
                text: _selecting
                    ? 'OK selects. Hold OK or press Menu for what to do.'
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(BrowserState s) {
    if (_selecting) {
      return ExplorerTvHeader(
        title: '${s.selectionCount} selected',
        detail: _nameOf(s),
        buttons: [
          ExplorerTvButton(
            icon: FluentIcons.more_horizontal_24_regular,
            label: 'Actions',
            onPressed: () => _menu(null),
          ),
          ExplorerTvButton(
            icon: FluentIcons.dismiss_24_regular,
            label: 'Clear',
            onPressed: _ctrl.clearSelection,
          ),
        ],
      );
    }
    final clip = ref.watch(clipboardControllerProvider);
    final tabs = ref.watch(windowTabsProvider);
    final split = !ref.watch(singlePaneProvider);
    final path = s.path.isEmpty
        ? (s.remote!.isLocal
              ? s.remote!.fs
              : explorerServiceName(s.remote!.type))
        : [s.remote!.name, ...s.segments].join('  \u203A  ');
    final count = tabs.tabs.length;
    return ExplorerTvHeader(
      title: _nameOf(s),
      detail: count < 2
          ? path
          : 'Tab ${tabs.current + 1} of $count  \u2022  $path',
      buttons: [
        if (split)
          ExplorerTvButton(
            icon: FluentIcons.arrow_swap_24_regular,
            label: 'Other side',
            onPressed: () =>
                ref.read(activePaneProvider.notifier).state = 1 - _pane,
          ),
        ExplorerTvButton(
          icon: FluentIcons.search_24_regular,
          label: 'Search',
          onPressed: _search,
        ),
        // Not first, which is where Up from the files leads, and not in the
        // folder they are from: there it would only make second copies. The
        // menu has it everywhere.
        if (clip.isNotEmpty &&
            (clip.remote?.fs != s.remote!.fs || clip.parentPath != s.path))
          ExplorerTvButton(
            icon: FluentIcons.clipboard_paste_24_regular,
            label: 'Paste',
            onPressed: () => AppCommands.paste.call(CommandScope(context, ref)),
          ),
        ExplorerTvButton(
          icon: FluentIcons.more_horizontal_24_regular,
          label: 'More',
          onPressed: _folderMenu,
        ),
      ],
    );
  }

  /// Where the first row would be, so the ring stays in place while a folder
  /// opens.
  Widget _nothing(BrowserState s) {
    final style = ExplorerStyle.of(context);
    final results = s.search.inSubfolders;
    if (!results && s.error != null && !s.isStale && !s.loading) {
      return _failed(style, s, s.error!);
    }
    final filtered = s.filter.trim().isNotEmpty;
    final wait = results
        ? s.search.status == SearchScanStatus.scanning
        : s.loading;
    final empty = !results && !filtered && !wait;
    // "Empty" would be false over a crypt remote with the wrong key.
    final hidden = empty && s.hiddenUndecryptable > 0;
    final text = wait
        ? (_slow && !results ? 'Loading\u2026' : '')
        : results && !filtered
        ? 'Type what to look for'
        : filtered
        ? 'No matches'
        : hidden
        ? 'Nothing here can be read'
        : 'This folder is empty. OK shows what you can do.';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.all(3),
          child: SizedBox(
            height: explorerTvHeight(context, 56),
            child: ExplorerTvItem(
              label: wait ? 'Loading' : text,
              focusNode: _message,
              onOpen: wait || !empty ? () {} : _folderMenu,
              onMenu: _folderMenu,
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: ExplorerTvText.of(style, 16, muted: true),
              ),
            ),
          ),
        ),
        if (hidden)
          Expanded(
            child: SingleChildScrollView(
              child: hiddenNamesMessage(style.c, s.hiddenUndecryptable),
            ),
          ),
      ],
    );
  }

  /// Why the folder cannot be shown. [ExplorerFolderFailed] says the same in
  /// letters for a desk, with a button in the very color of the ring.
  Widget _failed(ExplorerStyle style, BrowserState s, String error) {
    final remote = s.remote!;
    final usesSignIn = ref.watch(remoteUsesSignInProvider(remote.type));
    return Center(
      child: SingleChildScrollView(
        child: Column(
          children: [
            Icon(
              FluentIcons.cloud_dismiss_48_regular,
              size: 48,
              color: style.c.textMuted,
            ),
            const SizedBox(height: Space.x3),
            Text(
              'Cannot show ${_nameOf(s)}',
              textAlign: TextAlign.center,
              style: ExplorerTvText.of(style, 18, strong: true),
            ),
            const SizedBox(height: Space.x2),
            Text(
              explorerFailureReason(
                error,
                remote: remote.name,
                isLocal: remote.isLocal,
                atTop: s.path.isEmpty,
                usesSignIn: usesSignIn,
              ),
              textAlign: TextAlign.center,
              style: ExplorerTvText.of(style, 16, muted: true),
            ),
            const SizedBox(height: Space.x4),
            Wrap(
              alignment: WrapAlignment.center,
              children: [
                ExplorerTvButton(
                  icon: FluentIcons.arrow_clockwise_24_regular,
                  label: 'Try again',
                  focusNode: _message,
                  onPressed: _ctrl.refresh,
                ),
                if (usesSignIn && looksLikeExpiredSignIn(error))
                  ExplorerTvButton(
                    icon: FluentIcons.person_key_20_regular,
                    label: 'Sign in again',
                    onPressed: () => _signIn(remote),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _signIn(Remote remote) async {
    final w = _window;
    final ctrl = _ctrl;
    final tab = ctrl.currentTab;
    await showReconnectRemoteDialog(w.context, remote);
    // Signed in or not, only a new listing can say so.
    await ctrl.refresh(tab: tab);
  }

  Widget _list(BrowserState s) {
    final pictures =
        explorerTvPictures(_views.viewOf(s)) && !s.search.inSubfolders;
    return LayoutBuilder(
      builder: (context, box) {
        _columns = pictures ? max(2, box.maxWidth ~/ 146) : 1;
        _extent = pictures
            ? explorerTvHeight(context, 150, lines: 2)
            : explorerTvHeight(
                context,
                s.search.inSubfolders ? 66 : 58,
                lines: s.search.inSubfolders ? 2 : 1,
              );
        return GridView.builder(
          controller: _scroll,
          padding: const EdgeInsets.only(bottom: Space.x1),
          // So that Down finds the next one while the last one still moves.
          scrollCacheExtent: ScrollCacheExtent.pixels(3 * _extent),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: _columns,
            mainAxisExtent: _extent,
          ),
          itemCount: _rows.length,
          itemBuilder: (_, i) => _item(s, _rows[i], pictures: pictures),
        );
      },
    );
  }

  Widget _item(BrowserState s, _Row r, {required bool pictures}) {
    final style = ExplorerStyle.of(context);
    final f = r.file;
    final picked = r.hit == null && s.isSelected(f.name) && !_looking;
    final size = f.isDir || f.size < 0 ? '' : humanSize(f.size);
    final date = explorerDate(context, f.modTime);
    final muted = ExplorerTvText.of(style, ExplorerTvText.small, muted: true);
    final check = Icon(
      picked
          ? FluentIcons.checkbox_checked_24_filled
          : FluentIcons.checkbox_unchecked_24_regular,
      size: 24,
      color: picked ? style.c.primary : style.c.textMuted,
    );
    final name = Text(
      f.name,
      maxLines: pictures ? 2 : 1,
      overflow: TextOverflow.ellipsis,
      textAlign: pictures ? TextAlign.center : TextAlign.start,
      style: ExplorerTvText.of(
        style,
        pictures ? 15 : ExplorerTvText.name,
      ).copyWith(height: 1.25),
    );
    return Padding(
      key: ValueKey(r.id),
      padding: const EdgeInsets.all(3),
      child: ExplorerTvItem(
        label: [
          f.name,
          if (f.isDir) 'folder' else ?(size.isEmpty ? null : size),
        ].join(', '),
        focusNode: _node(r.id),
        selected: picked,
        onOpen: () => _open(r),
        onMenu: () => _menu(r),
        menuOnRight: !pictures,
        onPlay: () => _play(r),
        onFocus: () {
          _focused = r.id;
          if (_want == r.id) _want = null;
          _ctrl.rememberPlace(_ctrl.place.visit, focused: r.id);
        },
        padding: pictures
            ? const EdgeInsets.all(Space.x2)
            : const EdgeInsets.symmetric(horizontal: Space.x3),
        child: pictures
            ? Column(
                children: [
                  Expanded(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        LayoutBuilder(
                          builder: (_, box) => Center(
                            child: _art(s, f, min(box.maxWidth, box.maxHeight)),
                          ),
                        ),
                        if (_selecting)
                          Align(alignment: Alignment.topLeft, child: check),
                      ],
                    ),
                  ),
                  const SizedBox(height: Space.x1),
                  name,
                ],
              )
            : Row(
                children: [
                  if (_selecting) ...[check, const SizedBox(width: Space.x3)],
                  ExplorerFileIcon(file: f, size: 32),
                  const SizedBox(width: Space.x3),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        name,
                        if (r.hit case final hit?)
                          Text(
                            hit.relParent.isEmpty
                                ? 'In this folder'
                                : hit.relParent,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: muted,
                          ),
                      ],
                    ),
                  ),
                  // Large text needs the room for the names.
                  if (MediaQuery.textScalerOf(context).scale(10) <= 13) ...[
                    if (date.isNotEmpty && r.hit == null)
                      Padding(
                        padding: const EdgeInsets.only(left: Space.x4),
                        child: Text(date, maxLines: 1, style: muted),
                      ),
                    SizedBox(
                      width: 84,
                      child: Text(
                        size,
                        maxLines: 1,
                        textAlign: TextAlign.right,
                        style: muted,
                      ),
                    ),
                  ],
                ],
              ),
      ),
    );
  }

  /// The thumbnail where there can be one, or else the icon.
  Widget _art(BrowserState s, RcloneFile f, double side) {
    final size = side.floorToDouble();
    final remote = s.remote!;
    final icon = Center(
      child: ExplorerFileIcon(file: f, size: min(size, 72)),
    );
    Widget art = icon;
    if (size >= 48 &&
        thumbnailsOn(remote, ref.watch(thumbnailsDisabledProvider))) {
      final request = buildThumbRequest(
        s,
        ref.read(engineControllerProvider).client,
        f,
        hydrationAllowed: ref.watch(thumbnailOptInProvider),
      );
      if (request != null) {
        art = ClipRRect(
          borderRadius: BorderRadius.circular(Radii.sm),
          child: ThumbnailImage(request: request, placeholder: icon),
        );
      } else if (f.isDir &&
          !wouldHydrateOnRead(remote, joinPath(s.path, f.name), entry: f)) {
        art = FolderThumbnail(
          remote: remote,
          parentPath: s.path,
          folder: f,
          placeholder: icon,
        );
      }
    }
    return SizedBox.square(dimension: size, child: art);
  }
}

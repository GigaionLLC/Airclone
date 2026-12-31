import 'dart:async';
import 'dart:math';

import 'package:airclone_rc/airclone_rc.dart' show RcloneFile;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/display_name.dart';
import '../../rclone/models/remote.dart';
import '../../state/browser_controller.dart';
import '../../state/clipboard_controller.dart';
import '../../state/explorer_view.dart'
    show ExplorerFileAsk, explorerFileAskProvider;
import '../../state/hidden_files.dart' show emptyFolderText;
import '../../state/layout_options.dart';
import '../../state/reconnect.dart';
import '../../state/sign_in_failure.dart';
import '../../state/window_tabs.dart';
import '../add_remote_dialog.dart';
import '../commands/app_commands.dart';
import '../commands/entry_target.dart';
import '../commands/file_actions.dart';
import '../commands/side_panes.dart';
import '../commands/window_scope.dart';
import '../format.dart';
import '../folder_size_cell.dart';
import '../pane_drag.dart' show joinPath;
import 'folder_failed.dart' show folderFailureReason, kEditRemote;
import 'service_name.dart';
import '../big_folder_notice.dart';
import '../big_folder_scroll.dart';
import '../listing_notices.dart';
import '../engine_gate.dart' show StorageAccessHint;
import '../pane_search_box.dart';
import '../theme/tokens.dart';
import '../touch.dart' show textEditingHasFocus;
import 'kit_tv_look.dart';
import 'kit_tv_home.dart' show KitTvHint;
import 'kit_tv_menus.dart';
import 'kit_tv_parts.dart';
import 'kit_tv_split.dart';
import 'kit_tv_views.dart';

/// A row, whether of the folder or of a search in its subfolders.
typedef _Row = ({String id, RcloneFile file, SearchHit? hit});

/// The files of a pane on a television, as rows or as pictures.
///
/// Every file is something the focus can be on, unlike in the area made for a
/// mouse and a keyboard, and what has the focus is not selected: OK opens it.
/// Only after "Select" in its menu does OK add to and take from the selection,
/// until Back ends that.
class KitTvFiles extends ConsumerStatefulWidget {
  const KitTvFiles({super.key, required this.pane});
  final int pane;

  @override
  ConsumerState<KitTvFiles> createState() => _KitTvFilesState();
}

class _KitTvFilesState extends ConsumerState<KitTvFiles> {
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

  /// A folder that opens faster than this says nothing about loading.
  static const _quietFor = Duration(milliseconds: 300);
  Timer? _quiet;
  bool _slow = false;

  /// While one item is selected only to show its details: what was selected
  /// before, to go back to.
  Set<String>? _before;
  bool get _looking => _before != null;

  int get _pane => widget.pane;
  BrowserState get _state => ref.read(paneProvider(_pane));
  BrowserController get _ctrl => ref.read(paneProvider(_pane).notifier);
  KitTvStyle get _tv => KitTvTheme.read(context);
  KitTvViews get _views => _tv.views;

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
    _views.fit(ref, _pane);
  });

  // ---- Following the pane ----

  void _changed(BrowserState? was, BrowserState now) {
    final to = _placeOf(now);
    _views.follow(ref, _pane, was, now, sameTab: _place.$1 == to.$1);
    if (_place != to) {
      final from = _place;
      _place = to;
      // What was selected in there is not here.
      _before = null;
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
      _quiet ??= Timer(_quietFor, () {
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
        for (final f in _dotLast(_views.order(ref, s)))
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
    final here = scope.hasFocus || KitTvFresh.of(context);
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
        return kitTvReveal(node.context!);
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

  void _menu(_Row? r) => showKitTvItemMenu(
    context,
    ref,
    pane: _pane,
    clicked: r == null ? null : _locOf(r),
    onOpen: r == null ? null : () => _play(r),
    onDetails: () => _details(r),
    onSelect: r == null || r.hit != null
        ? null
        : () => _ctrl.toggleSelect(r.file.name),
    onSearch: _search,
  );

  void _details(_Row? r) {
    if (r != null) {
      if (r.hit case final hit?) {
        _ctrl.selectHit(hit);
      } else if (!_state.isSelected(r.file.name)) {
        _before ??= _state.selected;
        _ctrl.selectOnly(r.file.name);
      }
    }
    ref.read(sidePanesProvider.notifier).show(SidePane.details, true);
  }

  void _folderMenu() => showKitTvFolderMenu(
    context,
    ref,
    title: displayName(_nameOf(_state)),
    onSearch: _search,
  );

  void _search() => _ctrl.openSearchBox();

  void _asked((ExplorerFileAsk, int)? ask) {
    if (ask == null) return;
    if (ask.$1 == ExplorerFileAsk.rename) {
      final w = _window;
      renameSelection(
        w.context,
        w.ref,
        _pane,
        endOf: (f) => hiddenEnd(f, ref.read(layoutOptionsProvider)),
      );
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
      // A result was picked for the details only. Nothing shows that, so a key
      // of a keyboard must not be about it.
      if (_state.search.inSubfolders) {
        scheduleMicrotask(() {
          if (mounted && _state.search.inSubfolders) {
            _ctrl.selectSearchHit(null);
          }
        });
      }
      if (_before case final before?) {
        _before = null;
        final place = _place;
        scheduleMicrotask(() {
          if (!mounted || _place != place) return;
          before.isEmpty ? _ctrl.clearSelection() : _ctrl.setSelection(before);
        });
      }
    });
    _views.watch(ref);
    final s = ref.watch(paneProvider(_pane));
    if (s.remote == null) return const SizedBox.expand();
    _readRows(s);
    final searching =
        s.search.open || s.filter.isNotEmpty || s.search.inSubfolders;
    return KitTvKeeper(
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
              StorageAccessHint(pane: _pane),
              if (!s.search.inSubfolders) ...[
                if (s.hiddenUndecryptable > 0 && s.visibleEntries.isNotEmpty)
                  hiddenNamesBanner(
                    AircloneTheme.of(context),
                    s.hiddenUndecryptable,
                  ),
                ?quickConnectBar(context, ref, s.remote),
                if (s.isStale) staleListingBar(context, ref, _pane, s),
                if (!s.search.inSubfolders) BigFolderNotice(pane: _pane),
              ],
              Expanded(
                child: BigFolderScroll(
                  pane: _pane,
                  child: _rows.isEmpty ? _nothing(s) : _list(s),
                ),
              ),
              if (s.filter.trim().isNotEmpty && !s.search.inSubfolders)
                SearchSubfoldersRow(
                  query: s.filter,
                  onTap: () => _ctrl.setSearchScope(SearchScope.subfolders),
                ),
              KitTvHint(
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
    final words = _tv.words;
    if (_selecting) {
      return KitTvHeader(
        title: '${s.selectionCount} selected',
        detail: _nameOf(s),
        // Each has a key: the ring must not stay in the place of one that is gone,
        // where a second OK would press whatever is there now.
        buttons: [
          KitTvButton(
            key: const ValueKey('actions'),
            icon: KitTvIcon.more,
            label: words.actions,
            onPressed: () => _menu(null),
          ),
          KitTvButton(
            key: const ValueKey('clear'),
            icon: KitTvIcon.clear,
            label: words.clear,
            onPressed: _ctrl.clearSelection,
          ),
        ],
      );
    }
    final clip = ref.watch(clipboardControllerProvider);
    final tabs = ref.watch(windowTabsProvider);
    final side = kitTvSide(ref, _pane);
    final leftOut = s.leftOutIn(s.path);
    final path = [
      s.path.isEmpty
          ? (s.remote!.isLocal ? s.remote!.fs : serviceName(s.remote!.type))
          : [s.remote!.name, ...s.segments].map(displayName).join('  \u203A  '),
      if (leftOut > 0) '$leftOut hidden',
    ].join('  \u2022  ');
    final count = tabs.tabs.length;
    return KitTvHeader(
      title: displayName(_nameOf(s)),
      detail: [
        if (count > 1) 'Tab ${tabs.current + 1} of $count',
        ?side,
        path,
      ].join('  \u2022  '),
      sides: side == null ? null : KitTvSides(pane: _pane),
      buttons: [
        KitTvButton(
          key: const ValueKey('search'),
          icon: KitTvIcon.search,
          label: words.search,
          onPressed: _search,
        ),
        // Not first, which is where Up from the files leads, and not in the
        // folder they are from: there it would only make second copies. The
        // menu has it everywhere.
        if (clip.isNotEmpty &&
            (clip.remote?.fs != s.remote!.fs || clip.parentPath != s.path))
          KitTvButton(
            key: const ValueKey('paste'),
            icon: KitTvIcon.paste,
            label: words.paste,
            onPressed: () => AppCommands.paste.call(CommandScope(context, ref)),
          ),
        if (side == null) const KitTvSplitButton(key: ValueKey('split')),
        KitTvButton(
          key: const ValueKey('more'),
          icon: KitTvIcon.more,
          label: words.more,
          onPressed: _folderMenu,
        ),
      ],
    );
  }

  /// Where the first row would be, so the ring stays in place while a folder
  /// opens.
  Widget _nothing(BrowserState s) {
    final style = KitTvLook.of(context);
    final results = s.search.inSubfolders;
    if (!results && s.error != null && !s.isStale && !s.loading) {
      return _failed(style, s, s.error!);
    }
    final filtered = s.filter.trim().isNotEmpty;
    final wait = results
        ? s.search.status == SearchScanStatus.scanning
        : s.loading;
    final partial = !results && s.isBigFolderIncomplete;
    final empty = !results && !filtered && !wait && !partial;
    // "Empty" would be false over a crypt remote with the wrong key.
    final hidden = empty && s.hiddenUndecryptable > 0;
    final text = wait
        ? (_slow && !results ? 'Loading\u2026' : '')
        : results && !filtered
        ? 'Type what to look for'
        : filtered
        ? (partial ? 'No loaded files match' : 'No matches')
        : partial
        ? 'No loaded files to show'
        : hidden
        ? 'Nothing here can be read'
        : '${emptyFolderText(s.leftOutIn(s.path))} OK shows what you can do.';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.all(3),
          child: SizedBox(
            height: kitTvHeight(context, 56),
            child: KitTvItem(
              label: wait ? 'Loading' : text,
              focusNode: _message,
              onOpen: wait || !empty ? () {} : _folderMenu,
              onMenu: _folderMenu,
              builder: (style) => Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: style.font(style.body, muted: true),
              ),
            ),
          ),
        ),
        if (hidden)
          Expanded(
            child: SingleChildScrollView(
              child: hiddenNamesMessage(
                AircloneTheme.of(context),
                s.hiddenUndecryptable,
              ),
            ),
          ),
      ],
    );
  }

  /// Why the folder cannot be shown. [KitFolderFailed] says the same in
  /// letters for a desk, with a button in the very color of the ring.
  Widget _failed(KitTvLook style, BrowserState s, String error) {
    final words = _tv.words;
    final remote = s.remote!;
    final usesSignIn = ref.watch(remoteUsesSignInProvider(remote.type));
    return Center(
      child: SingleChildScrollView(
        child: Column(
          children: [
            _tv.icon(KitTvIcon.failedFolder, size: 48, color: style.muted),
            const SizedBox(height: Space.x3),
            Text(
              'Cannot show ${displayName(_nameOf(s))}',
              textAlign: TextAlign.center,
              style: style.font(style.menuTitle, strong: true),
            ),
            const SizedBox(height: Space.x2),
            Text(
              folderFailureReason(
                error,
                remote: remote.name,
                isLocal: remote.isLocal,
                atTop: s.path.isEmpty,
                usesSignIn: usesSignIn,
              ),
              textAlign: TextAlign.center,
              style: style.font(style.body, muted: true),
            ),
            const SizedBox(height: Space.x4),
            Wrap(
              alignment: WrapAlignment.center,
              children: [
                KitTvButton(
                  icon: KitTvIcon.tryAgain,
                  label: words.tryAgain,
                  focusNode: _message,
                  onPressed: _ctrl.refresh,
                ),
                if (looksLikeWrongPassword(error, usesSignIn: usesSignIn))
                  KitTvButton(
                    icon: KitTvIcon.signIn,
                    label: kEditRemote,
                    onPressed: () => _repair(remote, showEditRemoteDialog),
                  ),
                if (usesSignIn && looksLikeExpiredSignIn(error))
                  KitTvButton(
                    icon: KitTvIcon.signIn,
                    label: words.signInAgain,
                    onPressed: () => _repair(remote, showReconnectRemoteDialog),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _repair(
    Remote remote,
    Future<void> Function(BuildContext context, Remote remote) dialog,
  ) async {
    final w = _window;
    final ctrl = _ctrl;
    final tab = ctrl.currentTab;
    await dialog(w.context, remote);
    // Repaired or not, only a new listing can say so.
    await ctrl.refresh(tab: tab);
  }

  Widget _list(BrowserState s) {
    final pictures = _views.pictures(ref, s) && !s.search.inSubfolders;
    return LayoutBuilder(
      builder: (context, box) {
        _columns = pictures ? max(2, box.maxWidth ~/ 146) : 1;
        _extent = pictures
            ? kitTvHeight(context, 150, lines: 2)
            : kitTvHeight(
                context,
                s.search.inSubfolders ? 66 : 58,
                lines: s.search.inSubfolders ? 2 : 1,
              );
        final room = box.maxHeight - Space.x1;
        if (KitTvLook.of(context).fitsTiles && room > 0) {
          _extent = min(_extent, room);
        }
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
    final f = r.file;
    final title = displayName(shownName(f, ref.watch(layoutOptionsProvider)));
    final hidden = s.isHidden(r.hit?.parentPath ?? s.path, f);
    Widget pale(Widget art) => hidden ? Opacity(opacity: .5, child: art) : art;
    final picked = r.hit == null && s.isSelected(f.name) && !_looking;
    final size = f.isDir || f.size < 0 ? '' : humanSize(f.size);
    final date = _tv.date(context, f.modTime);
    Widget check(KitTvLook style) => _tv.icon(
      picked ? KitTvIcon.ticked : KitTvIcon.unticked,
      size: 24,
      color: picked ? style.accent : style.muted,
    );
    Widget name(KitTvLook style) => Text(
      title,
      maxLines: pictures ? 2 : 1,
      overflow: TextOverflow.ellipsis,
      textAlign: pictures ? TextAlign.center : TextAlign.start,
      style: style
          .font(pictures ? style.pictureName : style.name)
          .copyWith(height: 1.25),
    );
    return Padding(
      key: ValueKey(r.id),
      padding: const EdgeInsets.all(3),
      child: KitTvItem(
        label: [
          title,
          if (f.isDir) 'folder' else ?(size.isEmpty ? null : size),
        ].join(', '),
        focusNode: _node(r.id),
        subject: (_place, r.id, f.isDir),
        quiet: pictures,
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
        builder: (style) => pictures
            ? Column(
                children: [
                  Expanded(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        LayoutBuilder(
                          builder: (_, box) => Center(
                            child: pale(
                              _art(s, f, min(box.maxWidth, box.maxHeight)),
                            ),
                          ),
                        ),
                        if (_selecting)
                          Align(
                            alignment: Alignment.topLeft,
                            child: check(style),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: Space.x1),
                  name(style),
                ],
              )
            : Row(
                children: [
                  if (_selecting) ...[
                    check(style),
                    const SizedBox(width: Space.x3),
                  ],
                  pale(_tv.fileIcon(f, 32)),
                  const SizedBox(width: Space.x3),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        name(style),
                        if (r.hit case final hit?)
                          Text(
                            hit.relParent.isEmpty
                                ? 'In this folder'
                                : displayName(hit.relParent),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: style.font(style.small, muted: true),
                          ),
                      ],
                    ),
                  ),
                  // Large text needs the room for the names.
                  if (MediaQuery.textScalerOf(context).scale(10) <= 13) ...[
                    if (date.isNotEmpty && r.hit == null)
                      Padding(
                        padding: const EdgeInsets.only(left: Space.x4),
                        child: Text(
                          date,
                          maxLines: 1,
                          style: style.font(style.small, muted: true),
                        ),
                      ),
                    SizedBox(
                      width: 84,
                      child: f.isDir
                          ? FolderSizeCell(
                              at: (
                                remote: s.remote!,
                                path: joinPath(
                                  r.hit?.parentPath ?? s.path,
                                  f.name,
                                ),
                              ),
                              style: style.font(style.small, muted: true),
                              menuOnly: true,
                            )
                          : Text(
                              size,
                              maxLines: 1,
                              textAlign: TextAlign.right,
                              style: style.font(style.small, muted: true),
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
    return _tv.picture(s, f, size);
  }
}

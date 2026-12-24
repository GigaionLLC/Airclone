/// Quick Look: a panel inside the window that shows what is selected, whatever
/// is selected next, until Space or Esc closes it. The keyboard stays in the
/// files, whose arrow keys move the selection.
library;

import 'dart:async';
import 'dart:math';

import 'package:airclone_rc/airclone_rc.dart' show RcloneFile;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/models/remote.dart';
import '../../state/browser_controller.dart';
import '../../state/folder_outcome.dart';
import '../../state/cloud_placeholder.dart';
import '../../state/engine_controller.dart';
import '../../state/explorer_view.dart' show ExplorerFileAsk, askExplorerFiles;
import '../commands/app_commands.dart';
import '../commands/entry_target.dart';
import '../commands/file_actions.dart' show deleteGroups, previewEntry;
import '../layout_kit/back.dart';
import '../preview_dialog.dart';
import '../theme/tokens.dart';
import '../touch.dart' show textEditingHasFocus;
import 'mac_button.dart';
import 'mac_entries.dart' show MacRows;
import 'mac_facts.dart';
import 'mac_icons.dart';
import 'mac_info.dart';
import 'mac_item.dart';
import 'mac_keys.dart';
import 'mac_look.dart';
import 'mac_menus.dart';
import 'mac_message.dart';
import 'mac_panels.dart';
import 'mac_region.dart';
import 'mac_sidebar.dart';
import 'mac_style.dart';
import 'mac_toolbar.dart' show macHomeName;
import 'mac_touch_form.dart';

/// An open Quick Look. [entry] is one that was clicked but is not selected: it is
/// shown until something [else] is selected.
@immutable
class MacLookAt {
  const MacLookAt(this.id, {this.entry, this.remote, this.selection});
  final int id;
  final EntryLoc? entry;
  final Remote? remote;
  final Object? selection;
}

class MacQuickLook extends AutoDisposeNotifier<MacLookAt?> {
  int _count = 0;

  @override
  MacLookAt? build() {
    ref.onDispose(() => KitFloats.instance.remove(close));
    return null;
  }

  void open(CommandScope s) {
    final clicked = s.clicked != null && !_selected(s) ? s.one : null;
    if (state == null) KitFloats.instance.add(close);
    // Open already: only what it shows changes.
    state = MacLookAt(
      state?.id ?? ++_count,
      entry: clicked,
      remote: s.remote,
      selection: _selectionOf(ref.read(activePaneProvider), s.state),
    );
  }

  static bool _selected(CommandScope s) {
    final loc = s.clicked!;
    return s.state.viewMode.byPath
        ? s.state.isTreeSelected(loc.path)
        : s.state.search.inSubfolders
        ? s.state.search.isSelectedAs(loc.path, loc.file.isDir)
        : s.state.isSelected(loc.file.name);
  }

  /// Shows [entry] now, which is not selected either.
  void turn(MacLookAt from, EntryLoc? entry) => state = MacLookAt(
    from.id,
    entry: entry,
    remote: from.remote,
    selection: from.selection,
  );

  void close() {
    if (state == null) return;
    KitFloats.instance.remove(close);
    state = null;
  }
}

final macQuickLookProvider =
    NotifierProvider.autoDispose<MacQuickLook, MacLookAt?>(MacQuickLook.new);

/// Changes when something else is selected.
Object _selectionOf(int pane, BrowserState s) => Object.hash(
  pane,
  s.remote?.fs,
  s.path,
  s.viewMode.byPath,
  s.search.inSubfolders
      ? (s.search.selectedPath, s.search.selectedIsDir)
      : null,
  Object.hashAllUnordered(s.viewMode.byPath ? s.tree.selected : s.selected),
);

/// Looks at what [s] is about: Space, and Quick Look in the menus. For
/// `macSpec`, which every command for it goes through.
void showMacQuickLook(CommandScope s) {
  // It is stepped through with keys. Fingers get the one that fills the window.
  if (macHasPanels(s) && !macIsTouch(s.ref)) {
    return s.ref.read(macQuickLookProvider.notifier).open(s);
  }
  final file = s.oneFile;
  if (file == null) return showMacInfo(s);
  previewEntry(s.context, s.state, file, ref: s.ref, index: s.pane);
}

class MacQuickLookPanel extends ConsumerStatefulWidget {
  const MacQuickLookPanel({super.key, required this.look, required this.room});
  final MacLookAt look;
  final Size room;

  @override
  ConsumerState<MacQuickLookPanel> createState() => _MacQuickLookPanelState();
}

class _MacQuickLookPanelState extends ConsumerState<MacQuickLookPanel> {
  final _focus = FocusNode(
    debugLabel: 'Quick Look',
    canRequestFocus: false,
    skipTraversal: true,
  );

  /// Asked for by the user: it loads at once, however large it is.
  EntryLoc? _first;

  /// What there is to show, and which of it is shown. Several while several are
  /// selected.
  var _list = const <EntryLoc>[];
  int _at = 0;

  /// Where and how large it is. It keeps both from one file to the next.
  Offset? _place;
  Size? _size;
  bool _full = false;

  /// The user has given it a size, so it no longer takes that of a picture.
  bool _held = false;
  ImageStream? _picture;
  late final _measure = ImageStreamListener(
    (info, _) {
      final size = Size(
        info.image.width.toDouble(),
        info.image.height.toDouble(),
      );
      info.dispose();
      if (mounted && !_held) setState(() => _fit(size));
    },
    // Why it failed is said where the picture would be.
    onError: (_, _) {},
  );

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addEarlyKeyEventHandler(_key);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _filesFocus();
    });
  }

  @override
  void dispose() {
    FocusManager.instance.removeEarlyKeyEventHandler(_key);
    _picture?.removeListener(_measure);
    _focus.dispose();
    super.dispose();
  }

  void _filesFocus() => askExplorerFiles(
    ref,
    ref.read(activePaneProvider),
    ExplorerFileAsk.focus,
  );

  void _close() {
    if (_focus.hasFocus) _filesFocus();
    ref.read(macQuickLookProvider.notifier).close();
  }

  CommandScope _scope() => CommandScope(context, ref);

  EntryLoc? get _shown => _list.elementAtOrNull(_at);

  /// The files the one shown stood among, and in which tab.
  var _row = const <RcloneFile>[];
  Object? _tab;

  /// What a search found, which it stands among instead: they are in several
  /// folders. Null without a search.
  List<TreeRow>? _found;

  int _foundAt(EntryLoc shown) => _found!.indexWhere(
    (r) => r.path == shown.path && r.isDir == shown.file.isDir,
  );

  /// The user deleted the one shown. What the remote lost by itself is no reason to
  /// go on to another file, which Delete would then be about.
  bool _tidied = false;

  /// The listing the one shown was last looked for in.
  List<RcloneFile>? _listing;

  /// The one shown was deleted and nothing else is selected: the one after it.
  /// Null when it only has another name now.
  EntryLoc? _afterGone(BrowserState s, CommandScope scope) {
    final shown = _shown;
    if (shown == null ||
        _list.length > 1 ||
        widget.look.entry == null && s.hasSelection ||
        s.search.inSubfolders ||
        !identical(scope.controller.currentTab, _tab)) {
      return null;
    }
    final left = s.childrenOf(shown.parentPath);
    if (left == null) return null;
    final names = {for (final f in left) f.name};
    final known = {for (final f in _row) f.name};
    final at = _row.indexWhere((f) => f.name == shown.file.name);
    if (at < 0 ||
        names.contains(shown.file.name) ||
        macBeside(s, shown).any((f) => !known.contains(f.name))) {
      return null;
    }
    final shows = {for (final f in s.shownIn(shown.parentPath, left)) f.name};
    final next = [
      ..._row.skip(at + 1),
      ..._row.take(at).toList().reversed,
    ].where((f) => shows.contains(f.name)).firstOrNull;
    return next == null ? null : _besides(shown, next, left);
  }

  /// Reads the selection again. What is shown stays, if it is still in there.
  void _follow(BrowserState s, CommandScope scope) {
    final listing = switch (_shown) {
      null => null,
      final shown => s.childrenOf(shown.parentPath),
    };
    // What the user did is over with the first listing after it.
    final listed =
        !s.loading && listing != null && !identical(listing, _listing);
    final tidied = _tidied && listed;
    if (listed) {
      _listing = listing;
      _tidied = false;
    }
    if (tidied ? _afterGone(s, scope) : null case final next?) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _show(next);
      });
    }
    final before = _list;
    final was = _shown?.path;
    _list = widget.look.entry != null
        ? [widget.look.entry!]
        : s.remote == null
        ? const []
        : macPicked(scope);
    final still = _list.indexWhere((e) => e.path == was);
    if (still >= 0) {
      _at = still;
    } else {
      // The next one, when the one shown was deleted or taken out.
      final paths = {for (final e in _list) e.path};
      _at = before.any((e) => paths.contains(e.path))
          ? min(_at, _list.length - 1)
          : 0;
    }
    _tab = scope.controller.currentTab;
    _found = s.search.inSubfolders ? MacRows.resultsOf(s) : null;
    _row = switch (_shown) {
      null => const [],
      final shown => macBeside(s, shown),
    };
  }

  // ---- Keys and steps ----

  /// Before anything else sees them: a button that has the focus would take the
  /// Space that is to close this.
  KeyEventResult _key(KeyEvent e) {
    if (e is KeyUpEvent ||
        !ref.read(macWindowFocusProvider).hasFocus ||
        MacOwnKeys.hasFocus ||
        _typing) {
      return KeyEventResult.ignored;
    }
    final held = HardwareKeyboard.instance;
    bool any(String id) => macKeys.of(id).any((k) => k.accepts(e, held));
    final bare =
        !held.isAltPressed &&
        !held.isControlPressed &&
        !held.isMetaPressed &&
        !held.isShiftPressed;
    if (bare && e.logicalKey == LogicalKeyboardKey.escape || any('preview')) {
      // Not when held: it would be the press that opened it.
      if (e is KeyDownEvent) _close();
      return KeyEventResult.handled;
    }
    final focused = FocusManager.instance.primaryFocus?.context;
    final forGood = any('deleteForGood');
    if ((forGood || any('delete')) &&
        focused?.findAncestorWidgetOfExactType<MacSidebar>() == null) {
      if (e is KeyDownEvent) unawaited(_delete(forGood: forGood));
      return KeyEventResult.handled;
    }
    final by = bare ? _arrow(e.logicalKey) : 0;
    if (by == 0) return KeyEventResult.ignored;
    final files = ref.read(paneProvider(ref.read(activePaneProvider)));
    // The photos by date have no selection that moves with the arrow keys.
    final photos =
        files.viewMode == ViewMode.media && !files.search.inSubfolders;
    if (_list.length > 1 || widget.look.entry != null || photos) {
      _step(by);
      return KeyEventResult.handled;
    }
    if (!_focus.hasFocus) return KeyEventResult.ignored;
    _filesFocus();
    return KeyEventResult.handled;
  }

  /// A text one can only select is not typed in.
  bool get _typing {
    if (!textEditingHasFocus()) return false;
    final field = FocusManager.instance.primaryFocus!.context!
        .findAncestorStateOfType<EditableTextState>();
    return !(field?.widget.readOnly ?? false);
  }

  int _arrow(LogicalKeyboardKey key) {
    final right = Directionality.of(context) == TextDirection.ltr ? 1 : -1;
    return switch (key) {
      LogicalKeyboardKey.arrowDown => 1,
      LogicalKeyboardKey.arrowUp => -1,
      LogicalKeyboardKey.arrowRight => right,
      LogicalKeyboardKey.arrowLeft => -right,
      _ => 0,
    };
  }

  EntryLoc? _neighbor(int by) {
    final shown = _shown;
    if (shown == null) return null;
    if (_list.length > 1) return _list.elementAtOrNull(_at + by);
    if (_found case final found?) {
      final at = _foundAt(shown);
      final row = at < 0 || at + by < 0 ? null : found.elementAtOrNull(at + by);
      final pane = ref.read(activePaneProvider);
      final hit = ref
          .read(paneProvider(pane))
          .search
          .hits
          .where((h) => h.absPath == row?.path && h.entry.isDir == row?.isDir)
          .firstOrNull;
      return hit == null ? null : searchHitLoc(ref, pane, hit);
    }
    final at = _row.indexWhere((f) => f.name == shown.file.name);
    final next = at < 0 || at + by < 0 ? null : _row.elementAtOrNull(at + by);
    return next == null ? null : _besides(shown, next, _row);
  }

  static EntryLoc _besides(EntryLoc at, RcloneFile file, List<RcloneFile> of) =>
      EntryLoc(
        parentPath: at.parentPath,
        file: file,
        siblings: at.siblings,
        visibleSiblings: of,
      );

  /// Within the selected ones while they are several, and otherwise by selecting
  /// the next.
  void _step(int by) {
    final next = _neighbor(by);
    if (next == null) return;
    if (_list.length > 1) return setState(() => _at += by);
    _show(next);
  }

  void _show(EntryLoc next) => widget.look.entry != null
      ? ref.read(macQuickLookProvider.notifier).turn(widget.look, next)
      : macSelect(ref, ref.read(activePaneProvider), next);

  /// Takes the one that is shown, whatever else is selected.
  Future<void> _delete({bool forGood = false}) async {
    final scope = _scope();
    // A key can come before the frame that shows what the last one selected.
    final turned =
        widget.look.entry != null &&
        _selectionOf(scope.pane, scope.state) != widget.look.selection;
    final picked = widget.look.entry != null && !turned
        ? _list
        : scope.remote == null
        ? const <EntryLoc>[]
        : macPicked(scope);
    final entry =
        picked.where((e) => e.path == _shown?.path).firstOrNull ??
        picked.firstOrNull;
    if (entry == null || scope.remote == null) return;
    await deleteGroups(
      scope.context,
      scope.ref,
      scope.pane,
      scope.remote!,
      [
        EntryGroup(entry.parentPath, [entry.file]),
      ],
      listing: (folder) =>
          folder == entry.parentPath && entry.siblings.isNotEmpty
          ? entry.siblings
          : scope.state.childrenOf(folder),
      forGood: forGood,
    );
  }

  // ---- Size and place ----

  Size get _most => widget.room * MacSizes.quickLookMost;

  Size _within(Size size) => Size(
    size.width.clamp(
      min(MacSizes.quickLookLeast.width, widget.room.width),
      widget.room.width,
    ),
    size.height.clamp(
      min(MacSizes.quickLookLeast.height, widget.room.height),
      widget.room.height,
    ),
  );

  /// Around a picture of [size], and never enlarged.
  void _fit(Size size) {
    if (size.isEmpty) return;
    final bar = MacStyle.of(context).size.panelBar;
    final most = _most;
    final by = [
      1.0,
      most.width / size.width,
      (most.height - bar) / size.height,
    ].reduce(min);
    _size = _within(Size(size.width * by, size.height * by + bar));
    _place = null;
  }

  /// Until more is known, by the kind of file.
  Size _guess(EntryLoc? entry) {
    final most = _most;
    final file = entry?.file;
    if (file == null || file.isDir || !hasPreview(file)) {
      return MacSizes.quickLookCard;
    }
    if (isAudioPreview(file)) return MacSizes.quickLookCard;
    if (isVideoPreview(file)) {
      final wide = min(most.width, MacSizes.quickLookFilm);
      return Size(wide, wide * 9 / 16 + MacStyle.of(context).size.panelBar);
    }
    if (isImagePreview(file)) {
      return Size(most.height * 4 / 3, most.height) * .8;
    }
    return Size(most.height * .8, most.height);
  }

  void _measurePicture(EntryLoc entry) {
    final scope = _scope();
    final client = ref.read(engineControllerProvider).client;
    if (client == null ||
        !isImagePreview(entry.file) ||
        wouldHydrateOnRead(scope.remote!, entry.path, entry: entry.file)) {
      return;
    }
    try {
      final at = client.objectRef(scope.remote!.fs, entry.path);
      // The one that is shown, so it is loaded once.
      _picture = NetworkImage(
        at.url,
        headers: at.headers,
      ).resolve(ImageConfiguration.empty)..addListener(_measure);
    } catch (_) {
      // It keeps the size it has.
    }
  }

  void _resize(Offset side, Offset by, Rect from) => setState(() {
    final least = _within(Size.zero);
    var (l, t, r, b) = (from.left, from.top, from.right, from.bottom);
    if (side.dx < 0) l = (l + by.dx).clamp(0.0, r - least.width);
    if (side.dx > 0) r = (r + by.dx).clamp(l + least.width, widget.room.width);
    if (side.dy < 0) t = (t + by.dy).clamp(0.0, b - least.height);
    if (side.dy > 0) {
      b = (b + by.dy).clamp(t + least.height, widget.room.height);
    }
    _held = true;
    _place = Offset(l, t);
    _size = Size(r - l, b - t);
  });

  @override
  Widget build(BuildContext context) {
    final pane = ref.watch(activePaneProvider);
    final state = ref.watch(paneProvider(pane));
    watchCommands(ref);
    ref.listen(folderOutcomeProvider, (_, o) {
      if (o != null &&
          o.fs == ref.read(paneProvider(pane)).remote?.fs &&
          o.path == _shown?.parentPath &&
          o.deleted.contains(_shown?.file.name)) {
        _tidied = true;
      }
    });
    final scope = _scope();
    if (widget.look.entry != null &&
        _selectionOf(pane, state) != widget.look.selection) {
      // Something else was selected: it is about that from now on.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final now = ref.read(macQuickLookProvider);
        if (identical(now, widget.look)) {
          ref.read(macQuickLookProvider.notifier).turn(widget.look, null);
        }
      });
    }
    _follow(state, scope);
    final entry = _shown;
    if (_size == null) {
      _first = entry;
      _size = _within(_guess(entry));
      if (entry != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _measurePicture(entry);
        });
      }
    }
    final size = _full ? widget.room : _within(_size!);
    final place = _full
        ? Offset.zero
        : macKeepIn(
            _place ??
                Offset(
                  (widget.room.width - size.width) / 2,
                  (widget.room.height - size.height) / 2,
                ),
            size,
            widget.room,
          );
    final rect = place & size;
    return Positioned.fromRect(
      rect: rect,
      child: MacRegion(
        child: Focus(
          focusNode: _focus,
          child: Listener(
            onPointerUp: (_) => _pressed(),
            child: Stack(
              children: [
                Positioned.fill(child: _panel(context, scope, entry, rect)),
                if (!_full) ..._edges(rect),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// A press in here does not keep the keyboard from the files.
  void _pressed() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted && _focus.hasFocus && !textEditingHasFocus()) _filesFocus();
  });

  Widget _panel(
    BuildContext context,
    CommandScope scope,
    EntryLoc? entry,
    Rect rect,
  ) {
    final s = MacStyle.of(context);
    final of = entry == null
        ? 0
        : _list.length > 1
        ? _list.length
        : (_found ?? _row).length;
    final at = entry == null
        ? 0
        : _list.length > 1
        ? _at
        : _found != null
        ? _foundAt(entry)
        : _row.indexWhere((f) => f.name == entry.file.name);
    // About this one alone, which it is not while several are selected.
    final alone = _list.length != 1 || entry == null
        ? null
        : CommandScope(context, ref, clicked: entry);
    final opens = [
      if (alone != null)
        for (final c in [AppCommands.openWith, AppCommands.openExternal])
          if (c.applies(alone)) c,
    ];
    return MacPanelFrame(
      label: 'Quick Look',
      onClose: _close,
      onMove: (by) => setState(() {
        if (_full) return;
        _held = true;
        _place = macKeepIn(rect.topLeft + by, rect.size, widget.room);
      }),
      onDoubleTap: () => setState(() => _full = !_full),
      start: [
        MacToolbarButton(
          glyph: _full ? Glyph.windowRestore : Glyph.windowMaximize,
          label: _full ? 'Smaller' : 'Fill the Window',
          onPressed: () => setState(() => _full = !_full),
        ),
      ],
      title: entry == null
          ? const SizedBox()
          : Semantics(
              liveRegion: true,
              child: Row(
                children: [
                  Flexible(
                    child: MacName(
                      entry.file.name,
                      style: s.text(13, weight: FontWeight.w600),
                    ),
                  ),
                  if (of > 1 && at >= 0) ...[
                    const SizedBox(width: Space.x2),
                    Text(
                      '${at + 1} of $of',
                      maxLines: 1,
                      style: s.text(11, color: s.detail),
                    ),
                  ],
                ],
              ),
            ),
      end: [
        if (of > 1) ...[
          MacToolbarButton(
            glyph: Glyph.chevronLeft,
            label: 'Previous',
            onPressed: at > 0 ? () => _step(-1) : null,
          ),
          MacToolbarButton(
            glyph: Glyph.chevronRight,
            label: 'Next',
            onPressed: at < of - 1 ? () => _step(1) : null,
          ),
        ],
        if (rect.width >= 420) ...[
          for (final c in opens)
            MacToolbarButton(
              glyph: macCommandGlyph(c, alone!) ?? Glyph.openWith,
              label: macCommandLabel(c, alone),
              onPressed: () => c.call(alone),
            ),
          if (alone != null)
            Builder(
              builder: (context) => MacToolbarButton(
                glyph: Glyph.more,
                label: 'More',
                onPressed: () {
                  final box = context.findRenderObject()! as RenderBox;
                  showMacMenu(
                    context,
                    MacMenu.item,
                    alone,
                    below: box.localToGlobal(Offset.zero) & box.size,
                  );
                },
              ),
            ),
        ],
      ],
      child: entry == null
          ? const MacMessage(title: 'Nothing selected')
          : _content(context, scope, entry),
    );
  }

  Widget _content(BuildContext context, CommandScope scope, EntryLoc entry) {
    final s = MacStyle.of(context);
    final look = MacLook(
      remote: widget.look.entry == null ? scope.remote! : widget.look.remote!,
      entry: entry,
      asked: entry.path == _first?.path,
      plays: true,
      background: s.content,
    );
    if (!entry.file.isDir && hasPreview(entry.file)) return look;
    // A card: there is nothing to look into.
    final facts = MacFacts.of(context, scope.state, [
      entry,
    ], home: macHomeName(ref));
    return Padding(
      padding: const EdgeInsets.all(Space.x5),
      child: Row(
        children: [
          Expanded(child: look),
          const SizedBox(width: Space.x5),
          Expanded(
            child: Center(
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    MacName(
                      entry.file.name,
                      lines: 3,
                      style: s.text(15, weight: FontWeight.w600),
                    ),
                    const SizedBox(height: Space.x3),
                    for (final f in facts.first) MacFactRow.of(f),
                    if (facts.details.measures case (
                      :final remote,
                      :final path,
                    ))
                      MacFactRow(
                        'Size',
                        child: MacFolderSize(remote: remote, path: path),
                      ),
                    for (final f in facts.more)
                      if (f.label == 'Where') MacFactRow.of(f),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Along the sides and at the corners, to drag it larger or smaller.
  Iterable<Widget> _edges(Rect rect) sync* {
    final grip = MacStyle.of(context).size.grip;
    for (final (x, y, cursor) in [
      (0.0, -1.0, SystemMouseCursors.resizeUpDown),
      (0.0, 1.0, SystemMouseCursors.resizeUpDown),
      (-1.0, 0.0, SystemMouseCursors.resizeLeftRight),
      (1.0, 0.0, SystemMouseCursors.resizeLeftRight),
      (-1.0, -1.0, SystemMouseCursors.resizeUpLeftDownRight),
      (1.0, 1.0, SystemMouseCursors.resizeUpLeftDownRight),
      (1.0, -1.0, SystemMouseCursors.resizeUpRightDownLeft),
      (-1.0, 1.0, SystemMouseCursors.resizeUpRightDownLeft),
    ]) {
      // On top it is thinner, or the buttons there would be hard to hit.
      final tall = y < 0 ? grip / 2 : grip;
      yield Positioned(
        left: x > 0 ? null : 0,
        right: x < 0 ? null : 0,
        top: y > 0 ? null : 0,
        bottom: y < 0 ? null : 0,
        width: x == 0 ? null : grip,
        height: y == 0 ? null : tall,
        child: MouseRegion(
          cursor: cursor,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onPanUpdate: (d) => _resize(Offset(x, y), d.delta, rect),
          ),
        ),
      );
    }
  }
}

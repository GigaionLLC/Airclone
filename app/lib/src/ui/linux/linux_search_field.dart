import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/models/remote.dart';
import '../../state/browser_controller.dart';
import '../commands/app_commands.dart';
import '../layout_kit/text_size.dart';
import '../pane_drag.dart' show joinPath;
import 'linux_button.dart';
import 'linux_header.dart';
import 'linux_icons.dart';
import 'linux_style.dart';

/// Whether [s] is being searched: the field stands in the place of the path.
bool linuxIsSearching(BrowserState s) =>
    s.remote != null &&
    (s.search.open || s.filter.isNotEmpty || s.search.inSubfolders);

/// What the rest of the window wants of the search field of a pane: more letters,
/// or the end of the search when they are null. The count makes each one new.
final linuxSearchAskProvider =
    StateProvider.family<({String? letters, int count}), int>(
      (ref, pane) => (letters: null, count: 0),
    );

void _ask(WidgetRef ref, int pane, String? letters) => ref
    .read(linuxSearchAskProvider(pane).notifier)
    .update((last) => (letters: letters, count: last.count + 1));

/// A letter was pressed on the files: it is the first of what is searched for,
/// or the next.
void typeLinuxSearch(WidgetRef ref, int pane, String letters) =>
    _ask(ref, pane, letters);

/// Back to the folder as it was before the search. What was found stays selected.
void endLinuxSearch(WidgetRef ref, int pane) => _ask(ref, pane, null);

/// How a folder was left for a search.
typedef _Before = ({
  Remote? remote,
  String path,
  Set<String> selected,
  Set<String> treeSelected,
  int visit,
  double scroll,
});

/// The search of [pane]. `AppCommands.search` puts the keyboard in it through
/// `paneFilterFocusProvider(pane)`.
///
/// Typing narrows down the folder that is open. The folders below it are only
/// looked through when that is asked for: on a remote each is a request.
///
/// It is always there, so that it can take the keyboard, and shown while
/// [linuxIsSearching] says so.
class LinuxSearchField extends ConsumerStatefulWidget {
  const LinuxSearchField({super.key, required this.pane});
  final int pane;

  @override
  ConsumerState<LinuxSearchField> createState() => _LinuxSearchFieldState();
}

class _LinuxSearchFieldState extends ConsumerState<LinuxSearchField> {
  late final _text = TextEditingController(text: _state.filter);
  late final FocusNode _focus = ref.read(paneFilterFocusProvider(widget.pane));

  /// By tab, for as long as the tab is there.
  final _before = Expando<_Before>();
  late Object _tab = _pane.currentTab;

  /// The keyboard comes for a letter that was typed already. The text field
  /// would select it, and the second letter would take its place.
  bool _keepLetters = false;

  BrowserController get _pane => ref.read(paneProvider(widget.pane).notifier);
  BrowserState get _state => ref.read(paneProvider(widget.pane));

  @override
  void initState() {
    super.initState();
    _focus.addListener(_focusMoved);
    _focus.skipTraversal = !linuxIsSearching(_state);
  }

  @override
  void dispose() {
    _focus
      ..removeListener(_focusMoved)
      ..skipTraversal = false;
    _text.dispose();
    super.dispose();
  }

  void _focusMoved() {
    final s = _state;
    if (_focus.hasFocus) {
      if (s.remote != null && !s.search.open) _pane.openSearchBox();
      if (_keepLetters) scheduleMicrotask(_toEnd);
      _keepLetters = false;
    } else if (s.search.open &&
        s.filter.isEmpty &&
        !s.search.inSubfolders &&
        linuxWindowIsActive()) {
      // Left without a word: there is no search.
      _pane.closeSearch();
    }
    setState(() {});
  }

  void _toEnd() {
    if (!mounted) return;
    _text.selection = TextSelection.collapsed(offset: _text.text.length);
  }

  void _asked(String? letters) {
    if (letters == null) return _end();
    if (_state.remote == null) return;
    final all = '${_text.text}$letters';
    _pane
      ..openSearchBox()
      ..setFilter(all);
    _keepLetters = !_focus.hasFocus;
    _focus.requestFocus();
    _toEnd();
  }

  /// Notes how a folder looks when a search begins, wherever it was begun.
  void _changed(BrowserState? was, BrowserState now) {
    final tab = _pane.currentTab;
    final same = identical(tab, _tab);
    _tab = tab;
    _focus.skipTraversal = !linuxIsSearching(now);
    if (now.filter != _text.text) {
      _text.value = TextEditingValue(
        text: now.filter,
        selection: TextSelection.collapsed(offset: now.filter.length),
      );
    }
    if (!same || was == null) return;
    if (!linuxIsSearching(was) &&
        linuxIsSearching(now) &&
        was.remote == now.remote &&
        was.path == now.path) {
      final place = _pane.place;
      _before[tab] = (
        remote: was.remote,
        path: was.path,
        selected: was.selected,
        treeSelected: was.tree.selected,
        visit: place.visit,
        scroll: place.scroll,
      );
    }
  }

  void _end() {
    final s = _state;
    final had = _focus.hasFocus;
    if (linuxIsSearching(s)) {
      final before = _before[_pane.currentTab];
      final hit = s.search.inSubfolders ? s.search.selectedPath : null;
      _pane.closeSearch();
      if (before != null &&
          before.remote == s.remote &&
          before.path == s.path) {
        _pane.rememberPlace(before.visit, scroll: before.scroll);
        _selectAgain(before, hit);
      }
    }
    if (had) linuxFocusFiles(ref, widget.pane);
  }

  /// What was found, or else what was selected before; only what is on the
  /// screen, because Delete is for the selection.
  void _selectAgain(_Before before, String? hit) {
    final s = _state;
    if (s.hasSelection) return;
    if (s.viewMode.byPath) {
      final shown = {
        for (final r in s.treeRows)
          if (r.isEntry) r.path,
      };
      if (hit != null && shown.contains(hit)) return _pane.selectTreeOnly(hit);
      before.treeSelected.where(shown.contains).forEach(_pane.toggleTreeSelect);
      return;
    }
    final found = s.visibleEntries
        .where((e) => joinPath(s.path, e.name) == hit)
        .firstOrNull;
    _pane.setSelection(found == null ? before.selected : {found.name});
  }

  /// Opens what is selected of the results, or the first. Nothing found here: it
  /// goes on in the folders below.
  void _submit() {
    final s = _state;
    if (s.filter.trim().isEmpty) {
      return linuxFocusFiles(ref, widget.pane, first: true);
    }
    if (s.search.inSubfolders) {
      final hits = s.search.hits;
      if (s.search.status != SearchScanStatus.done || hits.isEmpty) return;
      if (!hits.any((h) => h.absPath == s.search.selectedPath)) {
        _pane.selectSearchHit(hits.first.absPath);
      }
    } else if (s.viewMode.byPath) {
      final rows = s.treeRows.where((r) => r.isEntry).toList();
      if (rows.isEmpty) return _nothingHere(s);
      if (s.selectedTreeRows.length != 1) _pane.selectTreeOnly(rows.first.path);
    } else {
      final files = s.visibleEntries;
      if (files.isEmpty) return _nothingHere(s);
      if (s.selectedEntries.length != 1) _pane.selectOnly(files.first.name);
    }
    AppCommands.openItem.call(CommandScope(context, ref, pane: widget.pane));
  }

  void _nothingHere(BrowserState s) {
    // Not found yet is not nothing found.
    if (s.loading || s.error != null) return;
    _pane.setSearchScope(SearchScope.subfolders);
  }

  /// What was pressed may want the keyboard for itself, so that goes first.
  void _pressedBeside(PointerDownEvent _) => scheduleMicrotask(() {
    if (mounted && _focus.hasPrimaryFocus) linuxFocusFiles(ref, widget.pane);
  });

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent || _text.value.isComposingRangeValid) {
      return KeyEventResult.ignored;
    }
    switch (e.logicalKey) {
      case LogicalKeyboardKey.escape:
        _end();
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter:
        _submit();
      case LogicalKeyboardKey.arrowDown:
        linuxFocusFiles(ref, widget.pane, first: true);
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  void _scope(SearchScope to) {
    _pane.setSearchScope(to);
    _focus.requestFocus();
  }

  Widget _word(LinuxStyle s, SearchScope scope, SearchScope now, String word) =>
      Semantics(
        button: true,
        selected: scope == now,
        inMutuallyExclusiveGroup: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(LinuxSizes.radius),
          splashFactory: NoSplash.splashFactory,
          hoverColor: s.color.menuHover,
          focusColor: s.color.menuHover,
          onTap: scope == now ? null : () => _scope(scope),
          child: Container(
            height: s.size.button - 2 * LinuxSizes.stripInset,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: scope == now ? s.color.pressed : null,
              borderRadius: BorderRadius.circular(LinuxSizes.radius),
            ),
            child: Text(
              word,
              maxLines: 1,
              style: s.text(
                size: LinuxStyle.smallSize,
                bold: scope == now,
                color: scope == now ? s.color.text : s.color.second,
              ),
            ),
          ),
        ),
      );

  /// How far it looks.
  List<Widget> _reach(LinuxStyle s, SearchScope now, {required bool words}) =>
      words
      ? [
          _word(s, SearchScope.folder, now, 'This folder'),
          const SizedBox(width: 2),
          _word(s, SearchScope.subfolders, now, 'With subfolders'),
          const SizedBox(width: LinuxSizes.stripInset),
        ]
      : [
          LinuxButton(
            glyph: Glyph.searchFolder,
            label: 'With subfolders',
            tooltip: now == SearchScope.subfolders
                ? 'Search this folder only'
                : 'Search in subfolders too',
            width: LinuxSizes.searchWidth,
            on: now == SearchScope.subfolders,
            onPressed: () => _scope(
              now == SearchScope.subfolders
                  ? SearchScope.folder
                  : SearchScope.subfolders,
            ),
          ),
        ];

  /// The one thing to do about the search now: stop it, start it again, or clear
  /// the text.
  Widget? _action(PaneSearch search, String filter) {
    Widget button(Glyph glyph, String label, VoidCallback run) => LinuxButton(
      glyph: glyph,
      label: label,
      iconSize: glyph == Glyph.close ? 12 : LinuxSizes.stripIcon,
      width: LinuxSizes.searchWidth,
      onPressed: () {
        run();
        _focus.requestFocus();
      },
    );
    return switch (search.status) {
      SearchScanStatus.scanning => button(
        Glyph.canceled,
        'Stop searching',
        _pane.cancelSearch,
      ),
      SearchScanStatus.cancelled || SearchScanStatus.error => button(
        Glyph.refresh,
        'Search again',
        _pane.retrySearch,
      ),
      _ when filter.isNotEmpty => button(
        Glyph.close,
        'Clear the search',
        () => _pane.setFilter(''),
      ),
      _ => null,
    };
  }

  @override
  Widget build(BuildContext context) {
    final provider = paneProvider(widget.pane);
    ref
      ..listen(provider, _changed)
      ..listen(
        linuxSearchAskProvider(widget.pane),
        (_, ask) => _asked(ask.letters),
      );
    final (search, filter, open) = ref.watch(
      provider.select((s) => (s.search, s.filter, s.remote != null)),
    );
    final s = LinuxStyle.of(context);
    final below = search.inSubfolders;
    final hint = below ? 'Search here and in subfolders' : 'Search this folder';
    return LayoutBuilder(
      builder: (context, box) {
        final large = textScaleOf(context);
        final roomy = box.maxWidth >= LinuxSizes.searchLeast;
        return Container(
          height: s.size.button,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: s.field,
            borderRadius: BorderRadius.circular(LinuxSizes.radius),
          ),
          foregroundDecoration: linuxFrame(s, true),
          child: Material(
            type: MaterialType.transparency,
            child: Row(
              children: [
                const SizedBox(width: LinuxSizes.pathText),
                if (search.status == SearchScanStatus.scanning)
                  const SizedBox.square(
                    dimension: LinuxSizes.stripIcon,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      semanticsLabel: 'Searching',
                    ),
                  )
                else if (roomy)
                  LinuxIcon(Glyph.searchFolder, color: s.color.second),
                if (roomy || search.status == SearchScanStatus.scanning)
                  const SizedBox(width: LinuxSizes.stripInset),
                Expanded(
                  child: Focus(
                    canRequestFocus: false,
                    skipTraversal: true,
                    onKeyEvent: _key,
                    child: Semantics(
                      label: hint,
                      child: TextField(
                        controller: _text,
                        focusNode: _focus,
                        enabled: open,
                        style: s.body,
                        cursorColor: s.color.text,
                        cursorWidth: 1,
                        autocorrect: false,
                        textInputAction: TextInputAction.search,
                        decoration: InputDecoration.collapsed(
                          hintText: hint,
                          hintStyle: s.second,
                        ).copyWith(hintMaxLines: 1),
                        onChanged: _pane.setFilter,
                        // Replaces the default, which drops the focus.
                        onEditingComplete: _submit,
                        onTapOutside: _pressedBeside,
                      ),
                    ),
                  ),
                ),
                TextFieldTapRegion(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ?_action(search, filter),
                      ..._reach(
                        s,
                        search.scope,
                        words: box.maxWidth >= LinuxSizes.searchWords * large,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

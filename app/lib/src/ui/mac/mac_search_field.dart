import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../commands/command.dart' show CommandMark;
import '../layout_kit/menu.dart';
import 'mac_button.dart';
import 'mac_icons.dart';
import 'mac_menu.dart';
import 'mac_region.dart';
import 'mac_style.dart';

/// Whether [s] shows a part of the folder, or what was found below it.
bool macSearching(BrowserState s) =>
    s.filter.isNotEmpty || s.search.inSubfolders;

/// The search of [pane]. `AppCommands.search` puts the keyboard in it through
/// `paneFilterFocusProvider(pane)`, also while it is [round]: then only the
/// button shows, and the toolbar makes room once it has the keyboard. Give it a
/// key that changes with [pane].
class MacSearchField extends ConsumerStatefulWidget {
  const MacSearchField({super.key, required this.pane, this.round = false});
  final int pane;
  final bool round;

  @override
  ConsumerState<MacSearchField> createState() => _MacSearchFieldState();
}

class _MacSearchFieldState extends ConsumerState<MacSearchField> {
  late final _text = TextEditingController(
    text: ref.read(paneProvider(widget.pane)).filter,
  );
  late final FocusNode _focus = ref.read(paneFilterFocusProvider(widget.pane));
  bool _had = false;
  bool _menuOpen = false;

  BrowserController get _ctrl => ref.read(paneProvider(widget.pane).notifier);

  @override
  void initState() {
    super.initState();
    _focus.addListener(_focusChanged);
  }

  @override
  void dispose() {
    _focus.removeListener(_focusChanged);
    _text.dispose();
    super.dispose();
  }

  void _focusChanged() {
    final has = _focus.hasFocus;
    if (has == _had) return;
    setState(() => _had = has);
    // Left empty: it was opened and not used, so nothing is searched.
    if (has || _menuOpen || _text.text.isNotEmpty) return;
    if (ref.read(paneProvider(widget.pane)).search.inSubfolders) {
      _ctrl.closeSearch();
    }
  }

  void _leave({bool first = false}) =>
      macFocusFiles(ref, pane: widget.pane, first: first);

  /// What was pressed may want the keyboard for itself. Only when nothing did do
  /// the files get it.
  void _pressedOutside(PointerDownEvent _) => scheduleMicrotask(() {
    if (mounted && _focus.hasPrimaryFocus) _leave();
  });

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent || _text.value.isComposingRangeValid) {
      return KeyEventResult.ignored;
    }
    // With one of these held it is another key, such as Ctrl+Down.
    final keys = HardwareKeyboard.instance;
    if (keys.isControlPressed || keys.isMetaPressed || keys.isAltPressed) {
      return KeyEventResult.ignored;
    }
    switch (e.logicalKey) {
      // First the folder comes back, then the field closes.
      case LogicalKeyboardKey.escape:
        macSearching(ref.read(paneProvider(widget.pane)))
            ? _ctrl.closeSearch()
            : _leave();
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter:
        _enter();
      case LogicalKeyboardKey.arrowDown:
        _leave(first: true);
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  /// Nothing of that name in this folder: the folders in it are next. The
  /// keyboard stays, as what is found comes in while one types on.
  void _enter() {
    final s = ref.read(paneProvider(widget.pane));
    final here = s.columns?.rowsIn(s.openFolder) ?? s.visibleEntries;
    if (s.search.inSubfolders ||
        s.filter.trim().isEmpty ||
        s.openLoading ||
        here.isNotEmpty) {
      return _leave(first: true);
    }
    _ctrl.setSearchScope(SearchScope.subfolders);
  }

  Future<void> _pickScope(BuildContext context, Rect button) async {
    final now = ref.read(paneProvider(widget.pane)).search.scope;
    final tab = _ctrl.currentTab;
    _menuOpen = true;
    await showMacMenuRows(
      context,
      [
        for (final (scope, label) in const [
          (SearchScope.folder, 'This folder'),
          (SearchScope.subfolders, 'This folder and everything in it'),
        ])
          KitMenuItem(
            label: label,
            mark: CommandMark.radio,
            on: scope == now,
            onSelected: () {
              if (!identical(_ctrl.currentTab, tab)) return;
              _ctrl.setSearchScope(scope);
            },
          ),
      ],
      below: button,
      title: 'Where to search',
    );
    _menuOpen = false;
    if (mounted) _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final s = MacStyle.of(context);
    final provider = paneProvider(widget.pane);
    final (filter, subfolders, open) = ref.watch(
      provider.select(
        (p) => (
          p.filter,
          p.search.inSubfolders,
          p.remote != null && !p.activeIsConsole,
        ),
      ),
    );
    // Going somewhere clears the text, and another tab has its own.
    ref.listen(provider.select((p) => p.filter), (_, next) {
      if (next == _text.text) return;
      _text.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: next.length),
      );
    });
    final height = s.size.capsule;
    final round = widget.round;
    final hint = subfolders ? 'Search here and below' : 'Search';
    // As high as the field where a finger has to hit it.
    final finger = s.size.input == MacInput.touch;
    final small = finger ? height : height * .66;
    final text = s.text(13);
    final line = MediaQuery.textScalerOf(context).scale(text.fontSize!) * 1.4;
    return Container(
      height: height,
      decoration: BoxDecoration(
        color: s.capsule,
        borderRadius: BorderRadius.circular(height / 2),
        border: Border.all(
          color: _had && !round ? s.accent : s.capsuleEdge,
          width: 1,
        ),
      ),
      child: Row(
        children: [
          if (!round) const SizedBox(width: 4),
          TextFieldTapRegion(
            child: round
                ? MacToolbarButton(
                    glyph: Glyph.search,
                    label: 'Search',
                    tooltip: !open
                        ? 'Open a folder to search it'
                        : filter.isEmpty
                        ? 'Search'
                        : 'Showing names with "$filter"',
                    on: filter.isNotEmpty || subfolders ? true : null,
                    onPressed: open ? _focus.requestFocus : null,
                  )
                : MacToolbarButton(
                    glyph: subfolders ? Glyph.searchFolder : Glyph.search,
                    label: 'Where to search',
                    tooltip: !open
                        ? 'Open a folder to search it'
                        : subfolders
                        ? 'Searches this folder and everything in it'
                        : 'Searches this folder only',
                    size: small,
                    onPressed: open
                        ? () {
                            final box =
                                context.findRenderObject()! as RenderBox;
                            _pickScope(
                              context,
                              box.localToGlobal(Offset.zero) & box.size,
                            );
                          }
                        : null,
                  ),
          ),
          // It stays in the tree, so that the keyboard can come to it.
          Expanded(
            child: Opacity(
              opacity: round ? 0 : 1,
              child: Padding(
                padding: EdgeInsetsDirectional.only(start: round ? 0 : 4),
                child: Stack(
                  alignment: AlignmentDirectional.centerStart,
                  children: [
                    if (filter.isEmpty && !round)
                      ExcludeSemantics(
                        child: Text(
                          hint,
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
                          style: s.text(13, color: s.glyphOff),
                        ),
                      ),
                    Focus(
                      canRequestFocus: false,
                      skipTraversal: true,
                      onKeyEvent: _key,
                      child: Semantics(
                        label: hint,
                        child: TextField(
                          controller: _text,
                          focusNode: _focus,
                          enabled: open,
                          style: finger ? text.copyWith(height: 1.4) : text,
                          cursorColor: s.accent,
                          autocorrect: false,
                          textInputAction: TextInputAction.search,
                          textAlignVertical: TextAlignVertical.center,
                          // As high as what a finger aims at.
                          decoration: !finger
                              ? null
                              : InputDecoration(
                                  border: InputBorder.none,
                                  isCollapsed: true,
                                  visualDensity: VisualDensity.standard,
                                  // Not a least height, which would leave the
                                  // text at the top of it. Rounded up, as a
                                  // line of text is not quite [line] high.
                                  contentPadding: EdgeInsets.symmetric(
                                    vertical: max(
                                      0,
                                      ((height - 2 - line) / 2).ceilToDouble(),
                                    ),
                                  ),
                                ),
                          onChanged: _ctrl.setFilter,
                          // Instead of the default, which drops the keyboard.
                          onEditingComplete: _enter,
                          onTapOutside: _pressedOutside,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (filter.isNotEmpty && !round)
            TextFieldTapRegion(
              child: MacToolbarButton(
                glyph: Glyph.close,
                label: 'Clear the search',
                size: small,
                // The folder comes back, also after a search in its folders.
                onPressed: _ctrl.closeSearch,
              ),
            ),
          if (!round) const SizedBox(width: 6),
        ],
      ),
    );
  }
}

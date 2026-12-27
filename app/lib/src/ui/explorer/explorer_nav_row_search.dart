import 'dart:async';

import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/display_name.dart';
import '../../state/browser_controller.dart';
import '../layout_kit/text_size.dart';
import '../theme/tokens.dart';
import 'explorer_form.dart';
import 'explorer_nav_row_button.dart';
import 'explorer_nav_row_menu.dart';
import 'explorer_style.dart';

/// The search of [pane]: its [BrowserState.filter] and [PaneSearch], the same
/// ones every other layout uses. The switch in the box sets how far it reaches.
///
/// [collapsed] shows only the icon. The text field stays in the tree, so that
/// focusing [paneFilterFocusProvider] (Ctrl+F) can open the box. Give it a key
/// that changes with [pane].
class ExplorerSearchBox extends ConsumerStatefulWidget {
  const ExplorerSearchBox({
    super.key,
    required this.pane,
    required this.title,
    required this.enabled,
    required this.collapsed,
    this.onLeave,
  });
  final int pane;

  /// The folder that is searched.
  final String title;
  final bool enabled;
  final bool collapsed;

  /// The keyboard should go to the files; with `first` to the first result.
  /// Without this it goes back to where it was.
  final void Function({required bool first})? onLeave;

  @override
  ConsumerState<ExplorerSearchBox> createState() => _ExplorerSearchBoxState();
}

class _ExplorerSearchBoxState extends ConsumerState<ExplorerSearchBox> {
  /// Narrower than this the switch shows only its icon.
  static const _wordsFit = 230.0;

  late final _text = TextEditingController(
    text: ref.read(paneProvider(widget.pane)).filter,
  );
  late final FocusNode _focus = ref.read(paneFilterFocusProvider(widget.pane));

  BrowserController get _ctrl => ref.read(paneProvider(widget.pane).notifier);

  @override
  void initState() {
    super.initState();
    _focus.addListener(_repaint);
  }

  @override
  void dispose() {
    _focus.removeListener(_repaint);
    _text.dispose();
    super.dispose();
  }

  void _repaint() => setState(() {});

  void _leave({bool first = false}) {
    final onLeave = widget.onLeave;
    if (onLeave != null) return onLeave(first: first);
    _focus.unfocus(disposition: UnfocusDisposition.previouslyFocusedChild);
  }

  /// Typing narrows down this folder, and Enter looks in the ones below it too.
  void _submit() {
    if (_text.text.trim().isNotEmpty) {
      _ctrl.setSearchScope(SearchScope.subfolders);
    }
    _leave(first: true);
  }

  /// What was clicked may want the keyboard for itself, so that goes first.
  /// Only when nothing did do the files get it.
  void _clickedOutside(PointerDownEvent _) => scheduleMicrotask(() {
    if (mounted && _focus.hasPrimaryFocus) _leave();
  });

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent || _text.value.isComposingRangeValid) {
      return KeyEventResult.ignored;
    }
    switch (e.logicalKey) {
      // One step at a time: the results, then the text, then the box.
      case LogicalKeyboardKey.escape:
        if (!_ctrl.stepOutOfSearch()) _leave();
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter:
        _submit();
      case LogicalKeyboardKey.arrowDown:
        _leave(first: true);
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  static String _scopeName(SearchScope scope) => switch (scope) {
    SearchScope.folder => 'This folder',
    SearchScope.subfolders => 'Subfolders',
  };

  static IconData _scopeIcon(SearchScope scope) => switch (scope) {
    SearchScope.folder => FluentIcons.folder_20_regular,
    SearchScope.subfolders => FluentIcons.folder_open_20_regular,
  };

  Future<void> _pickScope(BuildContext context, SearchScope now) async {
    final s = ExplorerStyle.of(context);
    final ctrl = _ctrl;
    final tab = ctrl.currentTab;
    final to = await showExplorerJumpMenu(
      context,
      jumps: [
        for (final scope in SearchScope.values)
          ExplorerJump(
            scope,
            _scopeName(scope),
            Icon(_scopeIcon(scope), size: 16, color: s.c.textMuted),
            current: scope == now,
          ),
      ],
    );
    if (to == null || !identical(ctrl.currentTab, tab)) return;
    ctrl.setSearchScope(to);
    if (mounted) _focus.requestFocus();
  }

  Widget _scope(
    ExplorerStyle s,
    SearchScope scope, {
    required bool words,
    required double size,
  }) => TextFieldTapRegion(
    child: Builder(
      builder: (context) => ExplorerChromeButton(
        key: const ValueKey('search-scope'),
        tooltip: scope == SearchScope.folder
            ? 'Searches this folder only'
            : 'Searches this folder and everything in it',
        width: words ? 28 + 60 * textScaleOf(context) : size,
        height: words ? scaledHeight(context, size) : size,
        onPressed: () => _pickScope(context, scope),
        child: words
            ? Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Flexible(
                    child: Text(
                      _scopeName(scope),
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 11, color: s.c.textMuted),
                    ),
                  ),
                  const SizedBox(width: Space.x1),
                  Icon(
                    FluentIcons.chevron_down_12_regular,
                    size: 10,
                    color: s.c.textMuted,
                  ),
                ],
              )
            : Icon(_scopeIcon(scope), size: 16, color: s.c.textMuted),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final provider = paneProvider(widget.pane);
    final filter = ref.watch(provider.select((s) => s.filter));
    final scope = ref.watch(provider.select((s) => s.search.scope));
    // Navigating clears the text, and another tab has its own.
    ref.listen(provider.select((s) => s.filter), (_, next) {
      if (next == _text.text) return;
      _text.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: next.length),
      );
    });
    final s = ExplorerStyle.of(context);
    final enabled = widget.enabled;
    final collapsed = widget.collapsed;
    final engaged = filter.isNotEmpty || scope == SearchScope.subfolders;
    final hint = 'Search ${displayName(widget.title)}';
    final small = ExplorerSizing.of(context).smallButton;
    return LayoutBuilder(
      builder: (context, box) => ExplorerFieldBox(
        focused: _focus.hasFocus,
        bare: collapsed,
        child: Row(
          children: [
            SizedBox(width: collapsed ? 0 : Space.x3),
            Expanded(
              child: Opacity(
                opacity: collapsed ? 0 : 1,
                child: Stack(
                  alignment: Alignment.centerLeft,
                  children: [
                    if (filter.isEmpty && !collapsed)
                      ExcludeSemantics(
                        child: _Hint(
                          hint,
                          style: TextStyle(
                            fontSize: 12,
                            color: enabled ? s.c.textMuted : s.c.textFaint,
                          ),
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
                          enabled: enabled,
                          style: TextStyle(fontSize: 12, color: s.c.text),
                          cursorColor: s.c.text,
                          cursorWidth: 1,
                          autocorrect: false,
                          decoration: null,
                          onChanged: (v) => _ctrl.setFilter(v),
                          // Replaces the default, which drops the focus.
                          onEditingComplete: _submit,
                          onTapOutside: _clickedOutside,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (filter.isNotEmpty && !collapsed)
              TextFieldTapRegion(
                child: ExplorerChromeButton(
                  icon: FluentIcons.dismiss_12_regular,
                  tooltip: 'Clear the search',
                  width: small,
                  height: small,
                  iconSize: 12,
                  muted: true,
                  onPressed: () => _ctrl.setFilter(''),
                ),
              ),
            if (enabled && !collapsed)
              _scope(
                s,
                scope,
                words: box.maxWidth >= _wordsFit * textScaleOf(context),
                size: small,
              ),
            TextFieldTapRegion(
              child: ExplorerChromeButton(
                icon: FluentIcons.search_20_regular,
                tooltip: !enabled
                    ? 'Open a folder to search it'
                    : collapsed && filter.isNotEmpty
                    ? 'Showing names with "$filter"'
                    : hint,
                muted: !collapsed,
                toggled: collapsed && engaged,
                // The text field beside it is the keyboard stop.
                skipTab: true,
                onPressed: enabled ? _focus.requestFocus : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Search" and where, or only the first word: a name is not cut here.
class _Hint extends StatelessWidget {
  const _Hint(this.text, {required this.style});
  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: DefaultTextStyle.of(context).style.merge(style),
        ),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      final fits = painter.width <= box.maxWidth;
      painter.dispose();
      return Text(
        fits ? text : 'Search',
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.ellipsis,
        style: style,
      );
    },
  );
}

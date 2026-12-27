import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/display_name.dart';
import '../../state/browser_controller.dart';
import '../../state/layout_options.dart';
import '../layout_kit/text_size.dart';
import '../theme/tokens.dart';
import 'explorer_compact_bars.dart';
import 'explorer_compact_row.dart';
import 'explorer_form.dart';
import 'explorer_nav_row_button.dart';
import 'explorer_status_bar.dart' show ExplorerStatusTexts;
import 'explorer_style.dart';

/// The search in the top row of the compact form: the whole width to type in,
/// or [collapsed] to its button. What it reaches is chosen below it, in
/// [ExplorerCompactSearchStrip].
///
/// The text field stays in the tree, so that focusing [paneFilterFocusProvider]
/// (Ctrl+F) can open it.
class ExplorerCompactSearch extends ConsumerStatefulWidget {
  const ExplorerCompactSearch({
    super.key,
    required this.pane,
    required this.title,
    required this.collapsed,
    required this.onLeave,
  });
  final int pane;

  /// The folder that is searched.
  final String title;
  final bool collapsed;

  /// The keyboard should go to the files; with `first` to the first result.
  final void Function({required bool first}) onLeave;

  @override
  ConsumerState<ExplorerCompactSearch> createState() =>
      _ExplorerCompactSearchState();
}

class _ExplorerCompactSearchState extends ConsumerState<ExplorerCompactSearch> {
  late final _text = TextEditingController(
    text: ref.read(paneProvider(widget.pane)).filter,
  );
  late final FocusNode _focus = ref.read(paneFilterFocusProvider(widget.pane));
  BrowserController get _ctrl => ref.read(paneProvider(widget.pane).notifier);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is! KeyDownEvent || _text.value.isComposingRangeValid) {
      return KeyEventResult.ignored;
    }
    switch (e.logicalKey) {
      // One step at a time: the results, then the text, then the box.
      case LogicalKeyboardKey.escape:
        if (!_ctrl.stepOutOfSearch()) widget.onLeave(first: false);
      case LogicalKeyboardKey.enter ||
          LogicalKeyboardKey.numpadEnter ||
          LogicalKeyboardKey.arrowDown:
        widget.onLeave(first: true);
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final filter = paneProvider(widget.pane).select((s) => s.filter);
    // Navigating clears the text, and another tab has its own.
    ref.listen(filter, (_, next) {
      if (next == _text.text) return;
      _text.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: next.length),
      );
    });
    final c = ExplorerStyle.of(context).c;
    final hint = 'Search ${displayName(widget.title)}';
    final style = TextStyle(fontSize: 15, color: c.text);
    final room = scaledHeight(context, ExplorerSizing.of(context).field);
    final line = MediaQuery.textScalerOf(context).scale(15) * 1.4;
    return Row(
      children: [
        Expanded(
          child: ExcludeSemantics(
            excluding: widget.collapsed,
            child: Focus(
              canRequestFocus: false,
              skipTraversal: true,
              onKeyEvent: _key,
              child: TextField(
                controller: _text,
                focusNode: _focus,
                style: style.copyWith(height: 1.4),
                autocorrect: false,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  isCollapsed: true,
                  visualDensity: VisualDensity.standard,
                  filled: false,
                  // As high as the row, to be hit anywhere in it.
                  contentPadding: EdgeInsets.symmetric(
                    vertical: (room - line).clamp(0.0, 48.0) / 2,
                  ),
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  hintText: hint,
                  hintMaxLines: 1,
                  hintStyle: style.copyWith(height: 1.4, color: c.textMuted),
                ),
                onChanged: _ctrl.setFilter,
                // Replaces the default, which drops the focus.
                onEditingComplete: () => widget.onLeave(first: true),
              ),
            ),
          ),
        ),
        if (widget.collapsed)
          ExplorerChromeButton(
            icon: FluentIcons.search_20_regular,
            tooltip: hint,
            // The text field is the keyboard stop.
            skipTab: true,
            iconSize: 20,
            onPressed: _focus.requestFocus,
          )
        else if (ref.watch(filter).isNotEmpty)
          TextFieldTapRegion(
            child: ExplorerChromeButton(
              icon: FluentIcons.dismiss_20_regular,
              tooltip: 'Clear the search',
              onPressed: () => _ctrl.setFilter(''),
            ),
          ),
      ],
    );
  }
}

/// How far the search reaches.
class ExplorerCompactScope extends ConsumerWidget {
  const ExplorerCompactScope({super.key, required this.pane});
  final int pane;

  @override
  Widget build(
    BuildContext context,
    WidgetRef ref,
  ) => MediaQuery.withClampedTextScaling(
    maxScaleFactor: 1.3,
    child: SegmentedButton<SearchScope>(
      style: ButtonStyle(
        textStyle: WidgetStatePropertyAll(barButtonText(context)),
        visualDensity: VisualDensity.standard,
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: Space.x3, vertical: 17),
        ),
      ),
      segments: const [
        ButtonSegment(value: SearchScope.folder, label: Text('This folder')),
        ButtonSegment(value: SearchScope.subfolders, label: Text('Subfolders')),
      ],
      selected: {ref.watch(paneProvider(pane).select((s) => s.search.scope))},
      showSelectedIcon: false,
      onSelectionChanged: (to) =>
          ref.read(paneProvider(pane).notifier).setSearchScope(to.first),
    ),
  );
}

/// Under the search of the compact form: how far it reaches, what it found, and
/// a way to stop it or to try again. It takes a second line where the text
/// needs one. In a low window every line counts, so there [ExplorerCompactScope]
/// is in the top row.
class ExplorerCompactSearchStrip extends ConsumerWidget {
  const ExplorerCompactSearchStrip({
    super.key,
    required this.pane,
    required this.state,
  });
  final int pane;
  final BrowserState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ExplorerStyle.of(context);
    final ctrl = ref.read(paneProvider(pane).notifier);
    final search = state.search;
    final texts = ExplorerStatusTexts.of(state);
    final status =
        search.error ??
        [
          ?texts.items,
          // Nothing to rest a pointer on, and it must not sound final.
          if (search.inSubfolders &&
              (search.truncated || search.hiddenNames > 0))
            ?texts.itemsHint,
        ].join('. ');
    final (word, act) = switch (search.status) {
      _ when !search.inSubfolders => ('', null),
      SearchScanStatus.scanning => ('Cancel', ctrl.cancelSearch),
      SearchScanStatus.cancelled => ('Search again', ctrl.retrySearch),
      SearchScanStatus.error => ('Try again', ctrl.retrySearch),
      _ => ('', null),
    };
    final text = barButtonText(context);
    final low = ExplorerCompactTopBar.takesAll(context);
    if (low && status.isEmpty && act == null) return const SizedBox.shrink();
    return Container(
      width: double.infinity,
      padding: EdgeInsets.symmetric(
        horizontal: Space.x3,
        vertical: low ? 2 : Space.x1,
      ),
      decoration: BoxDecoration(
        color: s.chrome,
        border: Border(bottom: BorderSide(color: s.c.border)),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: Space.x2,
        children: [
          if (!low) ExplorerCompactScope(pane: pane),
          if (status.isNotEmpty)
            Semantics(
              liveRegion: true,
              child: Text(
                status,
                style: TextStyle(
                  fontSize: 12,
                  color: search.error == null ? s.c.textMuted : s.c.error,
                ),
              ),
            ),
          if (act != null)
            TextButton(
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 48),
                visualDensity: VisualDensity.standard,
                textStyle: text,
              ),
              onPressed: act,
              child: Text(word),
            ),
        ],
      ),
    );
  }
}

/// What a search through the subfolders found, in rows for a finger: a tap
/// opens, and a long one or the button at the end shows the menu.
class ExplorerCompactResults extends StatelessWidget {
  const ExplorerCompactResults({
    super.key,
    required this.state,
    required this.controller,
    this.options = const LayoutOptions(),
    required this.artOf,
    required this.onOpen,
    required this.onMenu,
  });
  final BrowserState state;
  final ScrollController controller;
  final LayoutOptions options;
  final Widget Function(SearchHit hit) artOf;
  final void Function(SearchHit hit) onOpen;
  final void Function(SearchHit hit, Offset at) onMenu;

  @override
  Widget build(BuildContext context) {
    final hits = state.search.hits;
    final here = state.segments.lastOrNull ?? state.remote!.name;
    return ListView.builder(
      controller: controller,
      physics: const AlwaysScrollableScrollPhysics(),
      itemExtent: ExplorerCompactRow.heightOf(context),
      itemCount: hits.length,
      itemBuilder: (_, i) {
        final hit = hits[i];
        final file = hit.entry;
        return Row(
          key: ValueKey(hit.absPath),
          children: [
            Expanded(
              child: Semantics(
                button: true,
                child: GestureDetector(
                  onLongPressStart: (d) => onMenu(hit, d.globalPosition),
                  child: InkWell(
                    onTap: () => onOpen(hit),
                    child: Padding(
                      padding: const EdgeInsets.only(left: Space.x3),
                      child: ExplorerCompactRow(
                        file: file,
                        name: shownName(file, options),
                        art: state.isHidden(hit.parentPath, file)
                            ? Opacity(opacity: .5, child: artOf(hit))
                            : artOf(hit),
                        where: hit.relParent.isEmpty ? here : hit.relParent,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Builder(
              builder: (context) => ExplorerChromeButton(
                icon: FluentIcons.more_vertical_20_regular,
                tooltip: 'Menu of ${displayName(shownName(file, options))}',
                iconSize: 20,
                muted: true,
                onPressed: () {
                  final box = context.findRenderObject()! as RenderBox;
                  onMenu(hit, box.localToGlobal(Offset.zero));
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

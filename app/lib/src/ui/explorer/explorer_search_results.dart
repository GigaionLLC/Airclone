import 'dart:math' as math;

import '../../state/display_name.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../state/browser_controller.dart';
import '../../state/diagnostics.dart' show redactSensitive;
import '../../state/explorer_view.dart';
import '../../state/layout_options.dart';
import '../format.dart';
import '../layout_kit/drag.dart';
import '../layout_kit/text_size.dart';
import '../layout_kit/touch.dart';
import '../pane_drag.dart';
import '../theme/tokens.dart';
import 'explorer_file_area_details.dart';
import 'explorer_file_area_drag.dart';
import 'explorer_file_area_layout.dart';
import 'explorer_file_area_tile.dart';
import 'explorer_form.dart';
import 'explorer_style.dart';

/// What a search through the subfolders found, in the rows of Details with the
/// folder of each one beside its name; or why there is nothing to show.
///
/// There is no date: the search does not ask for them.
class ExplorerSearchResults extends StatefulWidget {
  const ExplorerSearchResults({
    super.key,
    required this.state,
    required this.controller,
    required this.rowHeight,
    this.options = const LayoutOptions(),
    required this.artOf,
    required this.active,
    required this.focused,
    required this.onSelect,
    required this.onOpen,
    required this.onMenu,
    this.onOpenBehind,
    this.onSort,
    this.onStop,
    this.onAgain,
  });

  final BrowserState state;
  final ScrollController controller;
  final double rowHeight;
  final LayoutOptions options;
  final Widget Function(SearchHit hit) artOf;

  /// See [ExplorerFileItem.active].
  final bool active;

  /// The keyboard is in the results.
  final bool focused;
  final void Function(SearchHit hit) onSelect;
  final void Function(SearchHit hit) onOpen;
  final void Function(SearchHit hit, Offset at) onMenu;

  /// A folder, in a tab behind this one.
  final void Function(SearchHit hit)? onOpenBehind;

  /// A click on a column title.
  final void Function(HitColumn by)? onSort;

  /// Null where another part of the window has the button.
  final VoidCallback? onStop;
  final VoidCallback? onAgain;

  /// Above the first row, as in the other views with columns.
  static const top = 4.0;

  @override
  State<ExplorerSearchResults> createState() => _ExplorerSearchResultsState();
}

class _ExplorerSearchResultsState extends State<ExplorerSearchResults> {
  String? _hover;
  SearchHit? _pressed;

  /// The folder the middle button went down on.
  SearchHit? _middle;

  /// The last click of a mouse, which a second one makes a double-click.
  (String, Duration, Offset)? _click;

  void _down(SearchHit hit, PointerDownEvent e) {
    _pressed = null;
    _middle = e.buttons == kMiddleMouseButton && hit.entry.isDir ? hit : null;
    if (touchesScreen(e.kind) || e.buttons != kPrimaryButton) return;
    _pressed = hit;
    final before = _click;
    if (before != null &&
        before.$1 == hit.absPath &&
        e.timeStamp - before.$2 <= kDoubleTapTimeout &&
        (e.position - before.$3).distance <= kDoubleTapSlop) {
      _click = null;
      _pressed = null;
      widget.onOpen(hit);
      return;
    }
    _click = (hit.absPath, e.timeStamp, e.position);
    widget.onSelect(hit);
  }

  PaneDragData? _drag() {
    final hit = _pressed;
    _pressed = _click = null;
    final remote = widget.state.remote;
    return hit == null || remote == null
        ? null
        : PaneDragData(remote, hit.parentPath, [hit.entry]);
  }

  String get _here =>
      widget.state.segments.lastOrNull ?? widget.state.remote!.name;

  static String _count(int n, String one, String many) =>
      n == 1 ? '1 $one' : '${groupedNumber(n)} $many';

  @override
  Widget build(BuildContext context) {
    final search = widget.state.search;
    final typed = widget.state.filter.trim().isNotEmpty;
    final Widget body = switch (search.status) {
      SearchScanStatus.idle => const SizedBox.expand(),
      SearchScanStatus.scanning => _message(
        'Searching $_here and every folder in it...',
        busy: true,
        button: 'Stop',
        onPressed: widget.onStop,
      ),
      SearchScanStatus.cancelled => _message(
        'The search was stopped.',
        button: 'Search again',
        onPressed: widget.onAgain,
      ),
      SearchScanStatus.error => _message(
        redactSensitive(search.error ?? 'The search failed.'),
        problem: true,
        button: 'Try again',
        onPressed: widget.onAgain,
      ),
      SearchScanStatus.done when !typed => _message(
        'Type to search ${_count(search.scanned, 'item', 'items')} in $_here '
        'and its subfolders.',
      ),
      SearchScanStatus.done when search.hits.isEmpty => _message(
        search.leftOut == 0
            ? 'No matches in subfolders.'
            : 'No matches in subfolders. '
                  '${_count(search.leftOut, 'hidden item is', 'hidden items are')} '
                  'not shown.',
      ),
      SearchScanStatus.done => _table(search.hits),
    };
    final done = search.status == SearchScanStatus.done;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (done && search.hiddenNames > 0)
          _notice(
            FluentIcons.lock_closed_20_regular,
            '${_count(search.hiddenNames, 'name', 'names')} could not be '
            'decrypted, so something may be missing here.',
          ),
        if (done && search.truncated)
          _notice(
            FluentIcons.info_20_regular,
            'Only the first ${groupedNumber(kSearchScanCap)} items were '
            'searched. Start from a smaller folder to see the rest.',
          ),
        Expanded(child: body),
      ],
    );
  }

  Widget _message(
    String text, {
    bool busy = false,
    bool problem = false,
    String? button,
    VoidCallback? onPressed,
  }) {
    final s = ExplorerStyle.of(context);
    return Align(
      alignment: Alignment.topCenter,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(Space.x5),
        child: Semantics(
          container: true,
          explicitChildNodes: true,
          liveRegion: true,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (busy) ...[
                const SizedBox.square(
                  dimension: 22,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(height: Space.x3),
              ],
              Text(
                text,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: problem ? s.c.error : s.c.textMuted,
                  fontSize: 12,
                ),
              ),
              if (button != null && onPressed != null) ...[
                const SizedBox(height: Space.x3),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(Radii.sm),
                    ),
                    minimumSize: Size(
                      80,
                      ExplorerSizing.of(context).touch ? 48 : 32,
                    ),
                    foregroundColor: s.c.text,
                    backgroundColor: s.field,
                    side: BorderSide(color: s.c.borderStrong),
                    textStyle: barButtonText(context),
                  ),
                  onPressed: onPressed,
                  child: Text(button),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _notice(IconData icon, String text) {
    final s = ExplorerStyle.of(context);
    return Container(
      color: s.c.warningBg,
      padding: const EdgeInsets.symmetric(
        horizontal: Space.x3,
        vertical: Space.x2,
      ),
      child: Row(
        children: [
          Icon(icon, size: 16, color: s.c.warning),
          const SizedBox(width: Space.x2),
          Expanded(
            child: Text(
              displayText(text),
              style: TextStyle(fontSize: 12, color: s.c.text),
            ),
          ),
        ],
      ),
    );
  }

  /// The widths of Name, Folder, and Type and Size where they fit.
  static ({double name, double folder, double? type, double? size}) _fit(
    double width,
    double text,
  ) {
    var room = ExplorerColumns.roomIn(width);
    double? take(double column, double least) {
      if (room - column < least) return null;
      room -= column;
      return column;
    }

    final size = take(ExplorerColumn.size.tight * text, 300 * text);
    final type = size == null
        ? null
        : take(ExplorerColumn.type.normal * text, 360 * text);
    final name = math.min(room * .5, 420 * text);
    return (
      name: name,
      folder: math.min(room - name, 640 * text),
      type: type,
      size: size,
    );
  }

  Widget _table(List<SearchHit> hits) {
    final s = ExplorerStyle.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        final w = _fit(box.maxWidth, textScaleOf(context));
        final columns = {
          ExplorerColumn.name: w.name,
          ExplorerColumn.type: ?w.type,
          ExplorerColumn.size: ?w.size,
        };
        Widget title(HitColumn by, String text, double width) {
          final order = widget.state.search.order;
          final up = order?.by == by ? order!.up : null;
          return SizedBox(
            width: width,
            child: Semantics(
              button: true,
              label: up == null ? text : '$text, sorted ${up ? 'up' : 'down'}',
              excludeSemantics: true,
              child: InkWell(
                onTap: widget.onSort == null ? null : () => widget.onSort!(by),
                canRequestFocus: false,
                hoverColor: s.hover,
                highlightColor: s.itemSelected,
                splashFactory: NoSplash.splashFactory,
                child: Stack(
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Text(
                          text,
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, color: s.c.textMuted),
                        ),
                      ),
                    ),
                    if (up != null)
                      Align(
                        alignment: Alignment.topCenter,
                        child: Icon(
                          up
                              ? FluentIcons.chevron_up_12_regular
                              : FluentIcons.chevron_down_12_regular,
                          size: 9,
                          color: s.c.textMuted,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              height: scaledHeight(
                context,
                ExplorerSizing.of(context).columnTitles,
              ),
              padding: const EdgeInsets.symmetric(
                horizontal: explorerDetailsInset,
              ),
              decoration: BoxDecoration(
                border: Border(bottom: BorderSide(color: s.c.border)),
              ),
              child: Row(
                children: [
                  title(HitColumn.name, ExplorerColumn.name.title, w.name),
                  title(HitColumn.folder, 'Folder', w.folder),
                  if (w.type case final width?)
                    title(HitColumn.type, ExplorerColumn.type.title, width),
                  if (w.size case final width?)
                    title(HitColumn.size, ExplorerColumn.size.title, width),
                ],
              ),
            ),
            Expanded(
              child: KitFilesDraggable(
                canStart: () => _pressed != null,
                start: _drag,
                picture: ExplorerDragPicture.new,
                child: Scrollbar(
                  controller: widget.controller,
                  thumbVisibility: true,
                  child: ScrollConfiguration(
                    behavior: ScrollConfiguration.of(
                      context,
                    ).copyWith(scrollbars: false),
                    child: ListView.builder(
                      controller: widget.controller,
                      padding: const EdgeInsets.fromLTRB(
                        explorerDetailsInset,
                        ExplorerSearchResults.top,
                        explorerDetailsInset,
                        28,
                      ),
                      itemExtent: widget.rowHeight,
                      itemCount: hits.length,
                      itemBuilder: (_, i) => Align(
                        key: ValueKey(hits[i].absPath),
                        alignment: Alignment.centerLeft,
                        child: SizedBox(
                          height: widget.rowHeight,
                          width:
                              w.name + w.folder + (w.type ?? 0) + (w.size ?? 0),
                          child: _row(hits[i], columns, w.folder),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _row(
    SearchHit hit,
    Map<ExplorerColumn, double> columns,
    double folder,
  ) {
    final path = hit.absPath;
    final selected = widget.state.search.isSelected(hit);
    return Listener(
      onPointerDown: (e) => _down(hit, e),
      onPointerUp: (_) {
        _pressed = null;
        if (_middle == hit) widget.onOpenBehind?.call(hit);
        _middle = null;
      },
      onPointerCancel: (_) => _pressed = _middle = null,
      child: MouseRegion(
        onEnter: (_) => setState(() => _hover = path),
        onExit: (_) => _hover == path ? setState(() => _hover = null) : null,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onSecondaryTapUp: (d) => widget.onMenu(hit, d.globalPosition),
          child: GestureDetector(
            excludeFromSemantics: true,
            supportedDevices: touchDevices,
            onTap: () => selected ? widget.onOpen(hit) : widget.onSelect(hit),
            onLongPressStart: (d) => widget.onMenu(hit, d.globalPosition),
            child: ExplorerFileItem(
              file: hit.entry,
              view: ExplorerView.details,
              art: widget.artOf(hit),
              name: shownName(hit.entry, widget.options),
              hidden: widget.state.isHidden(hit.parentPath, hit.entry),
              columns: columns,
              folder: hit.relParent.isEmpty ? _here : hit.relParent,
              folderWidth: folder,
              selected: selected,
              onKeyboard: selected && widget.focused,
              hovered: _hover == path,
              active: widget.active,
              onSelect: () => widget.onSelect(hit),
              onOpen: () => widget.onOpen(hit),
            ),
          ),
        ),
      ),
    );
  }
}

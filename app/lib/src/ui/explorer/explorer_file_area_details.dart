import 'dart:math' as math;

import 'package:airclone_rc/airclone_rc.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../../state/system_dates.dart';
import '../commands/app_commands.dart' show CommandMark;
import '../layout_kit/menu_panel.dart';
import '../layout_kit/text_size.dart';
import '../layout_kit/touch.dart';
import 'explorer_columns.dart';
import 'explorer_file_area_layout.dart';
import 'explorer_form.dart';
import 'explorer_menu.dart';
import 'explorer_style.dart';

export 'explorer_columns.dart';

const _pad = 8.0; // inside each cell
const _icon = 16.0;
const _iconGap = 8.0;

/// The Size column: whole KB, rounded up.
String explorerKb(int bytes) {
  final kb = '${(bytes / 1024).ceil()}';
  return '${kb.replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',')} KB';
}

/// [time] as the system writes a short date and time.
String explorerDate(BuildContext context, DateTime? time) => time == null
    ? ''
    : systemDateTime(
        time.toLocal(),
        locale: View.of(context).platformDispatcher.locale,
        use24: MediaQuery.alwaysUse24HourFormatOf(context),
      );

double explorerTextWidth(BuildContext context, String text) {
  final p = TextPainter(
    text: TextSpan(
      text: text,
      style: DefaultTextStyle.of(
        context,
      ).style.merge(const TextStyle(fontSize: 12)),
    ),
    textDirection: TextDirection.ltr,
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 1,
  )..layout();
  final width = p.width;
  p.dispose();
  return width;
}

/// Where the text of a name ends, from the left edge of the rows.
double explorerNameEnd(BuildContext context, String name, double column) =>
    explorerDetailsInset +
    math.min(
      column,
      _pad + _icon + _iconGap + explorerTextWidth(context, name) + 6,
    );

/// Column titles: click to sort, drag an edge to size, double-click an edge to
/// fit the contents, right-click for a menu. [scroll] moves them along with the rows.
class ExplorerDetailsHeader extends StatefulWidget {
  const ExplorerDetailsHeader({
    super.key,
    required this.files,
    required this.columns,
    required this.width,
    required this.scroll,
    required this.sorted,
    required this.ascending,
    required this.onSort,
    required this.onResized,
    this.indentOf,
    this.nameOf,
    this.allChecked = false,
    this.onCheckAll,
  });

  final List<RcloneFile> files;

  /// What comes before the icon of file [i] in Name: in a tree, its level.
  final double Function(int i)? indentOf;

  /// What the rows show of a name; all of it when null.
  final String Function(RcloneFile file)? nameOf;
  final ExplorerColumns columns;

  /// Of the pane, not of the columns.
  final double width;
  final ScrollController scroll;
  final ExplorerColumn sorted;
  final bool ascending;
  final void Function(ExplorerColumn column) onSort;
  final VoidCallback onResized;

  /// What the box before Name says: every item is selected, none is, or (null)
  /// some are.
  final bool? allChecked;

  /// A click on that box. Without this there is none.
  final VoidCallback? onCheckAll;

  @override
  State<ExplorerDetailsHeader> createState() => _ExplorerDetailsHeaderState();
}

class _ExplorerDetailsHeaderState extends State<ExplorerDetailsHeader> {
  ExplorerColumn? _hotEdge;
  bool _sizing = false;
  double _width = 0;

  double get _room => ExplorerColumns.roomIn(widget.width);

  void _resize(ExplorerColumn c, double width) {
    widget.columns.resize(c, width, _room);
    widget.onResized();
  }

  void _fit(List<ExplorerColumn> columns) {
    for (final c in columns) {
      _resize(c, _widthFor(c));
    }
    widget.columns.save();
  }

  double _widthFor(ExplorerColumn c) {
    var widest = explorerTextWidth(context, c.title);
    // Enough rows to be right in practice, few enough to stay instant.
    for (final (i, f) in widget.files.take(2000).indexed) {
      final (before, text) = c == ExplorerColumn.name
          ? (widget.indentOf?.call(i) ?? 0.0, widget.nameOf?.call(f) ?? f.name)
          : (0.0, c.textOf(context, f));
      widest = math.max(widest, before + explorerTextWidth(context, text));
    }
    final extra = c == ExplorerColumn.name ? _icon + _iconGap : 0;
    return (widest + extra + 2 * _pad + 6).ceilToDouble();
  }

  /// The column at [x] of the titles as they are on screen, or null beside them.
  ExplorerColumn? _columnAt(double x) {
    var edge =
        explorerDetailsInset -
        (widget.scroll.hasClients ? widget.scroll.offset : 0);
    if (x < edge) return null;
    for (final MapEntry(:key, :value) in widget.columns.fit(_room).entries) {
      if (x < (edge += value)) return key;
    }
    return null;
  }

  void _menu(Offset local, Offset global) {
    final here = _columnAt(local.dx);
    final columns = widget.columns;
    // The titles can be gone while the menu is open.
    void run(VoidCallback act) => mounted ? act() : null;
    showExplorerMenu(context, global, [
      if (here != null)
        KitMenuItem(
          label: 'Size column to fit',
          onSelected: () => run(() => _fit([here])),
        ),
      KitMenuItem(
        label: 'Size all columns to fit',
        onSelected: () => run(
          () => _fit(ExplorerColumn.values.where(columns.isShown).toList()),
        ),
      ),
      const KitMenuSeparator(),
      for (final c in ExplorerColumn.values)
        KitMenuItem(
          label: c.title,
          mark: CommandMark.check,
          on: columns.isShown(c),
          blocked: c == ExplorerColumn.name ? 'Names always show' : null,
          onSelected: () => run(() {
            columns
              ..show(c, !columns.isShown(c))
              ..save();
            widget.onResized();
          }),
        ),
    ]);
  }

  Widget _title(ExplorerStyle s, ExplorerColumn c, double width) {
    final sorted = widget.sorted == c;
    return SizedBox(
      width: width,
      child: Semantics(
        button: true,
        label: sorted
            ? '${c.title}, sorted ${widget.ascending ? 'up' : 'down'}'
            : c.title,
        excludeSemantics: true,
        child: InkWell(
          onTap: () => widget.onSort(c),
          canRequestFocus: false,
          hoverColor: s.hover,
          highlightColor: s.itemSelected,
          splashFactory: NoSplash.splashFactory,
          child: Stack(
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: EdgeInsets.only(
                    left: c == ExplorerColumn.name && widget.onCheckAll != null
                        ? _pad + _icon + _iconGap
                        : _pad,
                    right: _pad,
                  ),
                  child: Text(
                    c.title,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: s.c.textMuted),
                  ),
                ),
              ),
              if (sorted)
                Align(
                  alignment: Alignment.topCenter,
                  child: Icon(
                    widget.ascending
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

  Widget _checkAll(ExplorerStyle s) => Semantics(
    container: true,
    checked: widget.allChecked ?? false,
    mixed: widget.allChecked == null,
    label: 'Select all',
    onTap: widget.onCheckAll,
    excludeSemantics: true,
    child: GestureDetector(
      key: const ValueKey('explorer check all'),
      behavior: HitTestBehavior.opaque,
      onTap: widget.onCheckAll,
      child: Icon(
        switch (widget.allChecked) {
          true => FluentIcons.checkbox_checked_16_filled,
          false => FluentIcons.checkbox_unchecked_16_regular,
          null => FluentIcons.checkbox_indeterminate_16_regular,
        },
        size: _icon,
        color: widget.allChecked == false ? s.c.textMuted : s.c.primary,
      ),
    ),
  );

  Widget _edge(ExplorerStyle s, ExplorerColumn c, double at, double width) {
    final hot = _hotEdge == c;
    final grip = math.max(8.0, ExplorerSizing.of(context).grip);
    return Positioned(
      left: at - grip / 2,
      top: 0,
      bottom: 0,
      width: grip,
      child: MouseRegion(
        cursor: SystemMouseCursors.resizeColumn,
        onEnter: (_) => setState(() => _hotEdge = c),
        onExit: (_) {
          if (!_sizing) setState(() => _hotEdge = null);
        },
        child: GestureDetector(
          key: ValueKey('explorer column edge ${c.name}'),
          behavior: HitTestBehavior.opaque,
          dragStartBehavior: DragStartBehavior.down,
          onDoubleTap: () => _fit([c]),
          onHorizontalDragStart: (_) {
            _sizing = true;
            _width = width;
          },
          onHorizontalDragUpdate: (d) => _resize(c, _width += d.delta.dx),
          onHorizontalDragEnd: (_) {
            widget.columns.save();
            setState(() {
              _sizing = false;
              _hotEdge = null;
            });
          },
          child: Center(
            child: Container(
              width: hot ? 2 : 1,
              color: hot ? s.c.primary : s.c.border,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = ExplorerStyle.of(context);
    final shown = widget.columns.fit(_room);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onSecondaryTapUp: (d) => _menu(d.localPosition, d.globalPosition),
      child: GestureDetector(
        supportedDevices: touchDevices,
        excludeFromSemantics: true,
        onLongPressStart: (d) => _menu(d.localPosition, d.globalPosition),
        child: _titles(s, shown),
      ),
    );
  }

  Widget _titles(ExplorerStyle s, Map<ExplorerColumn, double> shown) {
    var at = explorerDetailsInset;
    return Container(
      height: scaledHeight(context, ExplorerSizing.of(context).columnTitles),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: s.c.border)),
      ),
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
        child: SingleChildScrollView(
          controller: widget.scroll,
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: widget.columns.rowsWidth(widget.width),
            child: Stack(
              children: [
                Positioned.fill(
                  left: explorerDetailsInset,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final MapEntry(:key, :value) in shown.entries)
                        _title(s, key, value),
                    ],
                  ),
                ),
                if (widget.onCheckAll != null)
                  Positioned(
                    left: explorerDetailsInset,
                    top: 0,
                    bottom: 0,
                    width: _pad + _icon + _iconGap / 2,
                    child: _checkAll(s),
                  ),
                for (final MapEntry(:key, :value) in shown.entries)
                  _edge(s, key, at += value, value),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

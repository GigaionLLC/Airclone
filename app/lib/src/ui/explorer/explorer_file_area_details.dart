import 'dart:math' as math;

import 'package:airclone_rc/airclone_rc.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/file_type_label.dart';
import '../layout_kit/text_size.dart';
import 'explorer_file_area_layout.dart';
import 'explorer_form.dart';
import 'explorer_style.dart';

const _pad = 8.0; // inside each cell
const _icon = 16.0;
const _iconGap = 8.0;

/// The columns of the Details view.
enum ExplorerColumn {
  name('Name', least: 140),
  modified('Date modified', normal: 160, tight: 140, least: 80),
  type('Type', normal: 130, tight: 110, least: 70),
  size('Size', normal: 96, tight: 84, least: 60);

  const ExplorerColumn(
    this.title, {
    this.normal = 0,
    this.tight = 0,
    required this.least,
  });

  final String title;

  /// Until the user sizes a column: its width, and its width in a pane too
  /// narrow for that, where a whole date, type or size still fits.
  final double normal;
  final double tight;
  final double least;

  String textOf(BuildContext context, RcloneFile f) => switch (this) {
    name => f.name,
    modified => explorerDate(context, f.modTime),
    type => fileTypeLabel(f),
    size => f.isDir || f.size < 0 ? '' : explorerKb(f.size),
  };
}

/// The Size column: whole KB, rounded up.
String explorerKb(int bytes) {
  final kb = '${(bytes / 1024).ceil()}';
  return '${kb.replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',')} KB';
}

/// A date and time the way the system writes them, as far as Flutter knows: the
/// order of the date comes from the app's [MaterialLocalizations], and whether
/// hours go to 12 or 24 from the system's own setting.
String explorerDate(BuildContext context, DateTime? time) {
  if (time == null) return '';
  final at = time.toLocal();
  final words = MaterialLocalizations.of(context);
  final clock = words.formatTimeOfDay(
    TimeOfDay.fromDateTime(at),
    alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
  );
  return '${explorerShortDate(words.formatCompactDate(at))} $clock';
}

/// [date] without the zeros in front of its day and month: 1/5/2026. A date that
/// starts with the year keeps them, as in 2026-01-05.
String explorerShortDate(String date) => RegExp(r'^\d{4}').hasMatch(date)
    ? date
    : date.replaceAllMapped(RegExp(r'\b0(\d)\b'), (m) => m[1]!);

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

/// Column widths of one pane. All columns always show; when they need more than
/// the pane is wide, the view scrolls sideways.
class ExplorerColumns {
  static const _most = 1600.0;

  /// Until someone sizes a column, Name takes the room up to here, and the
  /// others give way before Name gets narrower than [_easyName].
  static const _mostName = 420.0;
  static const _easyName = 180.0;

  final Map<ExplorerColumn, double> _set = {};

  /// How much larger than normal the text is. Until someone sizes a column, all
  /// of them grow with it as far as the pane has room.
  double textScale = 1;

  static double _scaled(double width, double by) =>
      width == 0 ? 0 : 2 * _pad + (width - 2 * _pad) * by;

  static double _sum(Iterable<double> widths) =>
      widths.fold(0, (a, b) => a + b);

  /// Widths in order, for a pane with [room] for them.
  Map<ExplorerColumn, double> fit(double room) {
    const columns = ExplorerColumn.values;
    if (_set.isNotEmpty) return {for (final c in columns) c: _set[c]!};
    if (textScale > 1) {
      final words = columns.where((c) => c.normal > 0);
      final grows = _sum(words.map((c) => c.normal - 2 * _pad));
      final spare = room - _easyName - _sum(words.map((c) => c.normal));
      final by = (1 + spare / grows).clamp(1.0, textScale);
      if (by > 1) {
        final widths = {for (final c in columns) c: _scaled(c.normal, by)};
        widths[ExplorerColumn.name] = (room - _sum(widths.values)).clamp(
          _easyName,
          _mostName * by,
        );
        return widths;
      }
    }
    final normal = _sum(columns.map((c) => c.normal));
    final spare = normal - _sum(columns.map((c) => c.tight));
    final squeeze = ((_easyName + normal - room) / spare).clamp(0.0, 1.0);
    final widths = {
      for (final c in columns) c: c.normal - (c.normal - c.tight) * squeeze,
    };
    final rest = _sum(widths.values);
    const name = ExplorerColumn.name;
    widths[name] = (room - rest).clamp(name.least, _mostName);
    return widths;
  }

  void resize(ExplorerColumn column, double width, double room) {
    // From the first resize on every width is exact, so an edge stays under
    // the pointer.
    if (_set.isEmpty) _set.addAll(fit(room));
    _set[column] = width.clamp(column.least, _most);
  }

  static double roomIn(double width) =>
      math.max(0, width - 2 * explorerDetailsInset);

  /// How wide the rows are, blank edges included, in a pane [width] wide.
  double rowsWidth(double width) => math.max(
    width,
    _sum(fit(roomIn(width)).values) + 2 * explorerDetailsInset,
  );
}

/// Kept while a pane shows another tab or view.
final explorerColumnsProvider = Provider.family<ExplorerColumns, int>(
  (ref, pane) => ExplorerColumns(),
);

/// Column titles: click to sort, drag an edge to size, double-click an edge to
/// fit the contents. [scroll] moves them along with the rows.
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
    this.allChecked = false,
    this.onCheckAll,
  });

  final List<RcloneFile> files;

  /// What comes before the icon of file [i] in Name: in a tree, its level.
  final double Function(int i)? indentOf;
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

  void _fit(ExplorerColumn c) {
    var widest = explorerTextWidth(context, c.title);
    // Enough rows to be right in practice, few enough to stay instant.
    for (final (i, f) in widget.files.take(2000).indexed) {
      final before = c == ExplorerColumn.name
          ? widget.indentOf?.call(i) ?? 0.0
          : 0.0;
      widest = math.max(
        widest,
        before + explorerTextWidth(context, c.textOf(context, f)),
      );
    }
    final extra = c == ExplorerColumn.name ? _icon + _iconGap : 0;
    _resize(c, (widest + extra + 2 * _pad + 6).ceilToDouble());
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
          onDoubleTap: () => _fit(c),
          onHorizontalDragStart: (_) {
            _sizing = true;
            _width = width;
          },
          onHorizontalDragUpdate: (d) => _resize(c, _width += d.delta.dx),
          onHorizontalDragEnd: (_) => setState(() {
            _sizing = false;
            _hotEdge = null;
          }),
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

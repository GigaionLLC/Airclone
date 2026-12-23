import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../state/app_layout.dart' show layoutPreferencesProvider;
import '../commands/command.dart' show CommandMark;
import '../layout_kit/menu.dart';
import '../layout_kit/text_size.dart';
import 'mac_icons.dart';
import 'mac_menu.dart';
import 'mac_style.dart';

/// The columns of the list and of the search results, in their order.
enum MacListColumn {
  name('Name', MacSizes.nameColumnLeast, MacSizes.nameColumnLeast),
  where('Where', MacSizes.whereColumn, 110),
  modified('Date Modified', MacSizes.dateColumn, 104),
  size('Size', MacSizes.sizeColumn, 70),
  kind('Kind', MacSizes.kindColumn, 90);

  const MacListColumn(this.title, this.width, this.least);
  final String title;

  /// Until the user makes it another one, at the normal text size.
  final double width;

  /// How far it gives way in a narrow pane while the user has not sized it.
  final double least;

  static const list = [name, modified, size, kind];

  /// A search asks for no dates.
  static const results = [name, where, size, kind];
}

/// How wide the user made the columns, and which ones they hid: one choice for
/// every folder.
@immutable
class MacListColumns {
  const MacListColumns({this.widths = const {}, this.hidden = const {}});

  /// Only those that were changed. A name without one takes the room that is
  /// left.
  final Map<MacListColumn, double> widths;
  final Set<MacListColumn> hidden;

  /// The columns of [shown] in a view with [room] for them. The titles and the
  /// rows both go by this.
  Map<MacListColumn, double> fit(
    double room,
    List<MacListColumn> shown, {
    double textScale = 1,
  }) {
    final of = {
      for (final c in shown)
        if (c == MacListColumn.name || !hidden.contains(c))
          c: (widths[c] ?? c.width) * textScale,
    };
    final over = of.values.fold(-room, (a, b) => a + b);
    double give(MacListColumn c) =>
        widths[c] == null ? (c.width - c.least) * textScale : 0;
    final most = of.keys.fold(0.0, (sum, c) => sum + give(c));
    if (over > 0 && most > 0) {
      final part = min(1.0, over / most);
      of.updateAll((c, width) => width - give(c) * part);
    }
    if (widths[MacListColumn.name] == null) {
      final others = of.values.skip(1).fold(0.0, (a, b) => a + b);
      of[MacListColumn.name] = max(of[MacListColumn.name]!, room - others);
    }
    return of;
  }

  Map<String, dynamic> toJson() => {
    'widths': {for (final e in widths.entries) e.key.name: e.value},
    'hidden': [for (final c in hidden) c.name],
  };

  static MacListColumns fromJson(Map<String, dynamic> j) {
    final names = MacListColumn.values.asNameMap();
    return MacListColumns(
      widths: {
        for (final e in (j['widths'] as Map? ?? const {}).entries)
          if (names[e.key] case final c? when e.value is num)
            c: (e.value as num).toDouble().clamp(
              MacSizes.listColumnLeast,
              MacSizes.listColumnMost,
            ),
      },
      hidden: {
        for (final name in j['hidden'] as List? ?? const [])
          if (names[name] case final c? when c != MacListColumn.name) c,
      },
    );
  }
}

final macListColumnsProvider =
    NotifierProvider<MacListColumnsController, MacListColumns>(
      MacListColumnsController.new,
    );

class MacListColumnsController extends Notifier<MacListColumns> {
  static const _key = 'mac_list_columns_v1';

  /// Something was chosen before the saved choice came in.
  bool _chosen = false;

  @override
  MacListColumns build() {
    if (ref.read(layoutPreferencesProvider) case final p?) return _read(p);
    unawaited(_load());
    return const MacListColumns();
  }

  static MacListColumns _read(SharedPreferences p) {
    try {
      return MacListColumns.fromJson(
        jsonDecode(p.getString(_key)!) as Map<String, dynamic>,
      );
    } catch (_) {
      // Unreadable is the same as none.
      return const MacListColumns();
    }
  }

  Future<void> _load() async {
    try {
      final saved = _read(await SharedPreferences.getInstance());
      if (!_chosen) state = saved;
    } catch (_) {
      // The normal widths.
    }
  }

  /// [width] is at the normal text size. Not [save]d while it is dragged.
  void setWidth(MacListColumn column, double width, {bool save = true}) {
    final least = column == MacListColumn.name
        ? MacSizes.nameColumnLeast
        : MacSizes.listColumnLeast;
    _put(
      MacListColumns(
        widths: {
          ...state.widths,
          column: width.clamp(least, MacSizes.listColumnMost),
        },
        hidden: state.hidden,
      ),
      save: save,
    );
  }

  void toggle(MacListColumn column) {
    if (column == MacListColumn.name) return;
    _put(
      MacListColumns(
        widths: state.widths,
        hidden: state.hidden.contains(column)
            ? ({...state.hidden}..remove(column))
            : {...state.hidden, column},
      ),
    );
  }

  void _put(MacListColumns next, {bool save = true}) {
    _chosen = true;
    state = next;
    if (save) unawaited(this.save());
  }

  Future<void> save() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_key, jsonEncode(state.toJson()));
    } catch (_) {
      // Best effort: it still holds for this run of the app.
    }
  }
}

/// The titles above a list. A click sorts and another one turns that round, an
/// edge can be dragged or double-clicked to fit, and a right-click has the
/// columns to show.
class MacListHeader extends ConsumerWidget {
  const MacListHeader({
    super.key,
    required this.columns,
    required this.all,
    required this.sorted,
    required this.ascending,
    required this.onSort,
    required this.widest,
  });

  /// Those that are shown, as wide as the rows have them.
  final Map<MacListColumn, double> columns;

  /// Those there could be.
  final List<MacListColumn> all;
  final MacListColumn? sorted;
  final bool ascending;

  /// Null for a column the rows cannot be sorted by.
  final VoidCallback? Function(MacListColumn column) onSort;

  /// How wide a column has to be for what is in it.
  final double Function(MacListColumn column) widest;

  void _menu(BuildContext context, WidgetRef ref, Offset at) {
    final hidden = ref.read(macListColumnsProvider).hidden;
    unawaited(
      showMacMenuRows(context, [
        for (final c in all)
          if (c != MacListColumn.name)
            KitMenuItem(
              label: c.title,
              mark: CommandMark.check,
              on: !hidden.contains(c),
              onSelected: () =>
                  ref.read(macListColumnsProvider.notifier).toggle(c),
            ),
      ], at: at),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = MacStyle.of(context);
    final grip = s.size.grip;
    final edges = <(MacListColumn, double)>[];
    var x = MacSizes.listInset;
    for (final MapEntry(key: c, value: width) in columns.entries) {
      edges.add((c, x += width));
    }
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onSecondaryTapUp: (d) => _menu(context, ref, d.globalPosition),
      // The titles in it speak for themselves.
      excludeFromSemantics: s.size.input == MacInput.touch,
      onLongPressStart: s.size.input == MacInput.touch
          ? (d) => _menu(context, ref, d.globalPosition)
          : null,
      child: Container(
        height: s.size.listHeader,
        decoration: BoxDecoration(
          color: s.toolbar,
          border: Border(bottom: BorderSide(color: s.line)),
        ),
        child: Stack(
          children: [
            Positioned.fill(
              left: MacSizes.listInset,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final MapEntry(key: c, value: width) in columns.entries)
                    SizedBox(width: width, child: _title(context, s, c)),
                ],
              ),
            ),
            for (final (c, edge) in edges)
              Positioned(
                left: edge - grip / 2,
                width: grip,
                top: 0,
                bottom: 0,
                // Fingers would take one for a title. The columns fit themselves.
                child: IgnorePointer(
                  ignoring: s.size.input == MacInput.touch,
                  child: _Grip(
                    column: c,
                    width: columns[c]!,
                    line: s.barLine,
                    widest: () => widest(c),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _title(BuildContext context, MacStyle s, MacListColumn c) {
    final on = c == sorted;
    final sort = onSort(c);
    final start = c == MacListColumn.name
        ? MacSizes.arrowRoom + MacSizes.listCellPadding
        : MacSizes.listCellPadding;
    return Semantics(
      button: sort != null,
      header: true,
      label: !on ? c.title : '${c.title}, sorted ${ascending ? 'up' : 'down'}',
      onTap: sort,
      child: ExcludeSemantics(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: sort,
          child: Padding(
            padding: EdgeInsets.only(
              left: start,
              right: MacSizes.listCellPadding,
            ),
            child: Row(
              mainAxisAlignment: c == MacListColumn.size
                  ? MainAxisAlignment.end
                  : MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Text(
                    c.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: s.text(
                      11,
                      color: on ? s.name : s.detail,
                      weight: on ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                ),
                if (on)
                  Padding(
                    padding: const EdgeInsets.only(left: 2),
                    child: MacIcon(
                      ascending ? Glyph.chevronUp : Glyph.chevronDown,
                      size: MacSizes.sortIcon,
                      color: s.name,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The edge after a column.
class _Grip extends ConsumerStatefulWidget {
  const _Grip({
    required this.column,
    required this.width,
    required this.line,
    required this.widest,
  });
  final MacListColumn column;
  final double width;
  final Color line;
  final double Function() widest;

  @override
  ConsumerState<_Grip> createState() => _GripState();
}

class _GripState extends ConsumerState<_Grip> {
  double _from = 0;
  double _at = 0;
  Duration? _last;

  void _set(double width, {bool save = true}) => ref
      .read(macListColumnsProvider.notifier)
      .setWidth(widget.column, width / textScaleOf(context), save: save);

  void _down(PointerDownEvent e) {
    if (e.buttons != kPrimaryButton) return;
    final last = _last;
    _last = e.timeStamp;
    if (last != null && e.timeStamp - last <= kDoubleTapTimeout) {
      _last = null;
      _set(widget.widest());
    }
  }

  @override
  Widget build(BuildContext context) => Semantics(
    slider: true,
    label: 'Width of ${widget.column.title}',
    value: '${widget.width.round()}',
    increasedValue: '${widget.width.round() + 20}',
    decreasedValue: '${widget.width.round() - 20}',
    onIncrease: () => _set(widget.width + 20),
    onDecrease: () => _set(widget.width - 20),
    child: MouseRegion(
      cursor: SystemMouseCursors.resizeColumn,
      child: Listener(
        // Not a double-tap recognizer, which would hold up every drag.
        onPointerDown: _down,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          dragStartBehavior: DragStartBehavior.down,
          onHorizontalDragStart: (d) {
            _from = widget.width;
            _at = d.globalPosition.dx;
          },
          onHorizontalDragUpdate: (d) =>
              _set(_from + d.globalPosition.dx - _at, save: false),
          onHorizontalDragEnd: (_) =>
              unawaited(ref.read(macListColumnsProvider.notifier).save()),
          child: Center(
            child: SizedBox(
              width: 1,
              height: 14,
              child: ColoredBox(color: widget.line),
            ),
          ),
        ),
      ),
    ),
  );
}

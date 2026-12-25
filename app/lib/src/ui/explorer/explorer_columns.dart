/// The columns of the Details view: which there are, and how wide.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../state/app_layout.dart' show layoutPreferencesProvider;
import '../../state/file_type_label.dart';
import 'explorer_file_area_details.dart' show explorerDate, explorerKb;
import 'explorer_file_area_layout.dart';

const _pad = 8.0; // inside each cell

/// The columns of the Details view.
///
/// Stored by [name], so renaming a value loses what is saved for it.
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

/// What the user made of the columns, for every folder and both panes.
@immutable
class ExplorerColumnChoice {
  const ExplorerColumnChoice({this.widths = const {}, this.hidden = const {}});

  /// Of every column from the first time one is sized; empty until then.
  final Map<ExplorerColumn, double> widths;

  /// Never Name.
  final Set<ExplorerColumn> hidden;

  Map<String, dynamic> toJson() => {
    'widths': {for (final e in widths.entries) e.key.name: e.value},
    'hidden': [for (final c in hidden) c.name],
  };

  static ExplorerColumnChoice fromJson(Map<String, dynamic> j) {
    final columns = ExplorerColumn.values.asNameMap();
    return ExplorerColumnChoice(
      widths: {
        if (j['widths'] case final Map<String, dynamic> saved)
          for (final MapEntry(:key, :value) in saved.entries)
            if ((columns[key], value) case (final c?, final num width))
              c: width.toDouble().clamp(c.least, ExplorerColumns.most),
      },
      hidden: {
        if (j['hidden'] case final List<dynamic> saved)
          for (final key in saved)
            if (columns[key] case final c? when c != ExplorerColumn.name) c,
      },
    );
  }
}

final explorerColumnChoiceProvider =
    NotifierProvider<ExplorerColumnChoices, ExplorerColumnChoice>(
      ExplorerColumnChoices.new,
    );

class ExplorerColumnChoices extends Notifier<ExplorerColumnChoice> {
  static const _key = 'explorer_columns_v1';

  /// Something was chosen before the saved choice came in, which is then old.
  bool _chosen = false;

  @override
  ExplorerColumnChoice build() {
    final p = ref.read(layoutPreferencesProvider);
    if (p != null) return _read(p) ?? const ExplorerColumnChoice();
    unawaited(_load());
    return const ExplorerColumnChoice();
  }

  static ExplorerColumnChoice? _read(SharedPreferences p) {
    try {
      final raw = p.getString(_key);
      return raw == null
          ? null
          : ExplorerColumnChoice.fromJson(
              jsonDecode(raw) as Map<String, dynamic>,
            );
    } catch (_) {
      // An unreadable value is the same as none.
      return null;
    }
  }

  Future<void> _load() async {
    try {
      final saved = _read(await SharedPreferences.getInstance());
      if (saved != null && !_chosen) state = saved;
    } catch (_) {
      // The normal columns hold.
    }
  }

  ExplorerColumnChoice get now => state;

  set now(ExplorerColumnChoice to) {
    _chosen = true;
    state = to;
  }

  Future<void> save() async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_key, jsonEncode(state.toJson()));
    } catch (_) {
      // Best effort: the choice still holds for this run of the app.
    }
  }
}

/// Column widths in one pane. When the columns need more than the pane is wide,
/// the view scrolls sideways.
class ExplorerColumns {
  /// Without a [store] it keeps the choice to itself.
  ExplorerColumns([this._store]);
  final ExplorerColumnChoices? _store;
  ExplorerColumnChoice _own = const ExplorerColumnChoice();

  ExplorerColumnChoice get _choice => _store?.now ?? _own;
  set _choice(ExplorerColumnChoice to) =>
      _store == null ? _own = to : _store.now = to;

  static const most = 1600.0;

  /// Until someone sizes a column, Name takes the room up to here, and the
  /// others give way before Name gets narrower than [_easyName]. After that,
  /// Type gets room for a long one, such as "Markdown document".
  static const _mostName = 420.0;
  static const _easyName = 180.0;
  static const _mostType = 200.0;

  /// A row gets no wider by that: the file area ends it at 1600.
  static const _widestRow = 1600 - 2 * explorerDetailsInset;

  /// How much larger than normal the text is. Until someone sizes a column, all
  /// of them grow with it as far as the pane has room.
  double textScale = 1;

  /// A finger has a button for the menu in Name, and slides the rest into sight.
  bool touch = false;
  static const _touchName = 230.0;

  static double _scaled(double width, double by) =>
      width == 0 ? 0 : 2 * _pad + (width - 2 * _pad) * by;

  static double _sum(Iterable<double> widths) =>
      widths.fold(0, (a, b) => a + b);

  bool isShown(ExplorerColumn column) => !_choice.hidden.contains(column);

  /// Shows or hides [column]. Name always stays.
  void show(ExplorerColumn column, bool shown) {
    if (column == ExplorerColumn.name) return;
    final hidden = {..._choice.hidden};
    shown ? hidden.remove(column) : hidden.add(column);
    _choice = ExplorerColumnChoice(widths: _choice.widths, hidden: hidden);
  }

  /// Widths of the columns that show, in order, for a pane with [room] for them.
  Map<ExplorerColumn, double> fit(double room) {
    final columns = ExplorerColumn.values.where(isShown).toList();
    final easyName = touch ? _touchName : _easyName;
    final set = _choice.widths;
    if (set.isNotEmpty) {
      return {
        for (final c in columns)
          c: set[c] ?? math.max(c.least, _scaled(c.normal, textScale)),
      };
    }
    if (textScale > 1) {
      final words = columns.where((c) => c.normal > 0);
      final grows = _sum(words.map((c) => c.normal - 2 * _pad));
      final spare = room - easyName - _sum(words.map((c) => c.normal));
      final by = grows == 0
          ? textScale
          : (1 + spare / grows).clamp(1.0, textScale);
      if (by > 1) {
        final widths = {for (final c in columns) c: _scaled(c.normal, by)};
        widths[ExplorerColumn.name] = (room - _sum(widths.values)).clamp(
          easyName,
          _mostName * by,
        );
        return _roomyType(widths, room, _mostType * by);
      }
    }
    final normal = _sum(columns.map((c) => c.normal));
    final spare = normal - _sum(columns.map((c) => c.tight));
    final squeeze = spare == 0
        ? 0.0
        : ((easyName + normal - room) / spare).clamp(0.0, 1.0);
    final widths = {
      for (final c in columns) c: c.normal - (c.normal - c.tight) * squeeze,
    };
    final rest = _sum(widths.values);
    const name = ExplorerColumn.name;
    widths[name] = (room - rest).clamp(
      touch ? _touchName : name.least,
      _mostName,
    );
    return _roomyType(widths, room, _mostType);
  }

  static Map<ExplorerColumn, double> _roomyType(
    Map<ExplorerColumn, double> widths,
    double room,
    double most,
  ) {
    final type = widths[ExplorerColumn.type];
    final free = math.min(room, _widestRow) - _sum(widths.values);
    if (type != null && free > 0) {
      widths[ExplorerColumn.type] = math.max(type, math.min(type + free, most));
    }
    return widths;
  }

  void resize(ExplorerColumn column, double width, double room) {
    // From the first resize on every width is exact, so an edge stays under
    // the pointer.
    final widths = {..._choice.widths.isEmpty ? fit(room) : _choice.widths};
    widths[column] = width.clamp(column.least, most);
    _choice = ExplorerColumnChoice(widths: widths, hidden: _choice.hidden);
  }

  /// For the next start of the app. While an edge is dragged there is nothing to
  /// keep yet.
  void save() => unawaited(_store?.save());

  static double roomIn(double width) =>
      math.max(0, width - 2 * explorerDetailsInset);

  /// How wide the rows are, blank edges included, in a pane [width] wide.
  double rowsWidth(double width) => math.max(
    width,
    _sum(fit(roomIn(width)).values) + 2 * explorerDetailsInset,
  );
}

/// Whoever draws columns also watches [explorerColumnChoiceProvider].
final explorerColumnsProvider = Provider.family<ExplorerColumns, int>(
  (ref, pane) =>
      ExplorerColumns(ref.read(explorerColumnChoiceProvider.notifier)),
);

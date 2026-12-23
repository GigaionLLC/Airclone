/// What can be chosen in the Linux Style layout alone: one choice for all its
/// windows and remotes. What every layout shares is in `layout_options.dart`.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_layout.dart' show layoutPreferencesProvider;

/// A line below the name in the grid.
///
/// Stored by [name], so renaming a value loses the choices saved under it.
enum LinuxCaption {
  size('Size'),
  type('Type'),
  modified('Modified');

  const LinuxCaption(this.label);
  final String label;
}

/// A column of the list beside the name, in the order they stand in.
///
/// Stored by [name].
enum LinuxColumn {
  size('Size'),
  type('Type'),
  modified('Modified');

  const LinuxColumn(this.label);
  final String label;
}

@immutable
class LinuxOptions {
  const LinuxOptions({
    this.foldersFirst = false,
    this.foldersOpen = false,
    this.captions = const [],
    this.columns = const {LinuxColumn.size, LinuxColumn.modified},
    this.fullDates = false,
  });

  /// Folders before files, instead of between them by name.
  final bool foldersFirst;

  /// Folders open in place in the list.
  final bool foldersOpen;

  /// Under the names in the grid, from the top; at most [maxCaptions].
  final List<LinuxCaption> captions;
  final Set<LinuxColumn> columns;

  /// Dates in full, instead of "Today 10:10".
  final bool fullDates;

  static const maxCaptions = 3;

  LinuxOptions copyWith({
    bool? foldersFirst,
    bool? foldersOpen,
    List<LinuxCaption>? captions,
    Set<LinuxColumn>? columns,
    bool? fullDates,
  }) => LinuxOptions(
    foldersFirst: foldersFirst ?? this.foldersFirst,
    foldersOpen: foldersOpen ?? this.foldersOpen,
    captions: captions ?? this.captions,
    columns: columns ?? this.columns,
    fullDates: fullDates ?? this.fullDates,
  );

  Map<String, dynamic> toJson() => {
    'foldersFirst': foldersFirst,
    'foldersOpen': foldersOpen,
    'captions': [for (final c in captions) c.name],
    'columns': [for (final c in columns) c.name],
    'fullDates': fullDates,
  };

  /// Anything missing or odd is as if it was never chosen.
  static LinuxOptions fromJson(Map<String, dynamic> j) {
    const normal = LinuxOptions();
    bool read(String key, bool otherwise) =>
        j[key] is bool ? j[key] as bool : otherwise;
    Set<T>? among<T extends Enum>(String key, List<T> values) => j[key] is List
        ? {for (final name in j[key] as List) ?values.asNameMap()[name]}
        : null;
    return LinuxOptions(
      foldersFirst: read('foldersFirst', normal.foldersFirst),
      foldersOpen: read('foldersOpen', normal.foldersOpen),
      captions: [...?among('captions', LinuxCaption.values)?.take(maxCaptions)],
      columns: among('columns', LinuxColumn.values) ?? normal.columns,
      fullDates: read('fullDates', normal.fullDates),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is LinuxOptions &&
      other.foldersFirst == foldersFirst &&
      other.foldersOpen == foldersOpen &&
      listEquals(other.captions, captions) &&
      setEquals(other.columns, columns) &&
      other.fullDates == fullDates;

  @override
  int get hashCode => Object.hash(
    foldersFirst,
    foldersOpen,
    Object.hashAll(captions),
    Object.hashAllUnordered(columns),
    fullDates,
  );
}

final linuxOptionsProvider =
    NotifierProvider<LinuxOptionsController, LinuxOptions>(
      LinuxOptionsController.new,
    );

class LinuxOptionsController extends Notifier<LinuxOptions> {
  static const _key = 'linux_options_v1';

  /// Something was chosen before the saved choice came in, which is then old.
  bool _chosen = false;

  @override
  LinuxOptions build() {
    final p = ref.read(layoutPreferencesProvider);
    if (p != null) return _read(p) ?? const LinuxOptions();
    unawaited(_load());
    return const LinuxOptions();
  }

  static LinuxOptions? _read(SharedPreferences p) {
    try {
      final raw = p.getString(_key);
      return raw == null
          ? null
          : LinuxOptions.fromJson(jsonDecode(raw) as Map<String, dynamic>);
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
      // The normal choice holds.
    }
  }

  /// `change((o) => o.copyWith(foldersFirst: true))`.
  void change(LinuxOptions Function(LinuxOptions now) how) {
    final next = how(state);
    if (next == state) return;
    _chosen = true;
    state = next;
    unawaited(_save(next));
  }

  Future<void> _save(LinuxOptions options) async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_key, jsonEncode(options.toJson()));
    } catch (_) {
      // Best effort: the choice still holds for this run of the app.
    }
  }
}

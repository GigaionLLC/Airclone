/// How wide the columns of the column view are, remembered for each remote.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'quick/quick_client.dart';

const double kColumnMinWidth = 150;
const double kColumnMaxWidth = 900;

@immutable
class ColumnWidthPref {
  const ColumnWidthPref({
    this.all,
    this.byDepth = const {},
    this.fitNames = false,
  });

  /// The width of every column without one of its own. Null: the layout's.
  final double? all;

  /// The width of single columns, counted from the first one, 0.
  final Map<int, double> byDepth;

  /// Make each column as wide as its longest name.
  final bool fitNames;

  double widthOf(int depth, {required double standard}) =>
      byDepth[depth] ?? all ?? standard;

  Map<String, dynamic> _toJson() => {
    if (all != null) 'all': all,
    if (byDepth.isNotEmpty)
      'byDepth': {
        for (final MapEntry(:key, :value) in byDepth.entries) '$key': value,
      },
    if (fitNames) 'fitNames': true,
  };

  static ColumnWidthPref _fromJson(Map<String, dynamic> json) =>
      ColumnWidthPref(
        all: _width(json['all']),
        byDepth: {
          if (json['byDepth'] case final Map<String, dynamic> widths)
            for (final MapEntry(:key, :value) in widths.entries)
              if ((int.tryParse(key), _width(value)) case (
                final depth?,
                final width?,
              ))
                depth: width,
        },
        fitNames: json['fitNames'] == true,
      );

  static double? _width(Object? value) => value is num && value.isFinite
      ? value.toDouble().clamp(kColumnMinWidth, kColumnMaxWidth)
      : null;

  @override
  bool operator ==(Object other) =>
      other is ColumnWidthPref &&
      other.all == all &&
      other.fitNames == fitNames &&
      mapEquals(other.byDepth, byDepth);

  @override
  int get hashCode => Object.hash(all, fitNames, byDepth.length);
}

/// The widths by `Remote.fs`. Every change is saved, so set a width when a drag
/// ends and not while it lasts.
class ColumnWidthMemory extends Notifier<Map<String, ColumnWidthPref>> {
  static const _key = 'column_view_widths_v1';

  late Future<void> _loaded;

  @override
  Map<String, ColumnWidthPref> build() {
    _loaded = _load();
    return const {};
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = jsonDecode(prefs.getString(_key) ?? '{}');
      state = {
        for (final MapEntry(:key, :value)
            in (saved as Map<String, dynamic>).entries)
          key: ColumnWidthPref._fromJson(value as Map<String, dynamic>),
        // Set before the saved ones were read.
        ...state,
      };
    } catch (_) {
      // Unreadable: start again with the layout's widths.
    }
  }

  ColumnWidthPref of(String fs) => state[fs] ?? const ColumnWidthPref();

  /// The column at [depth] was dragged or fitted to [width].
  Future<void> setWidth(String fs, int depth, double width) {
    final pref = of(fs);
    return _remember(
      fs,
      ColumnWidthPref(
        all: pref.all,
        byDepth: {
          ...pref.byDepth,
          depth: width.clamp(kColumnMinWidth, kColumnMaxWidth),
        },
        fitNames: pref.fitNames,
      ),
    );
  }

  /// Every column gets [width], also those with one of their own.
  Future<void> setAll(String fs, double width) => _remember(
    fs,
    ColumnWidthPref(
      all: width.clamp(kColumnMinWidth, kColumnMaxWidth),
      fitNames: of(fs).fitNames,
    ),
  );

  Future<void> setFitNames(String fs, bool on) {
    final pref = of(fs);
    return _remember(
      fs,
      ColumnWidthPref(all: pref.all, byDepth: pref.byDepth, fitNames: on),
    );
  }

  Future<void> _remember(String fs, ColumnWidthPref pref) async {
    if (of(fs) == pref) return;
    state = {...state, fs: pref};
    // Before the saved ones are in, writing would lose them.
    await _loaded;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _key,
        jsonEncode({
          for (final MapEntry(:key, :value) in state.entries)
            if (!ref.read(quickTableProvider).isPassing(key))
              key: value._toJson(),
        }),
      );
    } catch (_) {
      // The widths still hold until the app closes.
    }
  }
}

final columnWidthsProvider =
    NotifierProvider<ColumnWidthMemory, Map<String, ColumnWidthPref>>(
      ColumnWidthMemory.new,
    );

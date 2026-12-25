/// What the user opened and closed in the tree of the side bar, for the next
/// start. Rows that the app itself opens are not in here.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_layout.dart' show layoutPreferencesProvider;

@immutable
class SideTreeMemory {
  const SideTreeMemory({this.groups = const {}, this.rows = const {}});

  /// The groups that the user opened (true) or closed. The others are as a new
  /// user finds them.
  final Map<String, bool> groups;

  /// The disks, clouds and folders that are open, the last one opened at the
  /// end.
  final Set<String> rows;

  /// More than anybody has open. A row that is gone from the tree does no harm,
  /// but should not stay in here for ever.
  static const most = 300;

  SideTreeMemory withRow(String id, bool open) {
    if (!open && !rows.contains(id)) return this;
    final next = {...rows}..remove(id);
    if (open) next.add(id);
    return SideTreeMemory(
      groups: groups,
      rows: next.length > most ? next.skip(next.length - most).toSet() : next,
    );
  }

  String toJson() => jsonEncode({'groups': groups, 'rows': rows.toList()});

  /// Something unreadable is the same as nothing.
  static SideTreeMemory fromJson(Object? raw) {
    try {
      final all = jsonDecode(raw as String) as Map<String, dynamic>;
      return SideTreeMemory(
        groups: {
          if (all['groups'] case final Map<String, dynamic> groups)
            for (final MapEntry(:key, :value) in groups.entries)
              if (value is bool) key: value,
        },
        rows: {
          if (all['rows'] case final List<dynamic> rows)
            ...rows.whereType<String>(),
        },
      );
    } catch (_) {
      return const SideTreeMemory();
    }
  }

  @override
  bool operator ==(Object other) =>
      other is SideTreeMemory &&
      mapEquals(other.groups, groups) &&
      setEquals(other.rows, rows);

  @override
  int get hashCode => Object.hash(
    Object.hashAllUnordered(groups.keys),
    Object.hashAllUnordered(rows),
  );
}

class SideTreeMemoryController extends Notifier<SideTreeMemory> {
  static const key = 'side_tree_v1';

  /// Something was opened or closed before the saved ones came in. That holds,
  /// and the rest is added to it.
  bool _chosen = false;

  @override
  SideTreeMemory build() {
    final p = ref.read(layoutPreferencesProvider);
    if (p != null) return SideTreeMemory.fromJson(p.get(key));
    unawaited(_load());
    return const SideTreeMemory();
  }

  Future<void> _load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final saved = SideTreeMemory.fromJson(p.get(key));
      state = !_chosen
          ? saved
          : SideTreeMemory(
              groups: {...saved.groups, ...state.groups},
              rows: {...saved.rows, ...state.rows},
            );
    } catch (_) {
      // As a new user finds it.
    }
  }

  void group(String id, bool open) => _set(
    SideTreeMemory(groups: {...state.groups, id: open}, rows: state.rows),
  );

  void row(String id, bool open) => _set(state.withRow(id, open));

  /// Forgets the rows of a cloud that was removed.
  void forget(bool Function(String id) which) => _set(
    SideTreeMemory(
      groups: state.groups,
      rows: {
        for (final id in state.rows)
          if (!which(id)) id,
      },
    ),
  );

  void _set(SideTreeMemory next) {
    if (next == state) return;
    _chosen = true;
    state = next;
    unawaited(_save(next));
  }

  Future<void> _save(SideTreeMemory now) async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(key, now.toJson());
    } catch (_) {
      // Best effort: it still holds for this run of the app.
    }
  }
}

final sideTreeMemoryProvider =
    NotifierProvider<SideTreeMemoryController, SideTreeMemory>(
      SideTreeMemoryController.new,
    );

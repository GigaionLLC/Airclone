/// The order the user gave to the side bar: of its groups, of the pins, and of
/// the clouds. One for every style, because it is about the user's folders and
/// not about how a style draws them.
///
/// An empty list is "never changed": each style then has its own order, so an
/// update moves nothing.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_layout.dart' show layoutPreferencesProvider;
import 'stored_change.dart';

/// The groups of the side bar, whatever a style calls them. Stored by [name].
enum SideBarGroup {
  /// Quick access, Favorites, Bookmarks, Locations.
  pins,

  /// What Windows Explorer has on its left side, in Windows Style on Windows.
  explorer,

  /// This PC, Locations, Disks.
  computer,
  clouds,
}

/// What can be put in another order. Stored by [name].
enum SideBarList {
  /// Of the names of [SideBarGroup]s.
  groups,

  /// Of addresses (`placeKey`), as the next one.
  pins,

  /// Also of the folders they are in (`cloudFolderKey`), all levels in one list.
  clouds,
}

@immutable
class SideBarOrder {
  const SideBarOrder([this._keys = const {}]);
  final Map<SideBarList, List<String>> _keys;

  /// First to last; empty when the user never changed it.
  List<String> of(SideBarList list) => _keys[list] ?? const [];

  SideBarOrder put(SideBarList list, List<String> keys) =>
      SideBarOrder({..._keys, list: keys});

  /// [items] as the user put them. What came later goes to the end, as it stands
  /// in [items].
  List<T> sort<T>(SideBarList list, List<T> items, String Function(T) key) {
    final keys = of(list);
    if (keys.isEmpty) return items;
    final at = {for (final (i, k) in keys.indexed) k: i};
    final known = [
      for (final i in items)
        if (at.containsKey(key(i))) i,
    ]..sort((a, b) => at[key(a)]!.compareTo(at[key(b)]!));
    return [
      ...known,
      for (final i in items)
        if (!at.containsKey(key(i))) i,
    ];
  }

  /// All groups: as the user put them, or as [normal].
  List<SideBarGroup> groups(List<SideBarGroup> normal) =>
      sort(SideBarList.groups, normal, (g) => g.name);

  String toJson() => jsonEncode({
    for (final e in _keys.entries)
      if (e.value.isNotEmpty) e.key.name: e.value,
  });

  /// Something unreadable is the same as nothing.
  static SideBarOrder fromJson(String raw) {
    try {
      final all = jsonDecode(raw) as Map<String, dynamic>;
      return SideBarOrder({
        for (final list in SideBarList.values)
          if (all[list.name] case final List<dynamic> keys)
            list: {...keys.whereType<String>()}.toList(),
      });
    } catch (_) {
      return const SideBarOrder();
    }
  }

  @override
  bool operator ==(Object other) =>
      other is SideBarOrder &&
      SideBarList.values.every((l) => listEquals(other.of(l), of(l)));

  @override
  int get hashCode =>
      Object.hashAll([for (final l in SideBarList.values) ...of(l)]);
}

/// [keys] with [moved] in front of [before], or at the end when that is null or
/// not there. [moved] can be new, and can have [before] in it.
List<String> putBefore(List<String> keys, List<String> moved, String? before) {
  var next = before;
  if (next != null && moved.contains(next)) {
    next = keys
        .skip(keys.indexOf(next))
        .where((k) => !moved.contains(k))
        .firstOrNull;
  }
  final rest = [
    for (final k in keys)
      if (!moved.contains(k)) k,
  ];
  final at = next == null ? -1 : rest.indexOf(next);
  return at < 0
      ? [...rest, ...moved]
      : [...rest.take(at), ...moved, ...rest.skip(at)];
}

final sideBarOrderProvider =
    NotifierProvider<SideBarOrderController, SideBarOrder>(
      SideBarOrderController.new,
    );

class SideBarOrderController extends Notifier<SideBarOrder> {
  static const key = 'side_bar_order_v1';

  /// Something was moved before the saved order came in.
  bool _moved = false;
  final _stored = StoredChanges<SideBarOrder>(
    key,
    read: SideBarOrder.fromJson,
    write: (o) => o.toJson(),
  );

  @override
  SideBarOrder build() {
    // Known before the first frame, or the rows would jump.
    final p = ref.read(layoutPreferencesProvider);
    if (p != null) return _read(p);
    unawaited(_load());
    return const SideBarOrder();
  }

  static SideBarOrder _read(SharedPreferences p) => switch (p.get(key)) {
    final String raw => SideBarOrder.fromJson(raw),
    _ => const SideBarOrder(),
  };

  Future<void> _load() async {
    try {
      final saved = _read(await SharedPreferences.getInstance());
      if (!_moved) state = saved;
    } catch (_) {
      // The normal order holds.
    }
  }

  void _change(SideBarOrder Function(SideBarOrder now) how) {
    _moved = true;
    final here = state;
    state = how(here);
    unawaited(
      _stored
          .change(how, here: here)
          .then<void>((next) => next == null ? null : state = next)
          // Closed meanwhile.
          .catchError((_) {}),
    );
  }

  /// Puts [moved] in front of [before] in [list], or at its end. [shown] is the
  /// whole list as it is on screen: what the user sees is what is kept.
  void move(
    SideBarList list,
    List<String> moved, {
    required String? before,
    required List<String> shown,
  }) => _change((now) {
    final keys = now.of(list);
    final next = putBefore(
      [
        ...keys,
        for (final k in shown)
          if (!keys.contains(k)) k,
      ],
      moved,
      before,
    );
    // Dropped where it was.
    return keys.isEmpty && listEquals(next, shown) ? now : now.put(list, next);
  });

  /// [gone] is not in [list] any more. Should it come back, then as a new one.
  void forget(SideBarList list, String gone) {
    if (!state.of(list).contains(gone)) return;
    _change((now) => now.put(list, [...now.of(list)]..remove(gone)));
  }

  /// Some of [list] are called something else from now on.
  void rename(SideBarList list, String Function(String key) how) {
    if (listEquals([...state.of(list).map(how)], state.of(list))) return;
    _change((now) => now.put(list, {...now.of(list).map(how)}.toList()));
  }

  /// Groups and clouds as they were. Of the pins there is no other order than
  /// the one the user made.
  void reset() => _change(
    (now) =>
        now.put(SideBarList.groups, const []).put(SideBarList.clouds, const []),
  );
}

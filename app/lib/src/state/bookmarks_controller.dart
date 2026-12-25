import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../rclone/models/remote.dart';
import 'device_words.dart';
import 'stored_change.dart';

/// A pinned folder: enough to rebuild its [Remote] and navigate back into it.
@immutable
class Bookmark {
  const Bookmark({
    required this.name,
    required this.type,
    required this.fs,
    required this.path,
    this.isLocal = false,
  });

  /// Remote/location name (no trailing colon).
  final String name;
  final String type;
  final String fs;

  /// Folder path within the remote (`''` = its root).
  final String path;
  final bool isLocal;

  /// Stable identity — a remote+path is pinned at most once.
  String get key => '$fs|$path';

  /// Human label, e.g. `gdrive/Work/Q1` (or just `gdrive` at the root).
  String get label => path.isEmpty ? name : '$name/$path';

  /// Rebuilds the [Remote] this bookmark points into.
  Remote get remote => Remote(name: name, type: type, fs: fs, isLocal: isLocal);

  Map<String, dynamic> toJson() => {
    'name': isLocal ? storedFolderName(name) : name,
    'type': type,
    'fs': fs,
    'path': path,
    'isLocal': isLocal,
  };

  factory Bookmark.fromJson(Map<String, dynamic> j) => Bookmark(
    name: j['isLocal'] == true
        ? shownFolderName((j['name'] ?? '') as String)
        : (j['name'] ?? '') as String,
    type: (j['type'] ?? '') as String,
    fs: (j['fs'] ?? '') as String,
    path: (j['path'] ?? '') as String,
    isLocal: (j['isLocal'] ?? false) as bool,
  );
}

/// The user's pinned folders ("Favorites"), persisted across launches, the
/// newest last. The order they are shown in is `side_bar_order.dart`.
class BookmarksController extends Notifier<List<Bookmark>> {
  static const _key = 'bookmarks';

  /// Something was changed before the stored ones came in.
  bool _changed = false;
  final _stored = StoredChanges<List<Bookmark>>(
    _key,
    read: _read,
    write: (all) => jsonEncode([for (final b in all) b.toJson()]),
  );

  static List<Bookmark> _read(String raw) =>
      readStoredList(raw, Bookmark.fromJson);

  @override
  List<Bookmark> build() {
    _load();
    return const [];
  }

  Future<void> _load() async {
    try {
      final p = await SharedPreferences.getInstance();
      final raw = p.getString(_key);
      // A change shows them all once it is stored.
      if (raw != null && !_changed) state = _read(raw);
    } catch (_) {
      /* keep default */
    }
  }

  void _change(List<Bookmark> Function(List<Bookmark> now) how) {
    _changed = true;
    final here = state;
    state = how(here);
    _stored
        .change(how, here: here)
        .then((next) => next == null ? null : state = next)
        // Closed meanwhile.
        .ignore();
  }

  bool isPinned(String fs, String path) => _has(state, '$fs|$path');

  static bool _has(List<Bookmark> all, String key) =>
      all.any((b) => b.key == key);

  /// Pin a folder (no-op if already pinned), after the others.
  void add(Bookmark b) {
    if (_has(state, b.key)) return;
    _change((now) => _has(now, b.key) ? now : [...now, b]);
  }

  /// Unpin whatever folder matches [fs]+[path].
  void remove(String fs, String path) => _change(
    (now) => [
      for (final b in now)
        if (b.key != '$fs|$path') b,
    ],
  );
}

final bookmarksProvider = NotifierProvider<BookmarksController, List<Bookmark>>(
  BookmarksController.new,
);

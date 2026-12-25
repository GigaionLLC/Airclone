/// Changes a stored list so that nothing another window or another tab of the
/// browser has stored gets lost: a change is a step ("put this at the end"), and
/// it is done on what is stored at that moment, not on what this window knows.
library;

import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// The entries of a stored list, without those that cannot be read: one damaged
/// entry must not hide the others.
List<T> readStoredList<T>(
  String raw,
  T Function(Map<String, dynamic> entry) read,
) {
  final all = <T>[];
  for (final e in jsonDecode(raw) as List) {
    try {
      all.add(read(e as Map<String, dynamic>));
    } catch (_) {
      continue;
    }
  }
  return all;
}

class StoredChanges<T> {
  StoredChanges(this.key, {required this.read, required this.write});

  final String key;
  final T Function(String raw) read;
  final String Function(T value) write;

  Future<void> _last = Future.value();
  int _waiting = 0;

  /// Stores what [how] makes of the stored value, or of [here] when there is
  /// none that can be read. Answers with that, for the window to show. Null when it could not be
  /// stored, or when another change of this window comes after it.
  ///
  /// The desktop systems read their settings file once per run, so there only
  /// the changes of this window are on top of each other. One window is all that
  /// can be open there.
  Future<T?> change(T Function(T now) how, {required T here}) {
    _waiting++;
    final done = _last.then((_) async {
      try {
        final p = await SharedPreferences.getInstance();
        await p.reload();
        final next = how(_from(p.get(key)) ?? here);
        await p.setString(key, write(next));
        return _waiting == 1 ? next : null;
      } catch (_) {
        // Best effort: the change still holds for this run of the app.
        return null;
      } finally {
        _waiting--;
      }
    });
    _last = done;
    return done;
  }

  /// Null for nothing, and for something damaged. That must not keep a change
  /// from being stored, now and every time after.
  T? _from(Object? raw) {
    if (raw is! String) return null;
    try {
      return read(raw);
    } catch (_) {
      return null;
    }
  }
}

/// Changes a stored list so that nothing another window or another tab of the
/// browser has stored gets lost: a change is a step ("put this at the end"), and
/// it is done on what is stored at that moment, not on what this window knows.
library;

import 'package:shared_preferences/shared_preferences.dart';

class StoredChanges<T> {
  StoredChanges(this.key, {required this.read, required this.write});

  final String key;
  final T Function(String raw) read;
  final String Function(T value) write;

  Future<void> _last = Future.value();
  int _waiting = 0;

  /// Stores what [how] makes of the stored value, or of [here] when there is
  /// none. Answers with that, for the window to show. Null when it could not be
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
        final raw = p.getString(key);
        final next = how(raw == null ? here : read(raw));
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
}

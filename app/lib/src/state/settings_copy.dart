/// The last good copy of the settings file of Windows and Linux.
///
/// The preferences plugin writes that file in place, so a power cut or a full
/// disk can cost all of it. The copy is written beside it, checked, and then put
/// in place in one step: whenever that is cut off there is a whole one. It is
/// only ever made from the file, and only from a good one, never from what this
/// run has in memory: another Airclone can have changed the file since.
///
/// The engine flags in both can hold a password. The copy lies in the same folder
/// with the same rights, and like the file it is never logged or reported.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
// Part of shared_preferences itself, which does not export its store.
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/types.dart';

import 'host_platform.dart';

/// What the plugin reads from [bytes]; null when they are damaged. The plugin
/// takes an empty file, a list or a number for "no settings yet" and would
/// write over it.
Map<String, dynamic>? settingsIn(Uint8List bytes) {
  try {
    final data = jsonDecode(utf8.decode(bytes));
    return data is Map<String, dynamic> && !data.containsValue(null)
        ? data
        : null;
  } on FormatException {
    return null;
  }
}

/// Whether anything of the app is in there. The file can also be empty braces.
bool hasSettings(Map<String, dynamic> settings) =>
    settings.keys.any((k) => k.startsWith('flutter.'));

class SettingsCopy {
  SettingsCopy(this.file, {this.wait = const Duration(seconds: 2)});

  /// The file the plugin writes.
  final File file;

  /// Changes often come several at a time, and are copied together.
  final Duration wait;

  File get copy =>
      File('${file.path.replaceFirst(RegExp(r'\.json$'), '')}-last-good.json');

  Timer? _timer;
  Future<void> _work = Future.value();

  /// Something was stored.
  void changed() => _timer ??= Timer(wait, () {
    _timer = null;
    unawaited(keep());
  });

  /// Copies the file as it is now, when it is good and has changed. When that
  /// does not work, on a full disk for example, the copy before it stays.
  Future<void> keep() => _work = _work.then((_) async {
    for (var i = 0; i < tries; i++) {
      if (i > 0) await Future<void>.delayed(wait);
      if (await _keep()) return;
    }
  });

  /// A virus scanner likes to look into a new file, which cannot be renamed
  /// for that moment.
  static const tries = 3;

  /// False when it did not work.
  Future<bool> _keep() async {
    File? next;
    try {
      // In one go: nothing this run stores can come in between. Of what another
      // Airclone is just writing there is only the beginning, which is not good.
      final bytes = file.readAsBytesSync();
      final now = settingsIn(bytes);
      if (now == null || !hasSettings(now)) return true;
      if (await copy.exists() && listEquals(await copy.readAsBytes(), bytes)) {
        return true;
      }
      next = await _write(bytes);
      await next.rename(copy.path);
      return true;
    } on PathNotFoundException {
      await _delete(next);
      return true; // Nothing is stored yet.
    } catch (_) {
      await _delete(next);
      return false;
    }
  }

  /// A new file with [bytes], which are on the disk when it returns.
  Future<File> _write(List<int> bytes) async {
    final next = File('${file.path}.$pid.new');
    try {
      await _delete(next);
      // This gives it the rights of the original. On Windows it has those of the
      // folder, like the original.
      if (!HostPlatform.isWindows) file.copySync(next.path);
      await next.writeAsBytes(bytes, flush: true);
      if (!listEquals(await next.readAsBytes(), bytes)) {
        throw const FileSystemException('Not written as a whole');
      }
      return next;
    } catch (_) {
      await _delete(next);
      rethrow;
    }
  }

  static Future<void> _delete(File? file) async {
    try {
      await file?.delete();
    } catch (_) {
      // It is not there, or [tidy] tries again.
    }
  }

  /// A new file with what is in the copy, after [change].
  Future<File> _changed(void Function(Map<String, dynamic>) change) async {
    final settings = settingsIn(await copy.readAsBytes())!;
    change(settings);
    return _write(utf8.encode(jsonEncode(settings)));
  }

  /// Keeps what is in the copy as [path] too, after [change]. Throws when that
  /// does not work.
  Future<void> keepAs(
    String path,
    void Function(Map<String, dynamic>) change,
  ) async {
    final next = await _changed(change);
    try {
      await next.rename(path);
    } catch (_) {
      await _delete(next);
      rethrow;
    }
  }

  /// Puts the copy, after [change], in the place of the file, which is damaged
  /// and is kept as [aside]. Not when that has become good meanwhile: another
  /// Airclone was faster. Returns whether the file is good now. If it is not,
  /// nothing has changed.
  Future<bool> putBack(
    String aside,
    void Function(Map<String, dynamic>) change,
  ) async {
    File? next, kept;
    try {
      next = await _changed(change);
      // A copy, not a new name: an Airclone that starts while there is no file
      // takes that for a new installation. The rename below leaves none for a
      // moment on Windows, which is why [openSettings] looks twice.
      kept = await file.copy(aside);
      if (settingsIn(file.readAsBytesSync()) == null) {
        next.renameSync(file.path);
        return true;
      }
    } catch (_) {
      await _delete(next);
      await _delete(kept);
      return false;
    }
    await _delete(next);
    await _delete(kept);
    return true;
  }

  /// Removes what a run that was cut off has left of [_write].
  Future<void> tidy() async {
    final name = RegExp(
      '^${RegExp.escape(file.uri.pathSegments.last)}'
      r'\.\d+\.new$',
    );
    try {
      final old = DateTime.now().subtract(const Duration(minutes: 5));
      await for (final f in file.parent.list()) {
        if (f is! File || !name.hasMatch(f.uri.pathSegments.last)) continue;
        // Another Airclone can be writing one now.
        if ((await f.lastModified()).isBefore(old)) await _delete(f);
      }
    } catch (_) {
      // At another start.
    }
  }
}

/// The store of the plugin, and [changed] after everything that is stored.
class WatchedStore extends SharedPreferencesStorePlatform {
  WatchedStore(this._store, this._changed);
  final SharedPreferencesStorePlatform _store;
  final void Function() _changed;

  Future<bool> _then(Future<bool> stored) async {
    try {
      return await stored;
    } finally {
      _changed();
    }
  }

  @override
  Future<bool> setValue(String valueType, String key, Object value) =>
      _then(_store.setValue(valueType, key, value));
  @override
  Future<bool> remove(String key) => _then(_store.remove(key));
  @override
  Future<bool> clear() => _then(_store.clear());
  @override
  Future<bool> clearWithParameters(ClearParameters parameters) =>
      _then(_store.clearWithParameters(parameters));
  @override
  Future<bool> clearWithPrefix(String prefix) => clearWithParameters(
    ClearParameters(filter: PreferencesFilter(prefix: prefix)),
  );
  @override
  Future<Map<String, Object>> getAll() => _store.getAll();
  @override
  Future<Map<String, Object>> getAllWithParameters(
    GetAllParameters parameters,
  ) => _store.getAllWithParameters(parameters);
  @override
  Future<Map<String, Object>> getAllWithPrefix(String prefix) =>
      getAllWithParameters(
        GetAllParameters(filter: PreferencesFilter(prefix: prefix)),
      );
}

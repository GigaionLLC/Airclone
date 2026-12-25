/// Opens the stored settings when the app starts, also when they are damaged or
/// cannot be read. Without this one bad file keeps the engine from starting.
///
/// Windows and Linux keep everything in one JSON file, which the preferences
/// plugin rewrites in place on every change: a power cut can leave it empty,
/// cut off or full of zero bytes. A damaged file is kept under another name,
/// never deleted, and the last good copy (`settings_copy.dart`) takes its place.
/// Without one the app starts with default settings. A file that only cannot be
/// opened now, because another program has it, is not damaged: it is left alone,
/// and nothing is stored in this run.
///
/// macOS and iOS (user defaults), Android (its own XML file, written with a
/// backup) and browsers (local storage) look after their store themselves. They
/// hand out what they could read. When even that fails, the app also starts
/// with settings that are not stored.
///
/// Nothing here may log the content or a [FormatException]: that quotes the
/// text it failed on, and the engine flags in it can hold a password.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
// Part of shared_preferences itself, which does not export its store.
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

import 'host_platform.dart';
import 'scheduler_pause.dart';
import 'settings_copy.dart';

/// Where the copy of a damaged file is, until the user has been told.
const kDamagedSettingsKey = 'settings_damaged_copy';

/// The same when the last good copy was put in its place: when that was made,
/// a `|`, and where the damaged file is.
const kPutBackSettingsKey = 'settings_put_back';

/// When an older Airclone started with default settings although there was a good
/// copy: from when that was, a `|`, and where it is kept.
const kEarlierSettingsKey = 'settings_earlier_copy';

enum SettingsTrouble {
  /// The file was damaged and is kept under another name. The last good copy
  /// has taken its place.
  putBack,

  /// It is damaged, and the copy could not be put in its place.
  notPutBack,

  /// It was damaged and is kept under another name, and there was no copy.
  setAside,

  /// The same, but an Airclone older than 1.3.0 found it, which does not know the
  /// copy. That is kept under another name.
  earlierCopy,

  /// It is damaged and could not be renamed.
  damaged,

  /// It is there and cannot be opened.
  unreadable,
}

/// How the settings were opened.
@immutable
class SettingsStart {
  const SettingsStart({
    this.trouble,
    this.path,
    this.copyFrom,
    this.tasksWait = false,
  });

  /// What the user has to be told, if anything.
  final SettingsTrouble? trouble;

  /// The damaged or locked file, or the copy when that is not in its place. Null
  /// when the system does not say.
  final String? path;

  /// From when the copy is.
  final DateTime? copyFrom;

  /// Whether nothing scheduled runs until the user has looked at the tasks that
  /// came back with the copy.
  final bool tasksWait;

  /// False when this run started from defaults although other settings are
  /// stored. Nothing outside the app may then be changed to match them.
  bool get stored =>
      trouble == null ||
      trouble == SettingsTrouble.putBack ||
      trouble == SettingsTrouble.setAside ||
      trouble == SettingsTrouble.earlierCopy;
}

/// [openSettings]'s answer, from `main()`.
final settingsStartProvider = Provider<SettingsStart>(
  (_) => const SettingsStart(),
);

enum _State { fine, damaged, unreadable }

typedef ReadFile = Future<Uint8List> Function(File file);
Future<Uint8List> _read(File file) => file.readAsBytes();

/// Another program can have the file for a moment (a virus scanner, a backup),
/// and another Airclone can be halfway through writing it.
const _tries = 5;
const _pause = Duration(milliseconds: 250);

/// The file the plugin uses, or null where the system owns the store.
Future<File?> _settingsFile() async {
  if (!HostPlatform.isWindows && !HostPlatform.isLinux) return null;
  try {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}${Platform.pathSeparator}shared_preferences.json');
  } catch (_) {
    return null;
  }
}

/// Also whether there are settings of the app in it.
Future<(_State, bool)> _check(File file, ReadFile read, Duration pause) async {
  Uint8List? before;
  var found = _State.unreadable;
  var gone = false;
  for (var i = 0; i < _tries; i++) {
    if (i > 0) await Future<void>.delayed(pause);
    Uint8List? bytes;
    try {
      bytes = await read(file);
    } on PathNotFoundException {
      // Only when it stays away: on Windows there is none for the moment in
      // which another Airclone gives a new file its name.
      if (gone) return (_State.fine, false);
      gone = true;
      continue;
    } catch (_) {
      // Locked.
    }
    gone = false;
    final settings = bytes == null ? null : settingsIn(bytes);
    if (settings != null) return (_State.fine, hasSettings(settings));
    // Only when it stays the same: one that changes is still being written.
    found = bytes != null && listEquals(bytes, before)
        ? _State.damaged
        : _State.unreadable;
    before = bytes;
  }
  return (found, false);
}

/// A name for the damaged [file] that says what it is.
Future<String> _asideOf(File file) async {
  final now = DateTime.now().toIso8601String();
  final stamp = now.substring(0, 19).replaceAll(':', '-');
  final base = file.path.replaceFirst(RegExp(r'\.json$'), '');
  var name = '$base-damaged-$stamp.json';
  // Renaming replaces a file that is there already.
  for (var n = 2; await File(name).exists(); n++) {
    name = '$base-damaged-$stamp-$n.json';
  }
  return name;
}

/// Renames [file], and returns the new name. Null when it cannot be renamed.
Future<String?> _setAside(File file) async {
  try {
    return (await file.rename(await _asideOf(file))).path;
  } catch (_) {
    return null;
  }
}

/// What is stored in [settings] before they go on in the place of a damaged file,
/// which is kept as [aside]: that the user has to be told, and that nothing
/// scheduled runs before somebody has looked at the tasks. Together with them,
/// so that neither can get lost.
void _asPutBack(Map<String, dynamic> settings, DateTime from, String aside) {
  settings
    ..remove('flutter.$kDamagedSettingsKey')
    ..['flutter.$kPutBackSettingsKey'] =
        '${from.toUtc().toIso8601String()}|$aside';
  const paused = 'flutter.$kSchedulerPausedKey';
  // A reason that is there already says more.
  if (_anyScheduled(settings['flutter.transfer_tasks']) &&
      SchedulerPause.decode(settings[paused]) == null) {
    settings[paused] = jsonEncode(SchedulerPause.putBack(from).toJson());
  }
}

bool _anyScheduled(Object? tasks) {
  if (tasks == null) return false;
  try {
    final list = jsonDecode(tasks as String) as List;
    return list.any((t) => (t as Map)['schedule'] != null);
  } catch (_) {
    return true; // To be on the safe side.
  }
}

/// Puts the last good copy in the place of the damaged file. Null when there is
/// none, and otherwise whether the file is good now.
Future<bool?> _putBack(
  SettingsCopy settings,
  ReadFile read,
  Duration pause,
) async {
  final (state, any) = await _check(settings.copy, read, pause);
  if (state == _State.unreadable) return false;
  if (state == _State.damaged || !any) return null;
  for (var i = 0; i < SettingsCopy.tries; i++) {
    if (i > 0) await Future<void>.delayed(pause);
    try {
      final from = await settings.copy.lastModified();
      final aside = await _asideOf(settings.file);
      final done = await settings.putBack(
        aside,
        (it) => _asPutBack(it, from, aside),
      );
      if (done) return true;
    } catch (_) {
      // Once more.
    }
  }
  return false;
}

Future<DateTime?> _from(File copy) async {
  try {
    return await copy.lastModified();
  } catch (_) {
    return null;
  }
}

/// Keeps the copy under another name when an older Airclone has found the damage:
/// it is from before that, and the next one would replace it. It is never put
/// back unasked, as the user may have set up everything again. False when that did
/// not work and the copy has to stay as it is.
Future<bool> _keepEarlier(
  SettingsCopy settings,
  SharedPreferences prefs,
  ReadFile read,
  Duration pause,
) async {
  final damaged = prefs.get(kDamagedSettingsKey);
  if (damaged is! String || prefs.containsKey(kEarlierSettingsKey)) return true;
  try {
    final (state, any) = await _check(settings.copy, read, pause);
    if (state == _State.unreadable) return false;
    if (state == _State.damaged || !any) return true;
    // One that was made since then knows of the same damage.
    final now = settingsIn(await settings.copy.readAsBytes())!;
    if (now['flutter.$kDamagedSettingsKey'] == damaged) return true;
    final from = (await settings.copy.lastModified()).toUtc();
    final stamp = from.toIso8601String().substring(0, 19).replaceAll(':', '-');
    final path =
        '${settings.copy.path.replaceFirst(RegExp(r'\.json$'), '')}-$stamp.json';
    // Whoever puts it in place by hand is told the same as when Airclone does.
    await settings.keepAs(path, (it) => _asPutBack(it, from, damaged));
    return await prefs.setString(
      kEarlierSettingsKey,
      '${from.toIso8601String()}|$path',
    );
  } catch (_) {
    return false;
  }
}

/// What the user has still to be told about a damaged file.
SettingsStart _toTell(SharedPreferences prefs) {
  for (final (key, trouble) in [
    (kPutBackSettingsKey, SettingsTrouble.putBack),
    (kEarlierSettingsKey, SettingsTrouble.earlierCopy),
  ]) {
    if (prefs.get(key) case final String said when said.contains('|')) {
      final end = said.indexOf('|');
      return SettingsStart(
        trouble: trouble,
        path: said.substring(end + 1),
        copyFrom: DateTime.tryParse(said.substring(0, end)),
        tasksWait:
            trouble == SettingsTrouble.putBack &&
            SchedulerPause.decode(prefs.get(kSchedulerPausedKey)) != null,
      );
    }
  }
  return switch (prefs.get(kDamagedSettingsKey)) {
    final String path => SettingsStart(
      trouble: SettingsTrouble.setAside,
      path: path,
    ),
    _ => const SettingsStart(),
  };
}

/// Makes [SharedPreferences.getInstance] work, whatever is stored. Call it
/// before anything else reads a setting.
Future<SettingsStart> openSettings({
  @visibleForTesting File? file,
  @visibleForTesting ReadFile read = _read,
  @visibleForTesting Duration pause = _pause,
  @visibleForTesting SettingsCopy? settings,
}) async {
  file ??= settings?.file ?? await _settingsFile();
  settings ??= file == null ? null : SettingsCopy(file);
  var (state, any) = file == null
      ? (_State.fine, false)
      : await _check(file, read, pause);
  if (state == _State.damaged) {
    switch (await _putBack(settings!, read, pause)) {
      case true:
        (state, any) = (_State.fine, true);
      case false:
        // Neither is touched, for the next start: the copy is all there is.
        _storeInMemory();
        return SettingsStart(
          trouble: SettingsTrouble.notPutBack,
          path: settings.copy.path,
          copyFrom: await _from(settings.copy),
        );
      case null:
    }
  }
  String? copy;
  if (state == _State.damaged) copy = await _setAside(file!);
  if (state == _State.fine || copy != null) {
    try {
      final prefs = await SharedPreferences.getInstance();
      // Another Airclone emptied the file to write it again, just before the
      // plugin read it. The first change here would then replace everything.
      if (any && prefs.getKeys().isEmpty) throw StateError('being written');
      if (copy != null) {
        await prefs.setString(kDamagedSettingsKey, copy);
      } else if (settings != null &&
          !await _keepEarlier(settings, prefs, read, pause)) {
        // Tried again, and told, at the next start.
        return const SettingsStart();
      }
      final start = _toTell(prefs);
      if (settings != null) {
        SharedPreferencesStorePlatform.instance = WatchedStore(
          SharedPreferencesStorePlatform.instance,
          settings.changed,
        );
        unawaited(settings.tidy());
        // One that was just put back stays as it is until something changes.
        if (start.trouble != SettingsTrouble.putBack) {
          unawaited(settings.keep());
        }
      }
      return start;
    } catch (_) {
      state = _State.unreadable;
    }
  }
  _storeInMemory();
  if (copy != null) {
    // This is the only time it can be said.
    return SettingsStart(trouble: SettingsTrouble.setAside, path: copy);
  }
  return SettingsStart(
    trouble: state == _State.damaged
        ? SettingsTrouble.damaged
        : SettingsTrouble.unreadable,
    path: file?.path,
  );
}

/// From here on, so that no default replaces what is stored.
void _storeInMemory() => SharedPreferencesStorePlatform.instance =
    InMemorySharedPreferencesStore.empty();

/// The user has read about the damaged file: do not say it again.
Future<void> settingsTroubleTold() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    for (final key in [
      kDamagedSettingsKey,
      kPutBackSettingsKey,
      kEarlierSettingsKey,
    ]) {
      if (prefs.containsKey(key)) await prefs.remove(key);
    }
  } catch (_) {
    // Then it is said once more at the next start.
  }
}

/// Why a run with nobody watching must not start: without the settings it would
/// use another config, or other limits, than the ones that were chosen. Null
/// when they can be read. Changes nothing, so that the app can still tell.
Future<String?> settingsProblemUnattended({
  @visibleForTesting File? file,
  @visibleForTesting ReadFile read = _read,
  @visibleForTesting Duration pause = _pause,
}) async {
  file ??= await _settingsFile();
  final (state, any) = file == null
      ? (_State.fine, false)
      : await _check(file, read, pause);
  switch (state) {
    case _State.damaged:
      final copy = SettingsCopy(file!).copy;
      final (kept, whole) = await _check(copy, read, pause);
      // Not used here: a task can have been changed or deleted after it was
      // made, and nobody would hear of that before the task runs.
      final way = kept == _State.fine && whole
          ? 'Open Airclone once to go on with its last good copy, or put that '
                'in its place yourself: ${copy.path}. A scheduled task that was '
                'changed or deleted after it was made is in it as it was.'
          : 'Open Airclone once, or rename that file, to go on with default '
                'settings.';
      return 'the settings file is damaged and was left as it is: '
          '${file.path}. $way';
    case _State.unreadable:
      return 'the settings file cannot be opened: ${file!.path}. Another '
          'program may be using it, or this user may not be allowed to read it.';
    case _State.fine:
  }
  try {
    final prefs = await SharedPreferences.getInstance();
    // As in [openSettings].
    if (any && prefs.getKeys().isEmpty) throw StateError('being written');
    return null;
  } catch (_) {
    return 'the saved settings cannot be read.';
  }
}

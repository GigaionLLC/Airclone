/// Opens the stored settings when the app starts, also when they are damaged or
/// cannot be read. Without this one bad file keeps the engine from starting.
///
/// Windows and Linux keep everything in one JSON file, which the preferences
/// plugin rewrites in place on every change: a power cut can leave it empty,
/// cut off or full of zero bytes. A damaged file is renamed, never overwritten
/// or deleted. A file that only cannot be opened now, because another program
/// has it, is not damaged: it is left alone, and nothing is stored in this run.
///
/// macOS and iOS (user defaults), Android (its own XML file, written with a
/// backup) and browsers (local storage) look after their store themselves. They
/// hand out what they could read. When even that fails, the app also starts
/// with settings that are not stored.
///
/// Nothing here may log the content or a [FormatException]: that quotes the
/// text it failed on, and the engine flags in it can hold a password.
library;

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

/// Where the copy of a damaged file is, until the user has been told.
const kDamagedSettingsKey = 'settings_damaged_copy';

enum SettingsTrouble {
  /// The file was damaged and is kept under another name.
  setAside,

  /// It is damaged and could not be renamed.
  damaged,

  /// It is there and cannot be opened.
  unreadable,
}

/// How the settings were opened.
@immutable
class SettingsStart {
  const SettingsStart({this.trouble, this.path});

  /// What the user has to be told, if anything.
  final SettingsTrouble? trouble;

  /// The damaged or locked file. Null when the system does not say.
  final String? path;

  /// False when this run started from defaults although other settings are
  /// stored. Nothing outside the app may then be changed to match them.
  bool get stored => trouble == null || trouble == SettingsTrouble.setAside;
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
  for (var i = 0; i < _tries; i++) {
    if (i > 0) await Future<void>.delayed(pause);
    Uint8List? bytes;
    try {
      bytes = await read(file);
    } on PathNotFoundException {
      return (_State.fine, false);
    } catch (_) {
      // Locked.
    }
    final settings = bytes == null ? null : _settingsIn(bytes);
    if (settings != null) {
      return (_State.fine, settings.keys.any((k) => k.startsWith('flutter.')));
    }
    // Only when it stays the same: one that changes is still being written.
    found = bytes != null && listEquals(bytes, before)
        ? _State.damaged
        : _State.unreadable;
    before = bytes;
  }
  return (found, false);
}

/// What the plugin reads from [bytes]; null when they are damaged. The plugin
/// takes an empty file, a list or a number for "no settings yet" and would
/// write over it.
Map<String, dynamic>? _settingsIn(Uint8List bytes) {
  try {
    final data = jsonDecode(utf8.decode(bytes));
    return data is Map<String, dynamic> && !data.containsValue(null)
        ? data
        : null;
  } on FormatException {
    return null;
  }
}

/// Renames [file] to a name that says what it is, and returns that. Null when
/// it cannot be renamed.
Future<String?> _setAside(File file) async {
  try {
    final now = DateTime.now().toIso8601String();
    final stamp = now.substring(0, 19).replaceAll(':', '-');
    final base = file.path.replaceFirst(RegExp(r'\.json$'), '');
    var name = '$base-damaged-$stamp.json';
    // Renaming replaces a file that is there already.
    for (var n = 2; await File(name).exists(); n++) {
      name = '$base-damaged-$stamp-$n.json';
    }
    return (await file.rename(name)).path;
  } catch (_) {
    return null;
  }
}

/// Makes [SharedPreferences.getInstance] work, whatever is stored. Call it
/// before anything else reads a setting.
Future<SettingsStart> openSettings({
  @visibleForTesting File? file,
  @visibleForTesting ReadFile read = _read,
  @visibleForTesting Duration pause = _pause,
}) async {
  file ??= await _settingsFile();
  var (state, any) = file == null
      ? (_State.fine, false)
      : await _check(file, read, pause);
  String? copy;
  if (state == _State.damaged) copy = await _setAside(file!);
  if (state == _State.fine || copy != null) {
    try {
      final prefs = await SharedPreferences.getInstance();
      // Another Airclone emptied the file to write it again, just before the
      // plugin read it. The first change here would then replace everything.
      if (any && prefs.getKeys().isEmpty) throw StateError('being written');
      if (copy != null) await prefs.setString(kDamagedSettingsKey, copy);
      return switch (prefs.get(kDamagedSettingsKey)) {
        final String path => SettingsStart(
          trouble: SettingsTrouble.setAside,
          path: path,
        ),
        _ => const SettingsStart(),
      };
    } catch (_) {
      state = _State.unreadable;
    }
  }
  // In memory from here on, so that no default replaces what is stored.
  SharedPreferencesStorePlatform.instance =
      InMemorySharedPreferencesStore.empty();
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

/// The user has read about the damaged file: do not say it again.
Future<void> settingsTroubleTold() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(kDamagedSettingsKey);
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
      return 'the settings file is damaged and was left as it is: '
          '${file!.path}. Open Airclone once, or rename that file, to go on '
          'with default settings.';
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

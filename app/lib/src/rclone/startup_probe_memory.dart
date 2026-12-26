import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:shared_preferences/shared_preferences.dart';

import 'rclone_version.dart';

/// Startup hints only. The running engine still has to report its version, and
/// a remembered config path still has to resolve and have a readable header.
class StartupProbeMemory {
  StartupProbeMemory(this._prefs, {this.onUsed});

  final SharedPreferences _prefs;

  /// Told whenever something remembered stands in for asking rclone.
  final void Function()? onUsed;

  static const _versions = 'rclone_start_version_v1.';
  static const _configs = 'rclone_start_config_v1.';

  static Future<StartupProbeMemory?> open({void Function()? onUsed}) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return StartupProbeMemory(prefs, onUsed: onUsed);
    } catch (_) {
      return null;
    }
  }

  /// For a start that failed with what was remembered: a program can stop
  /// working without a change to its file.
  Future<void> forget() async {
    try {
      for (final key in _prefs.getKeys().toList()) {
        if (key.startsWith(_versions) || key.startsWith(_configs)) {
          await _prefs.remove(key);
        }
      }
    } catch (_) {
      // As for [_save].
    }
  }

  Future<String?> version(
    String program,
    Future<String?> Function() probe,
  ) async {
    final identity = await _identity(program);
    if (identity == null) return probe();
    final key = '$_versions$program';
    final saved = _read(key);
    if (saved != null &&
        saved.length == identity.length + 1 &&
        listEquals(saved.sublist(1), identity) &&
        _isVersion(saved.first)) {
      onUsed?.call();
      return saved.first;
    }

    final version = await probe();
    if (version != null &&
        _isVersion(version) &&
        listEquals(identity, await _identity(program))) {
      await _save(key, [version, ...identity]);
    }
    return version;
  }

  /// Reuse the previous resolution only if rclone's standard search still
  /// finds the same first candidate. A new portable config must invalidate a
  /// former HOME/XDG match, even if that old file has not changed.
  Future<bool?> configEncryption(
    String program,
    Map<String, String> environment,
    Future<String?> Function() resolve, {
    required bool standardUnixSearch,
  }) async {
    final identity = await _identity(program);
    if (identity == null) return readConfigEncryption(await resolve());

    final candidates = _candidates(
      identity.first,
      environment,
      standardUnixSearch,
    );
    final candidate = await _firstFile(candidates);
    final key = '$_configs$program';
    final stamp = [?candidate, ...identity, ...candidates];
    if (candidate != null && listEquals(_read(key), stamp)) {
      final encrypted = await readConfigEncryption(candidate);
      if (encrypted != null) {
        onUsed?.call();
        return encrypted;
      }
    }

    final resolved = await resolve();
    final encrypted = await readConfigEncryption(resolved);
    if (resolved != null &&
        resolved == candidate &&
        encrypted != null &&
        listEquals(identity, await _identity(program))) {
      await _save(key, stamp);
    }
    return encrypted;
  }

  static bool _isVersion(String value) =>
      value.startsWith('rclone v') && RcloneVersion.parse(value) != null;

  static Future<List<String>?> _identity(String program) async {
    try {
      final executable = File(program);
      final path = await executable.resolveSymbolicLinks();
      final stat = await File(path).stat();
      if (stat.type != FileSystemEntityType.file) return null;
      return [
        path,
        stat.size.toString(),
        stat.modified.microsecondsSinceEpoch.toString(),
        stat.changed.microsecondsSinceEpoch.toString(),
      ];
    } catch (_) {
      return null;
    }
  }

  static List<String> _candidates(
    String executable,
    Map<String, String> environment,
    bool standardUnixSearch,
  ) {
    // An explicit env path is authoritative and does not depend on platform
    // defaults. Special values and relative paths still go through rclone.
    if (environment.containsKey('RCLONE_CONFIG')) {
      final path = environment['RCLONE_CONFIG']!;
      return File(path).isAbsolute ? [path] : const [];
    }
    if (!standardUnixSearch) return const [];
    final home = environment['HOME'];
    final xdg = environment['XDG_CONFIG_HOME'];
    if (home == null || !home.startsWith('/')) return const [];
    if (xdg != null && xdg.isNotEmpty && !xdg.startsWith('/')) return const [];
    return [
      '${File(executable).parent.path}/rclone.conf',
      if (xdg != null && xdg.isNotEmpty) '$xdg/rclone/rclone.conf',
      '$home/.config/rclone/rclone.conf',
      '$home/.rclone.conf',
    ];
  }

  static Future<String?> _firstFile(List<String> candidates) async {
    for (final path in candidates) {
      final type = await FileSystemEntity.type(path);
      if (type == FileSystemEntityType.file) return path;
      // rclone's stat can see other kinds of entries here too. Let it decide.
      if (type != FileSystemEntityType.notFound) return null;
    }
    return null;
  }

  List<String>? _read(String key) {
    try {
      return _prefs.getStringList(key);
    } catch (_) {
      return null;
    }
  }

  Future<void> _save(String key, List<String> values) async {
    try {
      await _prefs.setStringList(key, values);
    } catch (_) {
      // Hints must never stop startup.
    }
  }
}

/// Read only through the first substantial line. rclone skips leading comments
/// and whitespace before looking for the encryption marker. A null result is
/// inconclusive and can never validate a cached path.
Future<bool?> readConfigEncryption(String? path) async {
  if (path == null) return null;
  try {
    final file = File(path);
    if (await FileSystemEntity.type(path) != FileSystemEntityType.file) {
      return null;
    }
    await for (final raw
        in file
            .openRead()
            .transform(utf8.decoder)
            .transform(const LineSplitter())) {
      final line = raw.trim();
      if (line == '# Encrypted rclone configuration File') return true;
      if (line.isEmpty || line.startsWith('#') || line.startsWith(';')) {
        continue;
      }
      return line.startsWith('RCLONE_ENCRYPT_V');
    }
    return false;
  } catch (_) {
    return null;
  }
}

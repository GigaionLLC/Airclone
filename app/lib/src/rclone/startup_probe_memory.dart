import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart'
    show immutable, listEquals, visibleForTesting;
import 'package:shared_preferences/shared_preferences.dart';

import 'rclone_version.dart';

const _attemptKeyPrefix = 'rclone_start_attempt_v1.';

/// An engine that was about to be opened by a process and that has not yet
/// reported ready. One is kept under a key of its own for every process:
/// another Airclone (a scheduled run beside the open app) never reads a living
/// process's marker as a crash and never clears it.
@immutable
class StartupAttempt {
  const StartupAttempt({
    required this.pid,
    required this.startedAt,
    required this.kind,
    required this.version,
    required this.path,
    this.failures = 1,
  });

  /// The process that opened it and when that process started (microseconds
  /// since the epoch). A reused process id is another start because the time
  /// differs.
  final int pid;
  final int startedAt;

  /// `program` or `library`.
  final String kind;
  final String version;
  final String path;

  /// Consecutive starts of this same chosen engine that did not reach ready.
  /// One leftover is tried again; the second in a row falls back to 1.76.1.
  final int failures;

  String get key => '$_attemptKeyPrefix$pid.$startedAt';

  Map<String, Object> _json() => {
    'pid': pid,
    'startedAt': startedAt,
    'kind': kind,
    'version': version,
    'path': path,
    'failures': failures,
  };

  static StartupAttempt? _read(Object? data) {
    if (data is! Map) return null;
    final pid = data['pid'];
    final startedAt = data['startedAt'];
    final kind = data['kind'];
    final version = data['version'];
    final path = data['path'];
    final failures = data['failures'];
    if (pid is! int ||
        startedAt is! int ||
        kind is! String ||
        version is! String ||
        path is! String) {
      return null;
    }
    return StartupAttempt(
      pid: pid,
      startedAt: startedAt,
      kind: kind,
      version: version,
      path: path,
      failures: failures is int && failures > 0 ? failures : 1,
    );
  }
}

/// Startup hints only. The running engine still has to report its version, and
/// a remembered config path still has to resolve and have a readable header.
class StartupProbeMemory {
  StartupProbeMemory(this._prefs, {this.onUsed});

  final SharedPreferences _prefs;

  /// Told whenever something remembered stands in for asking rclone.
  final void Function()? onUsed;

  static const _versions = 'rclone_start_version_v1.';
  static const _configs = 'rclone_start_config_v1.';

  /// Asked whether the process that wrote a marker is still alive. Tests
  /// replace it; null uses the system's own answer.
  @visibleForTesting
  static Future<bool> Function(int pid, int startedAt)? processAliveCheck;

  /// False only when the process is known to be gone. Where it cannot be
  /// asked (a build that may not spawn) the marker is kept, never called a
  /// crash.
  static Future<bool> processAlive(int pid, int startedAt) =>
      (processAliveCheck ?? _processAlive)(pid, startedAt);

  static Future<bool> _processAlive(int otherPid, int startedAt) async {
    if (otherPid == pid) return true;
    try {
      if (Platform.isWindows) {
        final r = await Process.run('tasklist', [
          '/FI',
          'PID eq $otherPid',
          '/NH',
        ], stdoutEncoding: utf8);
        return RegExp(
          '(^|\\s)$otherPid(\\s|\$)',
        ).hasMatch('${r.stdout}'.trim());
      }
      final r = await Process.run('kill', ['-0', '$otherPid']);
      return r.exitCode == 0;
    } catch (_) {
      return true;
    }
  }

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

  /// Every marker any process left behind, with its storage key. Living
  /// processes' markers are among them; [processAlive] tells them apart.
  Future<List<({String key, StartupAttempt attempt})>> attempts() async {
    final found = <({String key, StartupAttempt attempt})>[];
    try {
      for (final key in _prefs.getKeys().toList()) {
        if (!key.startsWith(_attemptKeyPrefix)) continue;
        final text = _prefs.get(key);
        if (text is! String) continue;
        final attempt = StartupAttempt._read(jsonDecode(text));
        if (attempt != null) found.add((key: key, attempt: attempt));
      }
    } catch (_) {
      // A damaged marker is ignored, like an absent one.
    }
    return found;
  }

  /// Writes the marker of this process before an older engine is opened.
  /// Returns the key to remove with [started] when it is ready (or the choice
  /// was given up). It is never another process's key.
  Future<String?> starting(StartupAttempt attempt) async {
    try {
      final key = attempt.key;
      await _prefs.setString(key, jsonEncode(attempt._json()));
      return key;
    } catch (_) {
      // Hints must never stop startup.
      return null;
    }
  }

  /// Removes one marker this process wrote; other markers stay.
  Future<void> started(String key) async {
    try {
      await _prefs.remove(key);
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

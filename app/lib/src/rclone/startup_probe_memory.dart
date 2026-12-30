import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart'
    show immutable, kIsWeb, listEquals, visibleForTesting;
import 'package:shared_preferences/shared_preferences.dart';

import 'rclone_version.dart';

const _attemptKeyPrefix = 'rclone_start_attempt_v1.';

/// The start time of a process from its `/proc/<pid>/stat` (field 22, clock
/// ticks since boot), or null when it cannot be read. The process name inside
/// parentheses may contain spaces and parentheses, so the fields start after
/// the last `)`.
int? procStartTicksFromStat(String text) {
  final close = text.lastIndexOf(')');
  if (close < 0) return null;
  final fields = text.substring(close + 2).trim().split(RegExp(r'\s+'));
  if (fields.length < 20) return null;
  return int.tryParse(fields[19]);
}

int? _readProcStartSync(int process) {
  try {
    return procStartTicksFromStat(
      File('/proc/$process/stat').readAsStringSync(),
    );
  } catch (_) {
    return null;
  }
}

Future<int?> _readProcStart(int process) async {
  try {
    return procStartTicksFromStat(
      await File('/proc/$process/stat').readAsString(),
    );
  } catch (_) {
    return null;
  }
}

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
    this.createdAt = 0,
  });

  /// The process that opened it and its process start token: `/proc/<pid>/stat`
  /// start ticks on Linux and Android, else an identity of this process that
  /// differs between process launches. A reused process id is another start
  /// because the token differs.
  final int pid;
  final int startedAt;

  /// `program` or `library`.
  final String kind;
  final String version;
  final String path;

  /// Consecutive starts of this same chosen engine that did not reach ready.
  /// One leftover is tried again; the second in a row falls back to 1.76.1.
  final int failures;

  /// Wall-clock microseconds when the marker was written, for the 10 minute
  /// fallback when a lock file cannot be made. Zero for an older marker.
  final int createdAt;

  String get key => '$_attemptKeyPrefix$pid.$startedAt';

  Map<String, Object> _json() => {
    'pid': pid,
    'startedAt': startedAt,
    'kind': kind,
    'version': version,
    'path': path,
    'failures': failures,
    'createdAt': createdAt,
  };

  static StartupAttempt? _read(Object? data) {
    if (data is! Map) return null;
    final pid = data['pid'];
    final startedAt = data['startedAt'];
    final kind = data['kind'];
    final version = data['version'];
    final path = data['path'];
    final failures = data['failures'];
    final createdAt = data['createdAt'];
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
      createdAt: createdAt is int && createdAt > 0 ? createdAt : 0,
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
  static const _oldAfter = Duration(minutes: 10);

  static final int _fallbackStartedAt = DateTime.now().microsecondsSinceEpoch;

  /// On Linux and Android every isolate of one process reads the same
  /// `/proc/self/stat` start ticks. Elsewhere a process launch gets a time of
  /// its own.
  static final int _selfStartedAt =
      (!kIsWeb && (Platform.isLinux || Platform.isAndroid))
      ? (_readProcStartSync(pid) ?? _fallbackStartedAt)
      : _fallbackStartedAt;

  /// The clock used by the ten minute fallback; tests replace it.
  static DateTime Function() now = DateTime.now;

  /// The operating system the liveness rule is chosen for. Tests replace it.
  @visibleForTesting
  static String Function() platformName = () => Platform.operatingSystem;

  /// Where lock files live. Null uses the system temporary directory.
  @visibleForTesting
  static String? lockFolder;

  /// Asked whether the process that wrote a marker is still alive. Tests
  /// replace it; null uses the system's own answer.
  @visibleForTesting
  static Future<bool> Function(
    StartupAttempt attempt,
    int currentPid,
    int currentStartedAt,
  )?
  processAliveCheck;

  /// Whether [file] can be locked exclusively. Tests replace it; null asks
  /// the system. True means the process that held it is gone.
  @visibleForTesting
  static Future<bool> Function(File file)? canLockFile;

  /// This process's identity, for markers.
  static int get currentProcessId => pid;

  /// The process start token for this process, the same for every isolate of
  /// one process on Android and Linux and different between launches.
  static int get currentProcessStartedAt => _selfStartedAt;

  static final _heldLocks = <String, RandomAccessFile>{};

  /// The lock file of a marker key. One process holds an exclusive lock on it
  /// while its marker stands; the system releases it when that process ends.
  @visibleForTesting
  static String lockPathFor(String key) {
    final base = lockFolder ?? Directory.systemTemp.path;
    final name = key.substring(_attemptKeyPrefix.length);
    return '$base${Platform.pathSeparator}airclone-attempt-$name.lock';
  }

  static bool _usesLock() {
    final os = platformName();
    return os == 'windows' || os == 'macos';
  }

  /// Whether the process that wrote [attempt] is still alive.
  ///
  /// On iOS the app is one process: only this exact `(pid, startedAt)` is
  /// alive. On Linux and Android the start ticks from `/proc/<pid>/stat` are
  /// compared too, so a reused process id with another start time is dead.
  /// On Windows and macOS an exclusive lock file decides; if it cannot be
  /// made, a marker is dead only after ten minutes.
  static Future<bool> processAlive(
    StartupAttempt attempt, {
    required int currentPid,
    required int currentStartedAt,
  }) async {
    if (processAliveCheck case final check?) {
      return check(attempt, currentPid, currentStartedAt);
    }
    final os = platformName();
    if (os == 'ios') {
      return attempt.pid == currentPid && attempt.startedAt == currentStartedAt;
    }
    if (os == 'linux' || os == 'android') {
      if (attempt.pid == currentPid) {
        return attempt.startedAt == currentStartedAt;
      }
      final ticks = await _readProcStart(attempt.pid);
      return ticks != null && ticks == attempt.startedAt;
    }
    if (os == 'windows' || os == 'macos') {
      // A process can lock its own file a second time on macOS, which would
      // call this very start dead.
      if (attempt.pid == currentPid && attempt.startedAt == currentStartedAt) {
        return true;
      }
      return _aliveByLock(attempt);
    }
    return attempt.pid == currentPid && attempt.startedAt == currentStartedAt;
  }

  static Future<bool> _tryLockFile(File file) async {
    final raf = await file.open(mode: FileMode.append);
    try {
      try {
        await raf.lock(FileLock.exclusive);
        await raf.unlock();
        return true;
      } on FileSystemException {
        return false;
      }
    } finally {
      await raf.close();
    }
  }

  static Future<bool> _aliveByLock(StartupAttempt attempt) async {
    final file = File(lockPathFor(attempt.key));
    bool tooOld() {
      if (attempt.createdAt <= 0) return true;
      final age = now().microsecondsSinceEpoch - attempt.createdAt;
      return age > _oldAfter.inMicroseconds;
    }

    try {
      if (!await file.exists()) return !tooOld();
      final canLock = await (canLockFile ?? _tryLockFile)(file);
      return !canLock; // could lock it: the process that held it is gone
    } catch (_) {
      // The lock file cannot be made or opened: only an old marker is dead.
      return !tooOld();
    }
  }

  static Future<void> _holdLock(String key) async {
    if (!_usesLock()) return;
    if (_heldLocks.containsKey(key)) return;
    try {
      final path = lockPathFor(key);
      final dir = Directory(File(path).parent.path);
      if (!await dir.exists()) await dir.create(recursive: true);
      final raf = await File(path).open(mode: FileMode.append);
      try {
        await raf.lock(FileLock.exclusive);
        _heldLocks[key] = raf;
      } catch (_) {
        await raf.close();
      }
    } catch (_) {
      // No lock file: the reader falls back to the ten minute age.
    }
  }

  static Future<void> _releaseLock(String key) async {
    final raf = _heldLocks.remove(key);
    if (raf != null) {
      try {
        await raf.unlock();
      } catch (_) {}
      try {
        await raf.close();
      } catch (_) {}
    }
    try {
      final file = File(lockPathFor(key));
      if (await file.exists()) await file.delete();
    } catch (_) {
      // Another process's lock or a file we cannot remove: harmless.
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

  /// Writes the marker of this process before an older engine is opened, and
  /// holds this process's lock file while it stands. Returns the key to remove
  /// with [started]. It is never another process's key.
  Future<String?> starting(StartupAttempt attempt) async {
    final key = attempt.key;
    try {
      await _holdLock(key);
      await _prefs.setString(key, jsonEncode(attempt._json()));
      return key;
    } catch (_) {
      await _releaseLock(key);
      // Hints must never stop startup.
      return null;
    }
  }

  /// Removes one marker (and its lock file); other markers stay.
  Future<void> started(String key) async {
    try {
      await _prefs.remove(key);
    } catch (_) {
      // As for [_save].
    }
    await _releaseLock(key);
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

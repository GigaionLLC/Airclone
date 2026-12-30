/// The SHA256 of a program that is about to be started.
///
/// An engine is about 85 MB and is checked before every start, so the answer is
/// kept while the app runs, for exactly the file that was read: the same path,
/// size, times and, where there is one, inode. It is never written to disk.
library;

import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

abstract final class ProgramHashes {
  static final _kept = <String, ({String stamp, Future<String?> hash})>{};

  /// Null when the file cannot be read.
  static Future<String?> of(String path) async {
    final stamp = await stampOf(path);
    if (stamp == null) return null;
    final kept = _kept[path];
    // Two starts at once read the file once.
    if (kept != null && kept.stamp == stamp) return kept.hash;
    final hash = read(path);
    final mine = (stamp: stamp, hash: hash);
    _kept[path] = mine;
    final result = await hash;
    // Changed while it was read, or not read: ask again next time.
    if ((result == null || await stampOf(path) != stamp) &&
        _kept[path] == mine) {
      _kept.remove(path);
    }
    return result;
  }

  @visibleForTesting
  static void forget() => _kept.clear();

  /// What tells one state of a file from another. The system's `stat` has the
  /// inode and times to the nanosecond; without it, what Dart says.
  @visibleForTesting
  static Future<String?> stampOf(String path) async {
    final stat = await FileStat.stat(path);
    if (stat.type != FileSystemEntityType.file) return null;
    final dart =
        '${stat.size} ${stat.modified.microsecondsSinceEpoch} '
        '${stat.changed.microsecondsSinceEpoch}';
    final said = Platform.isWindows
        ? null
        : await _run('/usr/bin/stat', [
            ...Platform.isMacOS
                ? ['-L', '-f', '%d %i %z %Fm %Fc']
                : ['-L', '-c', '%d %i %s %.9Y %.9Z'],
            path,
          ]);
    return '$dart ${said?.trim() ?? ''}';
  }

  /// Reads the file. The system's own program does it where there is one: it
  /// uses the processor's SHA instructions and is several times faster than
  /// Dart. Either way the thread that draws is left alone.
  @visibleForTesting
  static Future<String?> Function(String path) read = _read;

  static Future<String?> _read(String path) async =>
      await system(path) ?? await inDart(path);

  @visibleForTesting
  static Future<String?> system(String path) async {
    final String? said;
    if (Platform.isWindows) {
      final windows = Platform.environment['SystemRoot'];
      if (windows == null) return null;
      said = await _run('$windows\\System32\\certutil.exe', [
        '-hashfile',
        path.replaceAll('/', r'\'),
        'SHA256',
      ]);
    } else if (Platform.isMacOS) {
      said = await _run('/usr/bin/openssl', ['dgst', '-sha256', '-r', path]);
    } else if (Platform.isLinux) {
      said = await _run('/usr/bin/sha256sum', ['--', path]);
    } else {
      return null;
    }
    return said == null ? null : parse(said, windows: Platform.isWindows);
  }

  /// The hash in what such a program prints. certutil gives it a line of its
  /// own, old ones with spaces; the others start their line with it.
  @visibleForTesting
  static String? parse(String said, {required bool windows}) {
    final hex = RegExp(r'^[0-9a-f]{64}$');
    for (var line in said.split('\n')) {
      line = line.trim().toLowerCase();
      // sha256sum marks a line whose file name it had to escape.
      if (line.startsWith(r'\')) line = line.substring(1);
      line = windows ? line.replaceAll(' ', '') : line.split(' ').first;
      if (hex.hasMatch(line)) return line;
    }
    return null;
  }

  @visibleForTesting
  static Future<String?> inDart(String path) async {
    try {
      return await Isolate.run(
        () async => (await sha256.bind(File(path).openRead()).first).toString(),
      );
    } catch (_) {
      return null;
    }
  }

  static Future<String?> _run(String program, List<String> args) async {
    try {
      final done = await Process.run(program, args);
      return done.exitCode == 0 ? '${done.stdout}' : null;
    } catch (_) {
      return null;
    }
  }
}

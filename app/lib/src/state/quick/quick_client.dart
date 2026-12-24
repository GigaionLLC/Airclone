/// Servers that are used without being in `rclone.conf`.
///
/// Everywhere in the app such a server is a remote with a name of its own, such as
/// `anna@files.example.com`. rclone does not know that name. Only here, on the way
/// to the engine, it is replaced by a connection string with the login. A part of
/// the app that goes another way gets "not found" from rclone, and leaks nothing.
library;

import 'dart:async';
import 'dart:io';

import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The servers in use, by the name the app has for them.
class QuickTable {
  final _specs = <String, String>{};
  final _secrets = <String>{};

  /// What rclone calls them in its answers, `:sftp{1OUF8}`. It says nothing about
  /// the login, and stays when a server is gone: the list of copies still has it.
  final _short = <String, String>{};

  /// Every name there was, for what is written down later.
  final _names = <String>{};

  bool get isEmpty => _specs.isEmpty;
  bool has(String name) => _specs.containsKey(name);

  /// [settings] as rclone wants them, with passwords that are obscured already.
  void put(
    String name,
    String type,
    Map<String, String> settings, {
    Iterable<String> secrets = const [],
  }) {
    _names.add(name);
    _specs[name] = connectionString(type, settings);
    _secrets.addAll(secrets.where((s) => s.length > 3));
  }

  void remove(String name) => _specs.remove(name);

  /// Whether [key], a name or what a remote starts with, is one that must not be
  /// remembered after Airclone closes.
  bool isPassing(String key) => _names.contains(key.split(':').first);

  /// [name] is in the config now.
  void isSaved(String name) => _names.remove(name);

  void learn(String short, String name) => _short[short] = name;

  /// The name that [fs] starts with, or null when it is no such server.
  String? nameIn(String fs) {
    for (final name in _specs.keys) {
      if (fs.startsWith('$name:') || fs.startsWith('$name,')) return name;
    }
    return null;
  }

  String swapped(String fs) {
    final name = nameIn(fs);
    return name == null ? fs : '${_specs[name]}${fs.substring(name.length)}';
  }

  /// Where a request says which remote it is about. Nothing else is replaced: a
  /// file can be called anything.
  static const _keys = {
    'fs',
    'srcFs',
    'dstFs',
    'path1',
    'path2',
    'BackupDir',
    'CompareDest',
    'CopyDest',
    'backupdir1',
    'backupdir2',
  };

  Object? toEngine(Object? value, [String key = '']) => switch (value) {
    final String v => _keys.contains(key) ? swapped(v) : v,
    final Map<dynamic, dynamic> v => <String, dynamic>{
      for (final e in v.entries) '${e.key}': toEngine(e.value, '${e.key}'),
    },
    final List<dynamic> v => [for (final i in v) toEngine(i, key)],
    _ => value,
  };

  Object? fromEngine(Object? value) => switch (value) {
    final String v => clean(v),
    final Map<dynamic, dynamic> v => <String, dynamic>{
      for (final e in v.entries) '${e.key}': fromEngine(e.value),
    },
    final List<dynamic> v => [for (final i in v) fromEngine(i)],
    _ => value,
  };

  static final _shortForm = RegExp(r':[a-z0-9]+\{[\w-]+\}');

  /// [text] with the names of the app, and without any of the logins.
  String clean(String text) {
    var out = text;
    for (final e in _specs.entries) {
      out = out.replaceAll(e.value, e.key);
    }
    for (final s in _secrets) {
      out = out.replaceAll(s, '•••');
    }
    return out.contains('{')
        ? out.replaceAllMapped(_shortForm, (m) => _short[m[0]] ?? m[0]!)
        : out;
  }
}

/// A remote on the spot, up to where its path starts. rclone reads a quoted value
/// to the next single quote, and two of them as one.
@visibleForTesting
String connectionString(String type, Map<String, String> settings) => [
  ':$type',
  for (final e in settings.entries)
    "${e.key}='${e.value.replaceAll("'", "''")}'",
].join(',');

final quickTableProvider = Provider<QuickTable>((_) => QuickTable());

/// The engine itself, for what must not reach such a server: the Web UI, and
/// commands that start another rclone, whose arguments every program could read.
RcloneClient engineBehind(RcloneClient client) =>
    client is QuickClient ? client.engine : client;

class QuickClient implements RcloneClient, ObjectUploader {
  QuickClient(this.engine, this.table);

  final RcloneClient engine;
  final QuickTable table;

  /// rclone's own file server refuses such remotes, so these files come from a
  /// small server of ours, as on a phone.
  LibrcloneObjectServer? _files;
  Directory? _cache;

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    if (table.isEmpty) return engine.rpc(method, params ?? const {});
    try {
      final answer = await engine.rpc(
        method,
        table.toEngine(params ?? const <String, dynamic>{})!
            as Map<String, dynamic>,
      );
      // It has names of files only, and can be long.
      return method == 'operations/list'
          ? answer
          : table.fromEngine(answer)! as Map<String, dynamic>;
    } on RcloneException catch (e) {
      throw RcloneException(
        e.method,
        table.clean(e.message),
        statusCode: e.statusCode,
      );
    }
  }

  @override
  Future<void> putObject(
    String fs,
    String remote,
    Stream<List<int>> bytes, {
    int? length,
  }) async {
    try {
      await (engine as ObjectUploader).putObject(
        table.swapped(fs),
        remote,
        bytes,
        length: length,
      );
    } on RcloneException catch (e) {
      throw RcloneException(
        e.method,
        table.clean(e.message),
        statusCode: e.statusCode,
      );
    }
  }

  @override
  ObjectRef objectRef(String fs, String remote) {
    if (table.nameIn(fs) == null) return engine.objectRef(fs, remote);
    final files = _files;
    if (files == null || !files.isRunning) {
      throw UnsupportedError('The files of this server cannot be shown yet.');
    }
    return isPlaylistExt(remote.split('.').last.toLowerCase())
        ? files.objectRefPathShaped(fs, remote)
        : files.objectRef(fs, remote);
  }

  /// Makes [objectRef] work. Without it everything else still does.
  Future<void> openFiles() async {
    if (_files != null) return;
    try {
      final cache = _cache = await Directory.systemTemp.createTemp(
        'airclone-quick-',
      );
      final files = _files = LibrcloneObjectServer(
        rpc: rpc,
        cacheDir: cache.path,
      );
      await files.start();
    } catch (_) {
      _files = null;
    }
  }

  /// Also throws away what was read of such a server.
  Future<void> closeFiles() async {
    final (files, cache) = (_files, _cache);
    _files = _cache = null;
    try {
      await files?.stop();
    } catch (_) {
      // The engine is gone, and its servers with it.
    }
    try {
      await cache?.delete(recursive: true);
    } catch (_) {
      // Still being read; it is in the folder for temporary files.
    }
  }

  @override
  Future<void> start() async {
    await engine.start();
    if (!table.isEmpty) await openFiles();
  }

  @override
  Future<void> quit() async {
    await closeFiles();
    await engine.quit();
  }

  @override
  Future<void> restart() async {
    await quit();
    await start();
  }

  @override
  Future<EngineStatus> status() => engine.status();
}

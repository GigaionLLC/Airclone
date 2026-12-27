/// Follows remotes that wrap others to every place a path can reach.
library;

import 'package:airclone_rc/airclone_rc.dart';

import 'name_conflict.dart' show placeOf;
import 'remote_nature.dart' show Natures;

/// What one place may reach: named remote places and folders of this computer.
class Reach {
  /// Places as [placeOf] writes them, through wrappers whose names map
  /// one-to-one (alias, union, combine, chunker, compress, hasher).
  final List<List<String>> ways = [];

  /// Places behind a crypt: its names cannot be matched one by one, so the
  /// whole folder there counts.
  final List<List<String>> opaqueWays = [];

  /// Folders of this computer that the path may touch, as paths.
  final List<String> disks = [];

  /// Some remote in the chain did not say what it is.
  bool unknown = false;
}

/// Reads the settings of the remotes a path goes through, once each.
class RemoteReach {
  RemoteReach(this.client, {this.realPath});

  final RcloneClient client;

  /// Resolves a folder of this computer to its real path, when it can.
  final Future<String?> Function(String path)? realPath;

  final _configs = <String, Map<String, dynamic>?>{};

  Future<Map<String, dynamic>?> _config(String name) async {
    if (_configs.containsKey(name)) return _configs[name];
    try {
      final found = await RcApi(client).config.get(name);
      return _configs[name] = found.isEmpty ? null : found;
    } catch (_) {
      return _configs[name] = null;
    }
  }

  /// Every place [fs] at [path] leads to.
  Future<Reach> of(String fs, String path) async {
    final reach = Reach();
    await _walk(_join(fs, path), reach, opaque: false, depth: 0);
    return reach;
  }

  Future<void> _walk(
    String at,
    Reach reach, {
    required bool opaque,
    required int depth,
  }) async {
    final ways = opaque ? reach.opaqueWays : reach.ways;
    if (at.isEmpty) {
      reach.unknown = true;
      return;
    }
    ways.add(placeOf(at));
    if (Natures.isDisk(at)) {
      await _addDisk(at, reach, opaque: opaque);
      return;
    }
    if (depth >= 8) {
      reach.unknown = true;
      return;
    }
    final parts = placeOf(at);
    final head = parts.first;
    final tail = parts.skip(1).join('/');
    final (:name, :options) = Natures.partsOf(head);
    final Map<String, dynamic> config;
    if (name.startsWith(':')) {
      config = {'type': name.substring(1), ...options};
    } else {
      final read = await _config(name);
      if (read == null) {
        reach.unknown = true;
        return;
      }
      config = {...read, ...options};
    }
    final type = config['type'];
    if (type == 'local') {
      final root = head.endsWith('/') && !RegExp(r'^[A-Za-z]:/$').hasMatch(head)
          ? '/'
          : '';
      final disk = '$root$tail';
      if (disk.isNotEmpty) await _addDisk(disk, reach, opaque: opaque);
      return;
    }
    if (type == 'crypt') {
      final behind = config['remote'];
      if (behind is! String || behind.isEmpty) {
        reach.unknown = true;
        return;
      }
      // Its names are encrypted, so anything below the folder it names counts.
      await _walk(behind, reach, opaque: true, depth: depth + 1);
      return;
    }
    if (const {'alias', 'chunker', 'compress', 'hasher'}.contains(type)) {
      final behind = config['remote'];
      if (behind is! String || behind.isEmpty) {
        reach.unknown = true;
        return;
      }
      await _walk(_join(behind, tail), reach, opaque: opaque, depth: depth + 1);
      return;
    }
    if (type == 'union') {
      final raw = config['upstreams'];
      final ups = raw is String ? splitUpstreams(raw) : const <String>[];
      if (ups.isEmpty) {
        reach.unknown = true;
        return;
      }
      for (final up in ups) {
        await _walk(
          _join(_upstream(up), tail),
          reach,
          opaque: opaque,
          depth: depth + 1,
        );
      }
      return;
    }
    if (type == 'combine') {
      final raw = config['upstreams'];
      final ups = raw is String ? splitUpstreams(raw) : const <String>[];
      if (ups.isEmpty) {
        reach.unknown = true;
        return;
      }
      final slash = tail.indexOf('/');
      final first = slash < 0 ? tail : tail.substring(0, slash);
      final rest = slash < 0 ? '' : tail.substring(slash + 1);
      var matched = false;
      for (final up in ups) {
        final at = up.indexOf('=');
        if (at <= 0) continue;
        if (first.isNotEmpty && up.substring(0, at) == first) {
          matched = true;
          await _walk(
            _join(_upstream(up.substring(at + 1)), rest),
            reach,
            opaque: opaque,
            depth: depth + 1,
          );
        }
      }
      if (!matched) {
        // Its top, or a name no upstream owns: any of them may be touched.
        for (final up in ups) {
          final at = up.indexOf('=');
          await _walk(
            _upstream(at < 0 ? up : up.substring(at + 1)),
            reach,
            opaque: opaque,
            depth: depth + 1,
          );
        }
      }
      return;
    }
    final behind = config['remote'];
    if (behind is String && behind.isNotEmpty) {
      // A type this list does not know yet, such as cache or archive, names
      // what it wraps the way an alias does.
      await _walk(_join(behind, tail), reach, opaque: opaque, depth: depth + 1);
      return;
    }
    if (config['upstreams'] != null) {
      reach.unknown = true;
    }
  }

  static final _use = RegExp(r':(ro|nc|writeback(=\d+)?)$');

  static String _upstream(String value) => value.replaceFirst(_use, '');

  Future<void> _addDisk(
    String disk,
    Reach reach, {
    required bool opaque,
  }) async {
    final clean = _clean(disk);
    final ways = opaque ? reach.opaqueWays : reach.ways;
    ways.add(placeOf(clean));
    if (!opaque) reach.disks.add(clean);
    String? real;
    try {
      real = await realPath?.call(clean);
    } catch (_) {
      // Keep the clean path when the disk cannot be resolved.
    }
    if (real != null && real.isNotEmpty && real != clean) {
      ways.add(placeOf(real));
    }
  }

  static String _join(String fs, String path) {
    if (path.isEmpty) return fs;
    if (fs.endsWith(':') || fs.endsWith('/')) return '$fs$path';
    return '$fs/$path';
  }

  static String _clean(String path) => path.replaceAll(r'\', '/');

  /// The items of an `upstreams` option as the engine writes them: spaces
  /// between them, quotes around one that has a space.
  static List<String> splitUpstreams(String text) {
    final out = <String>[];
    final now = StringBuffer();
    var quoted = false;
    for (var i = 0; i < text.length; i++) {
      final c = text[i];
      if (c == '"') {
        if (quoted && i + 1 < text.length && text[i + 1] == '"') {
          now.write(c);
          i++;
        } else {
          quoted = !quoted;
        }
      } else if (c == ' ' && !quoted) {
        if (now.isNotEmpty) out.add('$now');
        now.clear();
      } else {
        now.write(c);
      }
    }
    if (now.isNotEmpty) out.add('$now');
    return out;
  }
}

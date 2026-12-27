/// Files and folders of Airclone and rclone that assistants never see or change.
library;

import 'dart:io';

import 'package:airclone_rc/airclone_rc.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../state/disk_identity.dart';
import '../state/host_platform.dart';
import '../state/remote_reach.dart';

/// The plain refusal for a change on protected files or a folder holding them.
const kOwnFilesMessage =
    "This folder holds Airclone's own files. An assistant cannot copy, move, "
    'rename or delete it.';

/// The real paths of files and folders that are closed to assistants.
class ProtectedPaths {
  ProtectedPaths(this.paths);

  /// Normalized real paths: `/` between names, no trailing slash.
  final List<String> paths;

  bool get isEmpty => paths.isEmpty;

  static bool get _caseBlind => HostPlatform.isWindows || HostPlatform.isMacOS;

  static String _fold(String path) => _caseBlind ? path.toLowerCase() : path;

  static bool _within(String child, String parent) {
    final c = _fold(child);
    final p = _fold(parent);
    if (c == p) return true;
    return c.startsWith(p.endsWith('/') ? p : '$p/');
  }

  /// Whether [path] is one of [paths] or is inside one of them.
  bool inside(String path) => paths.any((p) => _within(path, p));

  /// Whether [path] is one of [paths], or is a folder that holds one of them.
  bool contains(String path) => paths.any((p) => _within(p, path));

  /// Resolves links and cleans [raw] for comparison with [paths].
  static Future<String> normalize(String raw) async {
    var path = raw.replaceAll(r'\', '/');
    try {
      final real = await realPath(path);
      if (real != null && real.isNotEmpty) path = real;
    } catch (_) {
      // Keep the given path.
    }
    path = path.replaceAll(RegExp('/+'), '/');
    if (path.length > 1 &&
        path.endsWith('/') &&
        !RegExp(r'^[A-Za-z]:/$').hasMatch(path)) {
      path = path.substring(0, path.length - 1);
    }
    if (path.length >= 2 && path[1] == ':') {
      path = '${path[0].toUpperCase()}${path.substring(1)}';
    }
    return path;
  }

  static Future<bool> _exists(String path) async {
    try {
      return await FileSystemEntity.type(path, followLinks: false) !=
          FileSystemEntityType.notFound;
    } catch (_) {
      return false;
    }
  }

  static String _basename(String path) {
    final cut = path.lastIndexOf(RegExp(r'[/\\]'));
    return cut < 0 ? path : path.substring(cut + 1);
  }

  static String? _parent(String path) {
    final cut = path.lastIndexOf(RegExp(r'[/\\]'));
    if (cut <= 0) return null;
    return path.substring(0, cut);
  }

  /// Reads the engine's config path once and adds every other config file
  /// Airclone can place or knows, the backups, and [appFolders].
  static Future<ProtectedPaths> compute({
    required RcloneClient? client,
    required Iterable<String> appFolders,
  }) async {
    final always = <String>[...appFolders];
    final ifThere = <String>[];

    if (client != null) {
      try {
        final res = await RcApi(client).config.paths();
        final config = res['config'];
        if (config is String && config.isNotEmpty) {
          always.add(config);
          final parent = _parent(config);
          if (parent != null && _basename(parent).toLowerCase() == 'rclone') {
            always.add(parent);
          }
        }
      } catch (_) {
        // No path from this engine.
      }
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final override = prefs.getString('configPath');
      if (override != null && override.isNotEmpty) ifThere.add(override);
    } catch (_) {
      // No override known.
    }
    final env = HostPlatform.environment;
    if (HostPlatform.isWindows) {
      final appData = env['APPDATA'];
      if (appData != null && appData.isNotEmpty) {
        ifThere.add('$appData/rclone/rclone.conf');
      }
      final profile = env['USERPROFILE'];
      if (profile != null && profile.isNotEmpty) {
        ifThere.add('$profile/.config/rclone/rclone.conf');
        ifThere.add('$profile/.rclone.conf');
      }
    } else {
      final xdg = env['XDG_CONFIG_HOME'];
      final home = env['HOME'];
      if (xdg != null && xdg.isNotEmpty) {
        ifThere.add('$xdg/rclone/rclone.conf');
      }
      if (home != null && home.isNotEmpty) {
        ifThere.add('$home/.config/rclone/rclone.conf');
        ifThere.add('$home/.rclone.conf');
        if (HostPlatform.isMacOS) {
          ifThere.add('$home/Library/Application Support/rclone/rclone.conf');
        }
      }
    }
    final fromEnv = env['RCLONE_CONFIG'];
    if (fromEnv != null && fromEnv.isNotEmpty) ifThere.add(fromEnv);

    final raw = <String>[...always];
    for (final path in ifThere) {
      if (await _exists(path)) raw.add(path);
    }
    final out = <String>[];
    for (final path in raw) {
      if (path.isEmpty) continue;
      final normalized = await normalize(path);
      if (!out.contains(normalized)) out.add(normalized);
    }
    return ProtectedPaths(out);
  }
}

/// Maps remote places to disk folders and answers questions about [paths].
class OwnFiles {
  OwnFiles(this.paths, this.reach);

  final ProtectedPaths paths;
  final RemoteReach reach;

  /// Real disk folders [fs] at [path] maps to, when known.
  Future<List<String>> rootsOf(String fs, String path) async {
    if (paths.isEmpty) return const [];
    final found = await reach.of(fs, path);
    final out = <String>[];
    for (final disk in found.disks) {
      final normalized = await ProtectedPaths.normalize(disk);
      if (!out.contains(normalized)) out.add(normalized);
    }
    return out;
  }

  Future<bool> isProtected(String fs, String path) async =>
      (await rootsOf(fs, path)).any(paths.inside);

  Future<bool> containsProtected(String fs, String path) async =>
      (await rootsOf(fs, path)).any(paths.contains);

  /// Whether [rel] below one of [roots] is itself protected.
  bool childProtected(Iterable<String> roots, String rel) {
    if (rel.isEmpty) return false;
    for (final root in roots) {
      final base = root.endsWith('/')
          ? root.substring(0, root.length - 1)
          : root;
      if (paths.inside('$base/$rel')) return true;
    }
    return false;
  }
}

import 'dart:convert';
import 'dart:io';

import 'package:airclone_rc/airclone_rc.dart';

import '../rclone/models/remote.dart';
import 'disk_identity.dart';
import 'file_ops.dart';
import 'host_platform.dart';
import 'same_place.dart';

const replacementChanged =
    'The destination changed or could not be checked. Nothing was replaced. '
    'Open the folder and try again.';

/// How long a look at the destination may hold anything up.
const replacementCheckWait = Duration(seconds: 10);

/// What was present when a person was asked to replace a destination: a file,
/// or a folder and what lies directly in it. Compare it with a fresh view just
/// before handing the write to rclone.
///
/// It refuses only for what it saw. What could not be looked at in time is
/// replaced as the person asked.
class ReplacementCheck {
  ReplacementCheck._(
    this._client,
    this._at,
    this._local,
    this._before, {
    this._partial = false,
    this._isDir,
    this._folderExists,
  });

  final RcloneClient _client;
  final Place _at;
  final String? _local;
  final bool _partial;
  final bool? _isDir;
  final Future<bool> Function()? _folderExists;

  /// Null where nothing could be looked at.
  final String? _before;
  String? get seen => _before;

  static Future<ReplacementCheck> capture(
    RcloneClient client,
    Place at, {
    bool partial = false,
    bool? isDir,
    Future<bool> Function()? folderExists,
  }) async {
    String? local;
    try {
      if (!HostPlatform.isWeb) {
        local = (await SamePlace(client).diskPath(at)).path;
      }
    } catch (_) {
      // Looked at through the engine alone.
    }
    return ReplacementCheck._(
      client,
      at,
      local,
      await _stamp(
        client,
        at,
        local,
        partial: partial,
        isDir: isDir,
        folderExists: folderExists,
      ),
      partial: partial,
      isDir: isDir,
      folderExists: folderExists,
    );
  }

  Future<bool> stillApproved(RcloneClient? client, {String? ignoring}) async {
    if (!identical(client, _client)) return false;
    if (_before == null) return true;
    final now = await _stamp(
      _client,
      _at,
      _local,
      ignoring: ignoring,
      partial: _partial,
      isDir: _isDir,
      folderExists: _folderExists,
    ).timeout(replacementCheckWait, onTimeout: () => null);
    return now == null || now == _before;
  }

  /// What is there now, or null when it cannot be told.
  static Future<String?> _stamp(
    RcloneClient client,
    Place at,
    String? local, {
    String? ignoring,
    bool partial = false,
    bool? isDir,
    Future<bool> Function()? folderExists,
  }) async {
    try {
      Map<String, dynamic>? item;
      bool folder;
      if (partial && isDir == true) {
        final there = folderExists == null ? true : await folderExists();
        if (!there) return 'gone';
        folder = true;
        item = {
          'Path': at.path,
          'Name': at.path.split('/').last,
          'IsDir': true,
          'Size': 0,
        };
      } else {
        // No checksum: some storage reads the whole file for one.
        // On a partial folder the name is looked up as a file only:
        // filesOnly makes a missing name a plain NewObject miss instead of a
        // parent listing.
        final answer = await client.rpc('operations/stat', {
          'fs': at.fs,
          'remote': at.path,
          if (partial && isDir == false) 'opt': {'filesOnly': true},
        });
        final raw = answer['item'];
        if (raw == null) return 'gone';
        if (raw is! Map || raw['IsDir'] is! bool) return null;
        item = raw.cast<String, dynamic>();
        folder = item['IsDir'] == true;
      }
      final disk = await _diskStamp(local, folder: folder);

      final contents = <String>[];
      if (folder) {
        // Where the storage asks for each file's time by itself, they are left
        // out.
        var slowTime = false;
        if (local == null) {
          try {
            final features = (await RcApi(
              client,
            ).operations.fsInfo(at.fs))['Features'];
            slowTime = features is Map && features['SlowModTime'] == true;
          } on RcloneException {
            // Asked for as usual.
          }
        }
        final list = (await client.rpc('operations/list', {
          'fs': at.path.isEmpty
              ? at.fs
              : folderFs(Remote(name: '', type: '', fs: at.fs), at.path),
          'remote': '',
          'opt': {'noModTime': slowTime, 'noMimeType': true},
        }))['list'];
        if (list is! List) return null;
        for (final entry in list) {
          if (entry is! Map || entry['Path'] is! String) return null;
          if (entry['Path'] == ignoring) continue;
          // A folder's time says little: some storage makes it up on asking.
          contents.add(
            jsonEncode(_fields(entry, skipTime: entry['IsDir'] == true)),
          );
        }
        contents.sort();
      }
      return jsonEncode([_fields(item, skipTime: folder), disk, contents]);
    } catch (_) {
      return null;
    }
  }

  static List<Object?> _fields(Map entry, {bool skipTime = false}) => [
    entry['Path'],
    entry['Name'],
    entry['IsDir'],
    entry['Size'],
    if (!skipTime) entry['ModTime'],
    entry['ID'],
    entry['OrigID'],
  ];

  static Future<List<Object?>?> _diskStamp(
    String? path, {
    required bool folder,
  }) async {
    if (path == null) return null;
    final stat = await FileStat.stat(path);
    // Seen: something else is there now.
    if (await FileSystemEntity.type(path, followLinks: false) !=
        (folder ? FileSystemEntityType.directory : FileSystemEntityType.file)) {
      return const ['another kind'];
    }
    return [
      await diskIdentity(path),
      if (!folder) ...[
        stat.size,
        stat.changed.microsecondsSinceEpoch,
        stat.modified.microsecondsSinceEpoch,
      ],
    ];
  }
}

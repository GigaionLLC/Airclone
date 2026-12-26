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

/// What was present when a person was asked to replace a destination. Compare
/// it with a fresh view just before handing the write to rclone.
class ReplacementCheck {
  ReplacementCheck._(this._client, this._at, this._local, this._before);

  final RcloneClient _client;
  final Place _at;
  final String? _local;
  final String? _before;

  static Future<ReplacementCheck> capture(RcloneClient client, Place at) async {
    final local = HostPlatform.isWeb
        ? null
        : (await SamePlace(client).diskPath(at)).path;
    return ReplacementCheck._(
      client,
      at,
      local,
      await _stamp(client, at, local),
    );
  }

  Future<bool> stillApproved(RcloneClient? client, {String? ignoring}) async =>
      identical(client, _client) &&
      _before != null &&
      _before == await _stamp(_client, _at, _local, ignoring: ignoring);

  static Future<String?> _stamp(
    RcloneClient client,
    Place at,
    String? local, {
    String? ignoring,
  }) async {
    try {
      final item = (await client.rpc('operations/stat', {
        'fs': at.fs,
        'remote': at.path,
        'opt': {'showHash': local == null},
      }))['item'];
      if (item is! Map || item['IsDir'] is! bool) return null;
      final folder = item['IsDir'] == true;
      final disk = await _diskStamp(local, folder: folder);
      if (local != null && disk == null) return null;
      if (!folder &&
          disk == null &&
          item['ModTime'] == null &&
          item['ID'] == null &&
          item['Hashes'] == null) {
        return null;
      }

      final contents = <String>[];
      if (folder) {
        final list = (await client.rpc('operations/list', {
          'fs': at.path.isEmpty
              ? at.fs
              : folderFs(Remote(name: '', type: '', fs: at.fs), at.path),
          'remote': '',
          'opt': {'recurse': true},
        }))['list'];
        if (list is! List) return null;
        for (final entry in list) {
          if (entry is! Map || entry['Path'] is! String) return null;
          final path = entry['Path'] as String;
          if (ignoring != null &&
              (path == ignoring || path.startsWith('$ignoring/'))) {
            continue;
          }
          contents.add(jsonEncode(_fields(entry)));
        }
        contents.sort();
      }
      return jsonEncode([_fields(item, skipTime: folder), disk, contents]);
    } catch (_) {
      return null;
    }
  }

  static List<Object?> _fields(Map entry, {bool skipTime = false}) {
    final hashes = entry['Hashes'];
    return [
      entry['Path'],
      entry['Name'],
      entry['IsDir'],
      entry['Size'],
      if (!skipTime) entry['ModTime'],
      entry['ID'],
      entry['OrigID'],
      if (hashes is Map)
        [
          for (final key in hashes.keys.whereType<String>().toList()..sort())
            [key, hashes[key]],
        ],
    ];
  }

  static Future<List<Object?>?> _diskStamp(
    String? path, {
    required bool folder,
  }) async {
    if (path == null) return null;
    final type = await FileSystemEntity.type(path, followLinks: false);
    if (type !=
        (folder ? FileSystemEntityType.directory : FileSystemEntityType.file)) {
      return null;
    }
    final id = await diskIdentity(path);
    final stat = await FileStat.stat(path);
    if (stat.type != type) return null;
    return [
      id,
      if (!folder) ...[
        stat.size,
        stat.changed.microsecondsSinceEpoch,
        stat.modified.microsecondsSinceEpoch,
      ],
    ];
  }
}

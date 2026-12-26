/// The places a command from outside can be about: the saved remotes, and the
/// folders and disks of this computer that Airclone shows.
library;

import 'dart:convert';

import 'package:airclone_rc/airclone_rc.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../rclone/models/remote.dart';
import 'bucket_folders.dart';
import 'cloud_folders.dart' show kCloudFolderKey;
import 'disk_identity.dart' as disk;
import 'host_platform.dart';
import 'name_conflict.dart';
import 'remote_nature.dart';

@immutable
class SavedPlace {
  const SavedPlace({required this.remote, required this.label, this.root = ''});

  final Remote remote;
  final String label;

  /// The folder of [remote] that this is; empty for all of it.
  final String root;

  /// The same as long as the name and the folder are.
  String get id =>
      'p_${_hash([remote.isLocal ? 'disk' : 'cloud', remote.isLocal ? remote.fs : remote.name, root]).substring(0, 12)}';
}

String _hash(Object? what) =>
    sha256.convert(utf8.encode(jsonEncode(what))).toString();

/// What a remote leads to, read from the settings of it and of those behind it.
typedef _Lead = ({String text, bool mayHaveLinks, bool followsLinks});

/// The places as they are at one moment. Read anew for each command, so nothing
/// is decided by a config that has changed since.
class PlaceCatalog {
  PlaceCatalog(
    Map<String, dynamic> dump, {
    List<Remote> local = const [],
    this.realPath = disk.realPath,
    this.identity = disk.diskIdentity,
  }) : _dump = dump {
    final names = dump.keys.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    all = [
      for (final name in names) SavedPlace(remote: _saved(name), label: name),
      for (final r in {for (final r in local) r.fs: r}.values)
        SavedPlace(remote: r, label: r.name),
    ];
  }

  static Future<PlaceCatalog> read(
    RcloneClient client, {
    List<Remote> local = const [],
  }) async => PlaceCatalog(await RcApi(client).config.dump(), local: local);

  /// Holds passwords. It stays in here.
  final Map<String, dynamic> _dump;
  final disk.RealPath realPath;
  final disk.DiskIdentity identity;

  /// Every saved place. Those of Quick Connect are not in the config, and so not
  /// in here.
  late final List<SavedPlace> all;

  Remote _saved(String name) {
    final config = _dump[name];
    final type = config is Map ? config['type'] : null;
    return Remote(
      name: name,
      type: type is String ? type : 'unknown',
      fs: '$name:',
    );
  }

  /// The saved remote [name] with its folder [root], or null when it is gone.
  SavedPlace? cloud(String name, {String root = '', required String label}) =>
      _dump.containsKey(name)
      ? SavedPlace(remote: _saved(name), root: root, label: label)
      : null;

  /// Says where [place] leads. It is another one when the remote was set up anew
  /// or edited, or the folder was replaced. Null when that cannot be told.
  Future<String?> binding(SavedPlace place) async {
    if (!place.remote.isLocal) {
      return _hash([_lead(place.remote.name).text, place.root]);
    }
    final path = await realPath('${place.remote.fs}${place.root}');
    if (path == null) return null;
    var id = await identity(path);
    // On Linux and macOS a disk can get another number each time the computer
    // starts. What is behind that stays.
    if (id != null && !HostPlatform.isWindows) {
      id = id.substring(id.indexOf(':') + 1);
    }
    return _hash([path, id]);
  }

  /// Whether a folder in [place] can be a link to somewhere else: on a disk, on
  /// an SFTP server, and where it is not known what is behind it.
  bool mayHaveLinks(SavedPlace place) =>
      place.remote.isLocal || _lead(place.remote.name).mayHaveLinks;

  /// Whether the settings tell the engine to go into links on a disk.
  bool followsLinks(SavedPlace place) =>
      !place.remote.isLocal && _lead(place.remote.name).followsLinks;

  /// The engine writes these by itself, or they are only for the eye.
  static final _passing = RegExp(
    'token|cookie|session|^client_(uid|salted)|^authorization|sum_command\$|'
    '^(master_key|shell_type|host_keys|version|description|$kCloudFolderKey)\$',
  );

  _Lead _lead(String first) {
    final seen = <String>{};
    final text = <Object?>[];
    var links = false;
    var follows = false;
    void visit(String name) {
      if (!seen.add(name)) return;
      final config = _dump[name];
      if (config is! Map) {
        links = true;
        return;
      }
      final type = config['type'];
      final keys = [for (final k in config.keys) '$k']..sort();
      text.add([
        name,
        for (final k in keys)
          if (!_passing.hasMatch(k)) [k, '${config[k]}'],
        _account(type, config['token']),
      ]);
      if (type == 'local' || type == 'sftp') links = true;
      if (const {
        'true',
        't',
        '1',
      }.contains('${config['copy_links']}'.toLowerCase())) {
        follows = true;
      }
      final behind = [
        if (config['remote'] case final String to) to,
        for (final key in const ['upstreams', 'remotes'])
          if (config[key] case final String all)
            for (final up in BucketFolders.splitUpstreams(all))
              type == 'combine' ? up.substring(up.indexOf('=') + 1) : up,
      ];
      for (final to in behind) {
        if (to.toLowerCase().contains('copy_links')) follows = true;
        // A folder of this computer, or a remote that is not in the config.
        if (Natures.isDisk(to) || to.startsWith(':')) {
          links = true;
          continue;
        }
        visit(Natures.partsOf(to.substring(0, remoteEnd(to))).name);
      }
    }

    visit(first);
    return (text: jsonEncode(text), mayHaveLinks: links, followsLinks: follows);
  }

  /// What tells one account from another in a [token], with the services where it
  /// stays the same until somebody signs in again.
  static String _account(Object? type, Object? token) {
    if (!const {'drive', 'dropbox', 'google photos', 'zoho'}.contains(type)) {
      return '';
    }
    try {
      return '${(jsonDecode('$token') as Map)['refresh_token'] ?? ''}';
    } catch (_) {
      return '';
    }
  }
}

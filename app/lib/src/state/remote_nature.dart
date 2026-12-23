import 'dart:convert';

import 'package:airclone_rc/airclone_rc.dart';

import 'name_conflict.dart';
import 'same_place.dart';

/// What is behind a remote, as far as it matters for finding out whether two
/// of them lead to one place (see [SamePlace]).
class Nature {
  const Nature({this.onDisk = false, this.type, this.vendor, this.config = ''});

  /// A folder of this computer, or what looks like one.
  final bool onDisk;

  /// The engine's name for the kind of remote, null when it is not known. Of an
  /// alias or a crypt it is that of the remote it leads to.
  final String? type;
  final String? vendor;

  /// Everything that is set for it. It differs once the remote was edited. Can
  /// hold a password: only for a hash.
  final String config;

  /// The online service that has the files. It is never a view of a disk or of
  /// another service. Null for a server, which can be one, and for what is not
  /// known.
  String? get service => _services.contains(type) ? type : null;

  /// Whether [service] may need a moment until it shows what was made through
  /// another connection.
  bool get lags => _lagging.contains(type);

  /// Whether it is a plain file server, which may show for minutes what it has
  /// read before. Those with a database of their own know what they have.
  bool get mayBeBehind =>
      const {'sftp', 'ftp', 'smb'}.contains(type) ||
      type == 'webdav' && const {null, '', 'other', 'rclone'}.contains(vendor);

  static const _lagging = {'mega', 'protondrive', 'iclouddrive'};
  static const _services = {
    ..._lagging,
    ...{'drive', 'onedrive', 'dropbox', 'box', 'pcloud', 'jottacloud'},
    ...{'yandex', 'zoho', 'hidrive', 'pikpak', 'putio', 'premiumizeme'},
    ...{'sharefile', 'mailru', 'google photos'},
  };
}

/// Asks the engine about remotes and drives.
class Natures {
  Natures(this._client);
  final RcloneClient _client;

  static final _drive = RegExp(r'^[A-Za-z]:$');

  static bool isDisk(String fs) {
    final root = placeOf(fs).first;
    return !root.contains(':') || _drive.hasMatch(root);
  }

  Future<Nature> of(String fs) => _of(fs, 0);

  Future<Nature> _of(String fs, int depth) async {
    if (isDisk(fs)) return const Nature(onDisk: true);
    final (:name, :options) = _parts(placeOf(fs).first);
    Map<String, Object?> config = options;
    if (name.startsWith(':')) {
      config = {'type': name.substring(1), ...options};
    } else {
      try {
        config = {...await RcApi(_client).config.get(name), ...options}
          // It is another one every hour.
          ..remove('token');
      } catch (_) {
        // Then its kind is not known.
      }
    }
    final type = config['type'];
    final own = jsonEncode([
      for (final key in config.keys.toList()..sort()) [key, '${config[key]}'],
    ]);
    if (type == 'local') return Nature(onDisk: true, config: own);
    final inner = config['remote'];
    if (const {'alias', 'crypt'}.contains(type) &&
        inner is String &&
        depth < 5) {
      final n = await _of(inner, depth + 1);
      return Nature(
        onDisk: n.onDisk,
        type: n.type,
        vendor: n.vendor,
        config: '$own${n.config}',
      );
    }
    return Nature(
      type: type is String ? type : null,
      vendor: config['vendor'] is String ? config['vendor'] as String : null,
      config: own,
    );
  }

  /// The name and the options in `name,key=value,other='a:b':`.
  static ({String name, Map<String, String> options}) _parts(String root) {
    var text = root.endsWith('/') ? root.substring(0, root.length - 1) : root;
    if (text.endsWith(':')) text = text.substring(0, text.length - 1);
    final parts = <String>[];
    final now = StringBuffer();
    String? quote;
    for (var i = 0; i < text.length; i++) {
      final c = text[i];
      if (quote != null) {
        if (c != quote) {
          now.write(c);
        } else if (i + 1 < text.length && text[i + 1] == quote) {
          now.write(c); // Two of them stand for one.
          i++;
        } else {
          quote = null;
        }
      } else if (now.toString().endsWith('=') && (c == '"' || c == "'")) {
        quote = c;
      } else if (c == ',') {
        parts.add('$now');
        now.clear();
      } else {
        now.write(c);
      }
    }
    parts.add('$now');
    return (
      name: parts.first,
      options: {
        for (final p in parts.skip(1))
          p.split('=').first: p.contains('=')
              ? p.substring(p.indexOf('=') + 1)
              : 'true',
      },
    );
  }

  /// [place] on the remote itself, when it is on a drive that this engine has
  /// mounted. Otherwise [place].
  Future<Place> mounted(Place place) async {
    if (!isDisk(place.fs)) return place;
    try {
      final all = await RcApi(_client).mount.listMounts();
      final at = placeOf(place.fs, place.path);
      for (final MountInfo(:fs, mountPoint: point) in all) {
        // The engine leaves options out of the name and puts a mark there.
        if (fs.contains('{') || isDisk(fs) || point.isEmpty) continue;
        final top = placeOf(point);
        if (at.length < top.length) continue;
        if (!await isWithin(at, top, () async => true)) continue;
        return (fs: fs, path: at.skip(top.length).join('/'));
      }
    } catch (_) {
      // This engine cannot mount.
    }
    return place;
  }
}

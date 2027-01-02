import 'dart:convert';

import 'package:airclone_rc/airclone_rc.dart';

import 'name_conflict.dart';
import 'same_place.dart';

/// rclone backend types sold by bucket: their top level holds buckets (or
/// containers) only.
const Set<String> kBucketBackendTypes = {
  's3',
  'b2',
  'google cloud storage',
  'azureblob',
  'azurefiles',
  'swift',
  'oracleobjectstorage',
  'qingstor',
};

/// rclone backend types that show another remote's files. Their top level may
/// hold buckets or files, depending on what they point at.
const Set<String> kRemoteWrapperTypes = {
  'alias',
  'cache',
  'chunker',
  'combine',
  'compress',
  'crypt',
  'hasher',
  'union',
};

/// What is behind a remote, as far as it matters for finding out whether two
/// of them lead to one place (see [SamePlace]).
class Nature {
  const Nature({
    this.onDisk = false,
    this.disk,
    this.type,
    this.vendor,
    this.config = '',
  });

  /// A folder of this computer, or what looks like one.
  final bool onDisk;

  /// Which one, as the system writes it. Null when the names in it are not those
  /// on the disk.
  final String? disk;

  /// The engine's name for the kind of remote, null when it is not known. Of an
  /// alias or a crypt it is that of the remote it leads to.
  final String? type;
  final String? vendor;

  /// Everything that is set for it and for the remotes that it leads to. It
  /// differs once one of them was edited. Null when that cannot be read. Can hold
  /// a password: only for a hash.
  final String? config;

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
    if (isDisk(fs)) return Nature(onDisk: true, disk: fs);
    final (:name, :options) = partsOf(placeOf(fs).first);
    Map<String, Object?> config = options;
    var known = true;
    if (name.startsWith(':')) {
      config = {'type': name.substring(1), ...options};
    } else {
      try {
        config = {...await RcApi(_client).config.get(name), ...options};
      } catch (_) {
        known = false; // Nor is its kind.
      }
    }
    final type = config['type'];
    final set = jsonEncode([
      for (final key in config.keys.toList()..sort())
        [key, key == 'token' ? _account(type, config[key]) : '${config[key]}'],
    ]);
    // What comes after the name of the remote.
    final below = placeOf(fs).skip(1).join('/');
    if (type == 'local') {
      final root = placeOf(fs).first.endsWith('/') ? '/' : '';
      return Nature(
        onDisk: true,
        disk: _drive.hasMatch(below.split('/').first)
            ? '$below/'
            : '$root$below',
        config: known ? set : null,
      );
    }
    final behind = known ? await _behind(config, depth) : null;
    final own = behind == null ? null : '$set$behind';
    final inner = config['remote'];
    if (const {'alias', 'crypt'}.contains(type) &&
        inner is String &&
        depth < 5) {
      final n = await _of(inner, depth + 1);
      return Nature(
        onDisk: n.onDisk,
        disk: switch (n.disk) {
          final d? when type == 'alias' && below.isNotEmpty =>
            d.endsWith('/') ? '$d$below' : '$d/$below',
          final d when type == 'alias' => d,
          _ => null,
        },
        type: n.type,
        vendor: n.vendor,
        config: own,
      );
    }
    return Nature(
      type: type is String ? type : null,
      vendor: config['vendor'] is String ? config['vendor'] as String : null,
      config: own,
    );
  }

  /// What is set for the remotes that one with [config] leads to: a chunker, a
  /// union and others name them in their own settings. Null when that cannot be
  /// read.
  Future<String?> _behind(Map<String, Object?> config, int depth) async {
    final leads = [
      for (final key in const ['remote', 'upstreams'])
        if (config[key] case final String to when to.contains(':')) to,
    ].join(' ');
    if (leads.isEmpty) return '';
    if (depth >= 5) return null;
    try {
      final all = await RcApi(_client).config.listRemotes();
      final out = StringBuffer();
      for (final name in all..sort()) {
        // One too many does no harm.
        if (!leads.contains('$name:') && !leads.contains('$name,')) continue;
        final its = (await _of('$name:', depth + 1)).config;
        if (its == null) return null;
        out.write(jsonEncode([name, its]));
      }
      return '$out';
    } catch (_) {
      return null;
    }
  }

  /// What stays the same in a [token] until somebody signs in again, perhaps to
  /// another account. Most of it is new every hour, and with some services all
  /// of it: signing in here makes the app forget what it has found out.
  static String _account(Object? type, Object? token) {
    try {
      final all = jsonDecode('$token') as Map;
      final lasting = all['refresh_token'];
      if (lasting == null || lasting == '') return '${all['access_token']}';
      return const {'drive', 'dropbox', 'google photos', 'zoho'}.contains(type)
          ? '$lasting'
          : '';
    } catch (_) {
      return '';
    }
  }

  /// The name and the options in `name,key=value,other='a:b':`.
  static ({String name, Map<String, String> options}) partsOf(String root) {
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

/// What an rclone before 1.76.1 may not be asked to do.
///
/// 1.76.0 stopped the local backend from removing outside its root through a
/// link, and 1.76.1 did the same for more ways of reading, writing and moving.
/// So on an older engine nothing is done to a link on this computer, or through
/// one, or to a folder that holds one. It is asked here, in front of the engine
/// itself, so that no screen, scheduled run, command or Assistant goes around
/// it. What cannot be found out is refused.
library;

import 'dart:io';

import 'package:airclone_rc/airclone_rc.dart';

import '../rclone/rclone_engine.dart';
import 'name_conflict.dart';
import 'remote_nature.dart';

/// The first engine that is trusted with links.
const kTrustedWithLinks = '1.76.1';

/// The folder [root] on this computer, and what is asked for below it.
typedef _Spot = ({String root, String below});

class OldEngineGuard {
  OldEngineGuard(this._client);

  /// The engine itself. Only what reads is asked of it here.
  final RcloneClient _client;
  String? _version;

  static const _way = 'Switch to rclone $kTrustedWithLinks in Settings.';

  /// Console verbs that change nothing.
  static const _reading = {
    'about', 'cat', 'check', 'cryptcheck', 'hashsum', 'help', 'listremotes',
    'ls', 'lsd', 'lsf', 'lsjson', 'lsl', 'md5sum', 'ncdu', 'sha1sum', 'size',
    'tree', 'version', //
  };

  /// Throws a [RcloneException] when [method] may not be run.
  Future<void> check(String method, Map<String, dynamic> params) async {
    final asked = _asked(method, params);
    if (asked == null) return;
    final version = _version ??= await RcApi(_client).core.version();
    if (version != null &&
        RcloneEngine.compareRcloneVersions(version, kTrustedWithLinks) >= 0) {
      return;
    }
    final running = version ?? 'of an unknown version';
    RcloneException no(String why) =>
        RcloneException(method, '$why Nothing was changed. $_way');
    if (asked.twoWay) {
      throw no('Two-way sync is not safe with rclone $running.');
    }
    for (final (:fs, :path, :tree) in asked.places) {
      final bool? links;
      try {
        links = await _links(fs, path, tree);
      } catch (_) {
        throw no(
          'Airclone cannot tell whether there are links in this, and rclone '
          '$running is not safe with them.',
        );
      }
      if (links ?? true) {
        throw no(
          links == null
              ? 'Airclone cannot tell whether there are links in this, and '
                    'rclone $running is not safe with them.'
              : 'There is a link to another place in this, and rclone $running '
                    'is not safe with links.',
        );
      }
    }
  }

  /// What [method] would change or go through. Null when it changes nothing.
  ({List<({String fs, String path, bool tree})> places, bool twoWay})? _asked(
    String method,
    Map<String, dynamic> p,
  ) {
    ({String fs, String path, bool tree}) at(
      String fs,
      String path, [
      bool tree = false,
    ]) => (fs: '${p[fs] ?? ''}', path: '${p[path] ?? ''}', tree: tree);
    if (p['dryRun'] == true) return null;
    final places = switch (method) {
      'operations/deletefile' ||
      'operations/rmdir' ||
      'operations/mkdir' ||
      'operations/copyurl' ||
      'operations/uploadfile' => [at('fs', 'remote')],
      'operations/purge' || 'operations/rmdirs' => [at('fs', 'remote', true)],
      'operations/delete' ||
      'mount/mount' ||
      'serve/start' => [at('fs', 'remote', true)],
      'operations/copyfile' || 'operations/movefile' => [
        at('srcFs', 'srcRemote'),
        at('dstFs', 'dstRemote'),
      ],
      'sync/copy' || 'sync/move' || 'sync/sync' => [
        at('srcFs', '', true),
        at('dstFs', '', true),
        if (p['_config'] case {'BackupDir': final String dir})
          (fs: dir, path: '', tree: true),
      ],
      'sync/bisync' => <({String fs, String path, bool tree})>[],
      'core/command' => _command([
        '${p['command'] ?? ''}',
        for (final a in p['arg'] is List ? p['arg'] as List : const []) '$a',
      ]),
      _ => null,
    };
    if (places == null) return null;
    return (places: places, twoWay: method == 'sync/bisync');
  }

  /// Every word of a command that is not a switch can be a place.
  List<({String fs, String path, bool tree})>? _command(List<String> words) {
    if (words.isEmpty || _reading.contains(words.first)) return null;
    return [
      for (final word in words.skip(1))
        if (!word.startsWith('-'))
          (fs: word, path: '', tree: true)
        else if (word.contains('='))
          (fs: word.substring(word.indexOf('=') + 1), path: '', tree: true),
    ];
  }

  /// Whether there is a link on the way to [path] in [fs], or, for a [tree],
  /// anywhere in it. Null when that cannot be told.
  Future<bool?> _links(String fs, String path, bool tree) async {
    // The mark under which rclone shows a link as a file.
    const mark = '.rclonelink';
    if (fs.contains('links=true') && path.endsWith(mark)) {
      path = path.substring(0, path.length - mark.length);
    }
    final spots = await _spots(fs, path, 0);
    if (spots == null) return null;
    for (final spot in spots) {
      if (await _linkOn(spot, tree)) return true;
    }
    return false;
  }

  /// Where [path] in [fs] is on this computer: nowhere for a cloud or a server,
  /// several places for a remote that puts folders together, null when that
  /// cannot be told. Where the names differ, the whole folder is taken.
  Future<List<_Spot>?> _spots(String fs, String path, int depth) async {
    if (fs.isEmpty) return const [];
    if (depth > 8) return null;
    final parts = placeOf(fs);
    final head = parts.first;
    final below = [
      ...parts.skip(1),
      ...path.split('/'),
    ].where((s) => s.isNotEmpty).join('/');
    if (Natures.isDisk(fs)) return [(root: fs, below: path)];
    final (:name, :options) = Natures.partsOf(head);
    final Map<String, Object?> config = name.startsWith(':')
        ? {'type': name.substring(1), ...options}
        : {...await RcApi(_client).config.get(name), ...options};
    final type = config['type'];
    final remote = config['remote'];
    if (type == null) return null;
    if (type == 'local') {
      final windows = RegExp('^[A-Za-z]:').hasMatch(below);
      return [
        (
          root: windows
              ? '${below.substring(0, 2)}/'
              : head.endsWith('/')
              ? '/'
              : '.',
          below: windows ? below.substring(2) : below,
        ),
      ];
    }
    if (const {'alias', 'chunker', 'hasher'}.contains(type)) {
      return remote is String ? _spots(remote, below, depth + 1) : null;
    }
    if (const {'crypt', 'compress'}.contains(type)) {
      return remote is String ? _spots(remote, '', depth + 1) : null;
    }
    final upstreams = config['upstreams'];
    if ((type == 'union' || type == 'combine') && upstreams is String) {
      final all = <_Spot>[];
      for (var up in upstreams.split(
        RegExp(r'\s+(?=(?:[^"]*"[^"]*")*[^"]*$)'),
      )) {
        up = up.replaceAll('"', '');
        if (up.isEmpty) continue;
        var rest = below;
        if (type == 'combine') {
          final label = up.substring(0, up.indexOf('=') + 1);
          up = up.substring(label.length);
          final first = below.split('/').first;
          if (first.isNotEmpty) {
            if ('$first=' != label) continue;
            rest = below.substring(first.length);
          }
        } else {
          up = up.replaceFirst(RegExp(r':(ro|nc|writeback(=\d+)?)$'), '');
        }
        final its = await _spots(up, rest, depth + 1);
        if (its == null) return null;
        all.addAll(its);
      }
      return all;
    }
    // Something else on top of another remote: fine only if nothing is here.
    for (final under in [remote, upstreams]) {
      if (under is! String || !under.contains(RegExp('[:/]'))) continue;
      final its = await _spots(under, '', depth + 1);
      if (its == null || its.isNotEmpty) return null;
    }
    return const [];
  }

  Future<bool> _linkOn(_Spot spot, bool tree) async {
    Future<bool> isLink(String path) async =>
        await FileSystemEntity.type(path, followLinks: false) ==
        FileSystemEntityType.link;
    var at = spot.root.replaceAll('\\', '/');
    while (at.length > 1 && at.endsWith('/') && !at.endsWith(':/')) {
      at = at.substring(0, at.length - 1);
    }
    // The folders of the path to the root, but not one directly in `/`, which
    // is the system's (`/tmp` on a Mac).
    final way = at.split('/');
    for (var i = 3; i <= way.length; i++) {
      if (await isLink(way.take(i).join('/'))) return true;
    }
    for (final part in spot.below.split('/')) {
      if (part.isEmpty) continue;
      at = at.endsWith('/') ? '$at$part' : '$at/$part';
      if (await isLink(at)) return true;
    }
    if (!tree) return false;
    if (await FileSystemEntity.type(at) != FileSystemEntityType.directory) {
      return false;
    }
    // Throws where a folder cannot be read, and that is refused.
    await for (final entry in Directory(
      at,
    ).list(recursive: true, followLinks: false)) {
      if (entry is Link) return true;
    }
    return false;
  }
}

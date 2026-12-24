import 'dart:async';

import 'package:airclone_rc/airclone_rc.dart';

import 'bucket_folders.dart';
import 'name_conflict.dart';
import 'remote_nature.dart';
import 'same_place.dart' show Place, splitOff;

/// One SFTP server that a place is on: [fs] and [path] lead there past
/// everything that puts several remotes together, and [noLinks] is [fs] with its
/// links left out.
typedef _Way = ({String fs, String noLinks, String path});

/// Links on an SFTP server.
///
/// The engine shows a link to a folder as an ordinary folder and says nothing
/// about it. Whatever then empties, moves or renames that "folder" does it to
/// the one that the link leads to. The engine can only be told to leave links
/// out (`skip_links`), so what is in one listing and not in the other is a link.
/// That holds for what is *in* a folder: with `skip_links` too, a link that is
/// named itself is followed.
///
/// An alias, a crypt, a union and others can have such a server behind them.
/// Their settings are followed down to it. Where that is not possible this
/// throws, and the caller must not go on.
class ServerLinks {
  ServerLinks(this._client);

  final RcloneClient _client;
  RcOperations get _ops => RcApi(_client).operations;

  static const _purge = 'operations/purge';
  static var _count = 0;

  /// Several listings at a time, as the engine does it itself.
  static const _atOnce = 8;

  /// For this one operation: by the next, another remote can have the name.
  final _configs = <String, Map<String, Object?>>{};

  // Where a remote leads.

  /// Remotes that show the folders of another one under the same names.
  static const _views = {'alias', 'chunker', 'compress', 'hasher'};

  static RcloneException _unknown() => RcloneException(
    'config/get',
    'Could not find out whether there are links to other folders in it. '
        'Nothing was changed.',
  );

  static (String, String) _split(String fs) {
    final end = remoteEnd(fs);
    return (fs.substring(0, end), fs.substring(end));
  }

  static String _joined(String fs, String path) => path.isEmpty
      ? fs
      : fs.endsWith(':') || fs.endsWith('/')
      ? '$fs$path'
      : '$fs/$path';

  static String _in(String folder, String name) =>
      folder.isEmpty ? name : '$folder/$name';

  /// The remote [head] with [option] set to [value] for one call.
  static String _with(String head, String option, String value) =>
      '${head.substring(0, head.length - 1)},$option='
      '"${value.replaceAll('"', '""')}":';

  static String _withoutLinks(String head) =>
      '${head.substring(0, head.length - 1)},skip_links=true:';

  Future<Map<String, Object?>> _configOf(String head) async {
    if (_configs[head] case final known?) return known;
    final (:name, :options) = Natures.partsOf(head);
    var config = name.startsWith(':')
        ? <String, Object?>{'type': name.substring(1), ...options}
        : {...await RcApi(_client).config.get(name), ...options};
    if (config['type'] == null) {
      // Set up in the environment: the engine tells nothing but what it is.
      final info = await _ops.fsInfo(head);
      final features = info['Features'];
      if (features is Map && features['Overlay'] == true) throw _unknown();
      if ('${info['String']}'.startsWith('sftp://')) {
        config = {...config, 'type': 'sftp'};
      }
    }
    return _configs[head] = config;
  }

  /// The remotes in a union or a combine: the name of the folder that a combine
  /// gives it, the remote, and what a union adds to say how it is used.
  static List<({String label, String fs, String use})> _upstreams(
    Map<String, Object?> config,
  ) => [
    for (final up in BucketFolders.splitUpstreams('${config['upstreams']}'))
      if (config['type'] == 'combine')
        (
          label: up.substring(0, up.indexOf('=') + 1),
          fs: up.substring(up.indexOf('=') + 1),
          use: '',
        )
      else
        (
          label: '',
          fs: up.replaceFirst(_use, ''),
          use: _use.stringMatch(up) ?? '',
        ),
  ];
  static final _use = RegExp(r':(ro|nc|writeback(=\d+)?)$');

  static String _asUpstreams(Iterable<String> all) => [
    for (final up in all)
      up.contains(RegExp('[ "]')) ? '"${up.replaceAll('"', '""')}"' : up,
  ].join(' ');

  /// [fs] with the links on every SFTP server behind it left out, or [fs] itself
  /// when there is none.
  Future<String> without(String fs) async => await _without(fs, 0) ?? fs;

  Future<String?> _without(String fs, int depth) async {
    if (fs.isEmpty || Natures.isDisk(fs)) return null;
    if (depth > 8) throw _unknown();
    final (head, tail) = _split(fs);
    final config = await _configOf(head);
    final remote = config['remote'];
    switch (config['type']) {
      case 'sftp':
        return '${_withoutLinks(head)}$tail';
      case 'union' || 'combine':
        var found = false;
        final all = <String>[];
        for (final up in _upstreams(config)) {
          final inner = await _without(up.fs, depth + 1);
          found |= inner != null;
          all.add('${up.label}${inner ?? up.fs}${up.use}');
        }
        return found
            ? '${_with(head, 'upstreams', _asUpstreams(all))}$tail'
            : null;
      case final type when _views.contains(type) || type == 'crypt':
        if (remote is! String) throw _unknown();
        final inner = await _without(remote, depth + 1);
        return inner == null ? null : '${_with(head, 'remote', inner)}$tail';
    }
    // A kind that this does not know, on top of others.
    for (final up in [
      if (remote is String) remote,
      if (config['upstreams'] is String)
        for (final up in _upstreams(config)) up.fs,
    ]) {
      if (await _without(up, depth + 1) != null) throw _unknown();
    }
    return null;
  }

  Future<List<_Way>> _ways(Place at, [int depth = 0]) async {
    if (await _without(at.fs, depth) case final noLinks?) {
      final (head, tail) = _split(at.fs);
      final config = await _configOf(head);
      Future<List<_Way>> under(
        String option,
        String fs,
        String Function(String) as,
      ) async => [
        for (final w in await _ways((fs: fs, path: ''), depth + 1))
          (
            fs: '${_with(head, option, as(w.fs))}$tail',
            noLinks: '${_with(head, option, as(w.noLinks))}$tail',
            path: at.path,
          ),
      ];
      switch (config['type']) {
        case 'sftp':
          return [(fs: at.fs, noLinks: noLinks, path: at.path)];
        case 'crypt':
          return under('remote', config['remote'] as String, (fs) => fs);
        case 'combine':
          final top = (tail.isEmpty ? at.path : tail)
              .split('/')
              .firstWhere((p) => p.isNotEmpty, orElse: () => '');
          return [
            for (final up in _upstreams(config))
              if (top.isEmpty || up.label == '$top=')
                ...await under(
                  'upstreams',
                  up.fs,
                  (fs) => _asUpstreams(['${up.label}$fs']),
                ),
          ];
        case 'union':
          return [
            for (final up in _upstreams(config))
              // The engine deletes nothing in one that is only read.
              if (up.use != ':ro')
                ...await _ways((
                  fs: _joined(up.fs, tail),
                  path: at.path,
                ), depth + 1),
          ];
        default:
          return _ways((
            fs: _joined(config['remote'] as String, tail),
            path: at.path,
          ), depth + 1);
      }
    }
    return const [];
  }

  // What is a link.

  Future<bool> _isFolderLink(_Way way, String path) async =>
      await _ops.stat(way.noLinks, path) == null &&
      ((await _ops.stat(way.fs, path))?.isDir ?? false);

  /// Whether [at] itself is a link to a folder.
  Future<bool> isLink(Place at) async {
    // The top of a remote is what was set up, whatever it is.
    final (:folder, :name) = splitOff(at);
    if (name.isEmpty) return false;
    final place = (fs: folder.fs, path: _in(folder.path, name));
    for (final way in await _ways(place)) {
      if (await _isFolderLink(way, way.path)) return true;
    }
    return false;
  }

  /// The path below [at] of a link to a folder that is somewhere in it, or null
  /// when there is none. [filter] is that of the transfer: what it leaves out
  /// does not matter.
  Future<String?> linkIn(Place at, {Object? filter}) async {
    for (final way in await _ways(at)) {
      final found = await _linksIn(way, filter: filter, all: false);
      if (found.isEmpty) continue;
      final from = at.path.isEmpty ? 0 : at.path.length + 1;
      return found.first.substring(from);
    }
    return null;
  }

  /// The links to folders below [way]. None of them is entered, so one that
  /// leads to a folder around it does no harm. A folder without folders costs
  /// one listing, any other one two.
  Future<List<String>> _linksIn(
    _Way way, {
    Object? filter,
    bool all = true,
    bool Function()? stopped,
  }) async {
    final found = <String>[];
    final todo = [way.path];
    Future<void> look(String path) async {
      final Set<String> shown;
      try {
        shown = await _foldersIn(way.fs, path, filter);
      } on RcloneException catch (e) {
        // There is nothing to look at, or not a folder.
        if (path == way.path &&
            (e.message.contains('directory not found') ||
                e.message.contains('is a file not a directory'))) {
          return;
        }
        rethrow;
      }
      if (shown.isEmpty) return;
      final own = await _foldersIn(way.noLinks, path, filter);
      for (final name in shown) {
        final inner = _in(path, name);
        if (own.contains(name)) {
          todo.add(inner);
          // It can also have been removed between the two.
        } else if (await _isFolderLink(way, inner)) {
          found.add(inner);
        }
      }
    }

    while (todo.isNotEmpty && (all || found.isEmpty)) {
      if (stopped?.call() ?? false) throw _stopped();
      final from = todo.length > _atOnce ? todo.length - _atOnce : 0;
      final now = todo.sublist(from);
      todo.length = from;
      await Future.wait(now.map(look));
    }
    return found..sort();
  }

  static RcloneException _stopped() => RcloneException(_purge, 'Stopped.');

  Future<Set<String>> _foldersIn(String fs, String path, Object? filter) async {
    const method = 'operations/list';
    final call = {
      'fs': fs,
      'remote': path,
      'opt': const {'dirsOnly': true, 'noModTime': true, 'noMimeType': true},
      '_filter': ?filter,
      // Without one, each call takes one of those that the engine remembers for
      // the numbers of the transfers.
      '_group': 'airclone/links',
    };
    Map<String, dynamic> out;
    try {
      out = await _client.rpc(method, call);
    } on RcloneException catch (e) {
      if (e.statusCode != null) rethrow;
      // No answer: a very big folder takes longer than one call may.
      out = await _asJob(method, call);
    }
    final files = RcOperations.parseList(out);
    if (files == null) throw RcloneException(method, 'No answer.');
    return {
      for (final f in files)
        if (f.isDir) f.name,
    };
  }

  Future<Map<String, dynamic>> _asJob(
    String method,
    Map<String, dynamic> call,
  ) async {
    final id = (await _client.rpc(method, {...call, '_async': true}))['jobid'];
    if (id is! num) throw RcloneException(method, 'No answer.');
    while (true) {
      final now = await RcApi(_client).job.status(id.toInt());
      if (now['finished'] == true) {
        final out = now['output'];
        if (now['success'] == true && out is Map) return out.cast();
        throw RcloneException(method, '${now['error']}');
      }
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
  }

  // Taking links away.

  /// Removes every link to a folder in the folder [at], or [at] itself when that
  /// is one. What they lead to stays. Returns whether there is still something at
  /// [at] to delete.
  ///
  /// Throws when one of them cannot be removed. Then nothing else may be deleted
  /// either; [begun] says that some of it already is.
  Future<bool> clear(
    Place at, {
    bool Function()? stopped,
    bool begun = false,
  }) async {
    final ways = await _ways(at);
    var left = ways.isEmpty;
    var there = false;
    final links = <(_Way, String)>[];
    for (final way in ways) {
      if (await _ops.stat(way.noLinks, way.path) != null) {
        left = there = true;
        for (final path in await _linksIn(way, stopped: stopped)) {
          links.add((way, path));
        }
      } else if ((await _ops.stat(way.fs, way.path))?.isDir ?? false) {
        there = true;
        links.add((way, way.path));
      }
    }
    final checked = <String>{};
    for (final (way, path) in links) {
      if (stopped?.call() ?? false) throw _stopped();
      try {
        if (!checked.contains(way.fs)) {
          await _makeSure(way, splitOff((fs: way.fs, path: path)).folder.path);
          checked.add(way.fs);
        }
        await _unlink(way, path);
      } on RcloneException catch (e) {
        throw RcloneException(
          _purge,
          '"$path" is a link to another folder, and it could not be removed '
          '(${e.message}). What it leads to is untouched, and '
          '${begun ? 'not everything else is deleted' : 'no file was deleted'}.',
        );
      }
    }
    return left || !there;
  }

  /// Removes the link [at], which leads to nothing. The engine shows a file for
  /// it that it cannot delete. False when it is none.
  Future<bool> clearBroken(Place at) async {
    var done = false;
    for (final way in await _ways(at)) {
      if (await _ops.stat(way.noLinks, way.path) != null) continue;
      if ((await _ops.stat(way.fs, way.path))?.isDir ?? true) continue;
      await _unlink(way, way.path);
      done = true;
    }
    return done;
  }

  static const _size = 64;

  static String _newName(String what) =>
      'airclone-$what-'
      '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}${_count++}';

  Future<void> _put(String fs, String path) async {
    final client = _client;
    if (client is! ObjectUploader) {
      throw RcloneException(_purge, 'This is not possible here.');
    }
    await (client as ObjectUploader).putObject(
      fs,
      path,
      Stream.value(List.filled(_size, 0x20)),
      length: _size,
    );
  }

  /// Renames the file [from] to [to]. The server puts it in the place of a link,
  /// and refuses where a folder is. The engine would refuse both, unless it does
  /// not look first.
  Future<void> _over(String fs, String from, String to) => _ops.moveFile(
    srcFs: fs,
    srcRemote: from,
    dstFs: fs,
    dstRemote: to,
    options: const RcOptions(config: {'NoCheckDest': true}),
  );

  Future<void> _tidy(Future<void> Function() remove) async {
    try {
      await remove();
    } catch (_) {
      // It was not made, or it is gone.
    }
  }

  /// Nothing deletes a link to a folder through the engine. But a small file that
  /// is given its name takes its place, and can be deleted.
  Future<void> _unlink(_Way way, String path) async {
    final (:folder, name: _) = splitOff((fs: way.fs, path: path));
    final file = _in(folder.path, _newName('link'));
    try {
      await _put(way.fs, file);
      await _over(way.fs, file, path);
      final now = await _ops.stat(way.noLinks, path);
      if (now == null || now.isDir || now.size != _size) {
        throw RcloneException(_purge, 'The server did not replace it.');
      }
    } catch (_) {
      await _tidy(() => _ops.deleteFile(way.fs, file));
      rethrow;
    }
    await _ops.deleteFile(way.fs, path);
  }

  /// Tries on a folder of its own in [parent] that the server really refuses to
  /// put a file in the place of a folder. For one that cannot rename over what is
  /// there the engine deletes that first, and some servers then delete a folder
  /// with all that is in it.
  Future<void> _makeSure(_Way way, String parent) async {
    final folder = _in(parent, _newName('check'));
    final (inside, file) = ('$folder/file', '$folder.file');
    var refused = false;
    try {
      await _put(way.fs, inside);
      await _put(way.fs, file);
      try {
        await _over(way.fs, file, folder);
      } on RcloneException catch (e) {
        refused = e.statusCode != null;
      }
      if (!refused || await _ops.stat(way.fs, inside) == null) {
        throw RcloneException(_purge, 'This server is not safe for it.');
      }
    } finally {
      await _tidy(() => _ops.deleteFile(way.fs, file));
      await _tidy(() => _ops.deleteFile(way.fs, inside));
      await _tidy(() => _ops.rmdir(way.fs, folder));
    }
  }
}

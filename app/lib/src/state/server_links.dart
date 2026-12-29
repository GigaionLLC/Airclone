import 'dart:async';
import 'dart:collection';
import 'dart:math';

import 'package:airclone_rc/airclone_rc.dart';

import '../rclone/rclone_engine.dart';

import 'bucket_folders.dart';
import 'name_conflict.dart';
import 'remote_nature.dart';
import 'same_place.dart' show Place, splitOff;

/// One SFTP server that a place is on: [fs] and [path] lead there past
/// everything that puts several remotes together, and [noLinks] is [fs] with its
/// links left out. [asIs] and [without] are the same two for a search.
typedef _Way = ({
  String fs,
  String noLinks,
  String asIs,
  String without,
  String path,
});

/// Lets only [width] calls run at a time.
class _Lanes {
  _Lanes(this.width);

  int width;
  var _busy = 0;
  final _waiting = Queue<Completer<void>>();

  Future<T> run<T>(Future<T> Function() call) async {
    while (_busy >= width) {
      final turn = Completer<void>();
      _waiting.add(turn);
      await turn.future;
    }
    _busy++;
    try {
      return await call();
    } finally {
      _busy--;
      if (_waiting.isNotEmpty) _waiting.removeFirst().complete();
    }
  }
}

/// Where links are looked for: on SFTP servers, on every disk (for a delete or
/// for a move/rename, which the engine's own flag can make follow links), or
/// only on remotes set to follow links.
enum _End { server, disk, following, anyDisk }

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
///
/// [onDisk] and [following] are the same for a disk behind such a remote. There
/// the engine follows links when it is told to (`copy_links`).
class ServerLinks {
  ServerLinks(this._client) : _end = _End.server, _configs = {}, _saved = {};
  ServerLinks._of(ServerLinks other, this._end)
    : _client = other._client,
      _configs = other._configs,
      _saved = other._saved;

  final RcloneClient _client;
  final _End _end;

  /// For a delete. The engine can also follow links by a flag of its own, and
  /// does not tell, so this takes every disk for one that does.
  late final onDisk = ServerLinks._of(this, _End.disk);

  /// For a move, which should not search a disk that follows no links.
  late final following = ServerLinks._of(this, _End.following);

  /// For a move or rename: the engine's own flag may make any disk follow
  /// links, so every disk is taken for one that does.
  late final anyDisk = ServerLinks._of(this, _End.anyDisk);

  RcOperations get _ops => RcApi(_client).operations;

  Future<void> _requireSafeLinkEngine() async {
    final version = await RcApi(_client).core.version();
    if (version == null ||
        RcloneEngine.compareRcloneVersions(version, '1.76.1') < 0) {
      throw RcloneException(
        'core/version',
        'This link-sensitive action needs rclone 1.76.1 or newer. '
            'Nothing was changed.',
      );
    }
  }

  Future<List<_Way>> _checkedWays(Place at) async {
    final ways = await _ways(at);
    if (ways.isNotEmpty) await _requireSafeLinkEngine();
    return ways;
  }

  static const _purge = 'operations/purge';
  static var _count = 0;

  /// A search asks the server as it is and without its links, and the engine
  /// keeps connections of their own for the two. Some servers take no more than
  /// ten, so together they are as many as the engine needs for a sync, or less
  /// where that is set (see [_fit]). More of them are for the first, which is
  /// asked about every folder.
  final _asIs = _Lanes(6);
  final _noLinks = _Lanes(3);

  /// And they are to be gone when what comes after the search needs its own. The
  /// engine keeps one for a minute otherwise.
  static const _idle = Duration(milliseconds: 500);
  static String _brief(String head) =>
      '${head.substring(0, head.length - 1)},'
      'idle_timeout=${_idle.inMilliseconds}ms:';

  /// For this one operation: by the next, another remote can have the name.
  final Map<String, Map<String, Object?>> _configs;

  /// What the engine said of each name.
  final Map<String, Map<String, Object?>> _saved;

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

  static String _withoutCopying(String head) =>
      '${head.substring(0, head.length - 1)},copy_links=false:';

  static bool _follows(Map<String, Object?> config) => const {
    'true',
    't',
    '1',
  }.contains('${config['copy_links']}'.toLowerCase());

  /// Whether [fs] is a path of a disk. Only on Windows is `x:` a drive; elsewhere
  /// a remote can be called that.
  Future<bool> _isPath(String fs) async =>
      Natures.isDisk(fs) &&
      (_end == _End.server || !fs.startsWith(_letter) || await _isWindows);
  static final _letter = RegExp('^[A-Za-z]:');
  late final _isWindows = RcApi(
    _client,
  ).core.send('core/version', const {}).then((v) => v['os'] == 'windows');

  Future<Map<String, Object?>> _configOf(String head) async {
    if (_configs[head] case final known?) return known;
    final (:name, :options) = Natures.partsOf(head);
    var config = name.startsWith(':')
        ? <String, Object?>{'type': name.substring(1), ...options}
        : {
            ...(_saved[name] ??= await RcApi(_client).config.get(name)),
            ...options,
          };
    if (config['type'] == null) {
      // Set up in the environment: the engine tells nothing but what it is.
      final info = await _ops.fsInfo(head);
      final features = info['Features'];
      if (features is Map && features['Overlay'] == true) throw _unknown();
      if ('${info['String']}'.startsWith('sftp://')) {
        config = {...config, 'type': 'sftp'};
      } else if ('${info['String']}'.startsWith('Local file system')) {
        config = {...config, 'type': 'local'};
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

  /// [fs] with the links on every SFTP server (or disk) behind it left out, or
  /// [fs] itself when there is none.
  Future<String> without(String fs) async => await _without(fs, 0) ?? fs;

  /// Whether [a] and [b] become the same remote head with links left out, so
  /// the engine still moves between them as one rename.
  Future<bool> unfollowsTogether(String a, String b) async {
    final (wa, wb) = (await _without(a, 0), await _without(b, 0));
    if (wa == null || wb == null) return false;
    return _split(wa).$1 == _split(wb).$1;
  }

  Future<String?> _without(String fs, int depth) async {
    if (fs.isEmpty) return null;
    if (await _isPath(fs)) {
      return _end == _End.disk || _end == _End.anyDisk
          ? ':local,copy_links=false:$fs'
          : null;
    }
    if (depth > 8) throw _unknown();
    final (head, tail) = _split(fs);
    final config = await _configOf(head);
    final remote = config['remote'];
    switch (config['type']) {
      case 'local':
        return _end == _End.disk ||
                _end == _End.anyDisk ||
                _end == _End.following && _follows(config)
            ? '${_withoutCopying(head)}$tail'
            : null;
      case 'sftp':
        if (_end != _End.server) return null;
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
    // A kind that this does not know, on top of others. A disk is only a reason
    // to stop when it is known to follow links.
    final look = _end == _End.disk ? following : this;
    for (final up in [
      if (remote is String) remote,
      if (config['upstreams'] is String)
        for (final up in _upstreams(config)) up.fs,
    ]) {
      if (await look._without(up, depth + 1) != null) throw _unknown();
    }
    return null;
  }

  Future<List<_Way>> _ways(Place at, [int depth = 0]) async {
    if (await _without(at.fs, depth) case final noLinks?) {
      _Way onDisk() => (
        fs: at.fs,
        noLinks: noLinks,
        asIs: at.fs,
        without: noLinks,
        path: at.path,
      );
      if (await _isPath(at.fs)) return [onDisk()];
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
            asIs: '${_with(head, option, as(w.asIs))}$tail',
            without: '${_with(head, option, as(w.without))}$tail',
            path: at.path,
          ),
      ];
      switch (config['type']) {
        case 'local':
          return [onDisk()];
        case 'sftp':
          return [
            (
              fs: at.fs,
              noLinks: noLinks,
              asIs: '${_brief(head)}$tail',
              without: '${_brief(_withoutLinks(head))}$tail',
              path: at.path,
            ),
          ];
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

  Future<bool> _isFolderLink(String asIs, String without, String path) async =>
      await _noLinks.run(() => _ops.stat(without, path)) == null &&
      ((await _asIs.run(() => _ops.stat(asIs, path)))?.isDir ?? false);

  /// Whether [at] itself is a link to a folder.
  Future<bool> isLink(Place at) async {
    // The top of a remote is what was set up, whatever it is.
    final (:folder, :name) = splitOff(at);
    if (name.isEmpty) return false;
    final place = (fs: folder.fs, path: _in(folder.path, name));
    for (final way in await _checkedWays(place)) {
      if (await _isFolderLink(way.fs, way.noLinks, way.path)) return true;
    }
    return false;
  }

  /// The path below [at] of a link to a folder that is somewhere in it, or null
  /// when there is none. [filter] is that of the transfer: what it leaves out
  /// does not matter. [looked] gets the number of folders so far.
  ///
  /// A folder that may not be read is passed over: a transfer does not get into
  /// it either, and leaves alone what is there.
  Future<String?> linkIn(
    Place at, {
    Object? filter,
    bool Function()? stopped,
    void Function(int folders)? looked,
  }) async {
    for (final way in await _checkedWays(at)) {
      final found = await _linksIn(
        way,
        filter: filter,
        first: true,
        stopped: stopped,
        looked: looked,
      );
      if (found.isEmpty) continue;
      final from = at.path.isEmpty ? 0 : at.path.length + 1;
      return found.first.substring(from);
    }
    return null;
  }

  /// As [linkIn], for a folder that `sync/move` is to give another name. When
  /// that is one step on the server, the links go along as they are, and the
  /// answer is null too.
  Future<String?> linkInRename(Place at) async {
    if (await _without(at.fs, 0) == null) return null;
    await _requireSafeLinkEngine();
    try {
      // Of several remotes, only when all of them can do it.
      final features = (await _ops.fsInfo(at.fs))['Features'];
      if (features is Map &&
          features['DirMove'] == true &&
          !await isFiltered()) {
        return null;
      }
    } catch (_) {
      // Not known, so it is looked for.
    }
    // On a server that is asked before.
    if (_end != _End.server && await isLink(at)) return splitOff(at).name;
    return linkIn(at);
  }

  /// Whether the engine leaves something out of every transfer, by its own flags
  /// or the environment. It then moves a folder file by file, and goes into
  /// links. Also true when it does not say.
  Future<bool> isFiltered() async {
    try {
      final filter = (await _flags)['filter'];
      return filter is! Map || filter.isEmpty || !_leavesAllIn(filter);
    } catch (_) {
      return true;
    }
  }

  /// What the engine does by its own flags.
  late final _flags = _client.rpc('options/local');

  /// Does not use more connections than somebody has set, who knows the server.
  Future<void> _fit() async {
    Object? flags;
    try {
      flags = (await _flags)['config'];
    } catch (_) {
      // It does not say.
    }
    final set = [
      if (flags is Map && flags['Checkers'] is int) flags['Checkers'] as int,
      for (final c in _configs.values) int.tryParse('${c['connections']}') ?? 0,
    ].where((n) => n > 0);
    final most = set.fold(8, min) + 1;
    _asIs.width = min(_asIs.width, max(1, most * 2 ~/ 3));
    _noLinks.width = min(_noLinks.width, max(1, most ~/ 3));
  }

  static bool _leavesAllIn(Map<Object?, Object?> filter) =>
      filter.entries.every(
        (e) => switch ((e.key, e.value)) {
          // These say how to filter, not what.
          ('DeleteExcluded' || 'IgnoreCase', _) => true,
          ('MinSize' || 'MaxSize', final num size) => size < 0,
          // Off is the longest time there is.
          ('MinAge' || 'MaxAge', final num age) => age >= 9.2e18,
          (_, final Map<Object?, Object?> more) => _leavesAllIn(more),
          (_, final value) =>
            value == null || value == '' || value is List && value.isEmpty,
        },
      );

  /// The engine's answer for a folder that the account may not list.
  static final _denied = RegExp(
    r'(ListJSON|error listing "([^"\\]|\\.)*"): permission denied$',
  );

  /// The links to folders below [way], or only the [first] that is found. None of
  /// them is entered, so one that leads to a folder around it does no harm. A
  /// folder without folders costs one listing, any other one two.
  ///
  /// When something does not work, all of it is done again, one folder at a time:
  /// the server may not take so many connections. From the top, because the engine
  /// shows a file, and no error, where it could not ask what a link leads to.
  Future<List<String>> _linksIn(
    _Way way, {
    Object? filter,
    bool first = false,
    bool Function()? stopped,
    void Function(int folders)? looked,
  }) async {
    final found = <String>[];
    final todo = <String>[];
    Future<void> look(String path) async {
      final Set<String> shown;
      try {
        shown = await _asIs.run(() => _foldersIn(way.asIs, path, filter));
      } on RcloneException catch (e) {
        // There is nothing to look at, or not a folder.
        if (path == way.path &&
            (e.message.contains('directory not found') ||
                e.message.contains('is a file not a directory'))) {
          return;
        }
        if (first && _denied.hasMatch(e.message)) return;
        rethrow;
      }
      if (shown.isEmpty) return;
      final own = await _noLinks.run(
        () => _foldersIn(way.without, path, filter),
      );
      final (inside, links) = (<String>[], <String>[]);
      for (final name in shown) {
        final inner = _in(path, name);
        if (own.contains(name)) {
          inside.add(inner);
          // It can also have been removed between the two.
        } else if (await _isFolderLink(way.asIs, way.without, inner)) {
          links.add(inner);
        }
      }
      todo.addAll(inside);
      found.addAll(links);
    }

    bool enough() => first && found.isNotEmpty;

    var most = 0;

    /// Looks from the top with [atOnce] folders at a time. What went wrong, if
    /// anything did.
    Future<Object?> pass(int atOnce) async {
      var (busy, done) = (0, 0);
      Object? wrong;
      final ended = Completer<void>();
      void goOn() {
        while (busy < atOnce && todo.isNotEmpty && wrong == null && !enough()) {
          if (stopped?.call() ?? false) {
            wrong = _stopped();
            break;
          }
          busy++;
          if (busy > most) most = busy;
          look(todo.removeLast())
              .then<void>(
                (_) => looked?.call(++done),
                onError: (Object e) => wrong ??= e,
              )
              .whenComplete(() {
                busy--;
                goOn();
              });
        }
        if (busy == 0 && !ended.isCompleted) ended.complete();
      }

      found.clear();
      todo
        ..clear()
        ..add(way.path);
      goOn();
      await ended.future;
      return enough() ? null : wrong;
    }

    await _fit();
    var wrong = await pass(_asIs.width + _noLinks.width);
    if (wrong is RcloneException && !(stopped?.call() ?? false)) {
      _asIs.width = _noLinks.width = 1;
      await Future<void>.delayed(_idle * 2);
      wrong = await pass(1);
    }
    if (most > 1 && _end == _End.server) await Future<void>.delayed(_idle * 2);
    if (wrong != null) throw wrong;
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
    final ways = await _checkedWays(at);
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
        if (_end != _End.server) {
          // Takes a link, or a folder with nothing in it.
          await _ops.rmdir(way.noLinks, path);
          continue;
        }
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
    for (final way in await _checkedWays(at)) {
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

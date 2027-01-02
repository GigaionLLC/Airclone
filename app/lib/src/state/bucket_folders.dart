import 'dart:async';
import 'dart:convert';

import 'package:airclone_rc/airclone_rc.dart';

import '../rclone/models/remote.dart';
import '../ui/preview_bytes.dart' show readObject;
import 'name_conflict.dart';
import 'remote_nature.dart';
import 'same_place.dart' show Place, splitOff;
import 's3_pager.dart' show S3NameTaken;

/// A small file that keeps a new folder where the storage has no folders, only
/// files with long names. It goes wherever its folder goes, like any other file.
const kFolderKeeper = '.airclone';

/// What is in it. JSON, so that it can hold settings of the folder one day; none
/// are read from it now.
const kFolderKeeperText =
    '{"airclone": 1, "note": "Keeps this folder, because this storage can\'t '
    'keep empty ones. You can delete this file."}';

/// Said where a new folder gets one.
const kFolderKeeperNote =
    "This storage can't keep empty folders, so a small $kFolderKeeper file is "
    'added.';

/// Said where a copy or move would land at the top of a storage that keeps
/// only buckets: a bucket has to be chosen first.
const kChooseBucketFirst = 'Choose a bucket first.';

/// Backends whose `Features.BucketBased` is true in rclone v1.76.1. This set
/// mirrors `BucketBased` in rclone; `azurefiles` is not in it because its root
/// is a real folder and can take files.
const kBucketBasedTypes = {
  's3',
  'b2',
  'google cloud storage',
  'azureblob',
  'swift',
  'oracleobjectstorage',
  'qingstor',
  'storj',
  'internetarchive',
  'memory',
};

/// Backends that show another remote's files, so their type alone does not say
/// whether their top level holds buckets. This is wider than the
/// single-target wrappers that [BucketFolders] unwraps for markers and config.
const kRemoteWrapperTypes = {
  'alias',
  'cache',
  'chunker',
  'combine',
  'compress',
  'crypt',
  'hasher',
  'union',
};

/// How long a copy or move waits for the bucket check of an unknown
/// destination before going ahead. Tests lower this.
Duration bucketTopCheckLimit = const Duration(seconds: 2);

/// Whether a transfer into [path] on [remote] would land at the top of a
/// storage that keeps only buckets. Local disks and types that cannot be
/// bucket storage are never asked; bucket backends, wrappers and an unknown
/// (empty) type are asked of [client] once with [BucketFolders.bucketIn],
/// giving up (false) on failure or after [limit].
Future<bool> destinationHoldsOnlyBuckets(
  RcloneClient client,
  Remote remote,
  String path, {
  Duration? limit,
}) async {
  if (path.isNotEmpty) return false;
  if (remote.isLocal || remote.type == 'local' || Natures.isDisk(remote.fs)) {
    return false;
  }
  final type = remote.type;
  if (type.isNotEmpty &&
      !kBucketBasedTypes.contains(type) &&
      !kRemoteWrapperTypes.contains(type)) {
    return false;
  }
  try {
    return await BucketFolders(client)
            .bucketIn((fs: remote.fs, path: path))
            .timeout(limit ?? bucketTopCheckLimit) !=
        null;
  } catch (_) {
    return false;
  }
}

/// Leaves [kFolderKeeper] out of what the engine counts. For counting only: a
/// transfer takes it along.
const Map<String, Object?> kNoFolderKeepers = {
  'FilterRule': ['- $kFolderKeeper'],
};

/// Makes folders, and removes empty ones, on object storage too.
///
/// Object storage calls making a folder a success and makes nothing. So a folder
/// that the user makes, or an empty one that they copy there, gets a file
/// [kFolderKeeper]. Other tools write an empty object `name/` instead. The engine
/// shows a folder for it and cannot remove that again, unless it is told of such
/// markers for the call (see [_marked]).
class BucketFolders {
  BucketFolders(this._client);

  final RcloneClient _client;
  RcOperations get _ops => RcApi(_client).operations;

  /// For this one operation: by the next, another remote can have the name.
  final _features = <String, Map<Object?, Object?>>{};

  Future<Map<Object?, Object?>> _featuresOf(String fs) async {
    if (_features[fs] case final f?) return f;
    try {
      final f = (await _ops.fsInfo(fs))['Features'];
      return _features[fs] = f is Map ? f : const {};
    } catch (_) {
      // Asked again the next time.
    }
    return const {};
  }

  /// Whether [fs] says it can hold an empty folder. Object storage cannot, and
  /// some of it fails when it is asked to make one.
  Future<bool> holdsEmpty(String fs) async =>
      (await _featuresOf(fs))['CanHaveEmptyDirectories'] == true;

  /// Whether there is object storage somewhere on [fs]. One that puts several
  /// remotes together can hold no empty folder as soon as one of them cannot.
  Future<bool> _hasBuckets(String fs) async {
    if (Natures.isDisk(fs)) return false;
    final f = await _featuresOf(fs);
    return f['BucketBased'] == true || f['CanHaveEmptyDirectories'] == false;
  }

  /// Whether a folder at [place] needs a file in it to exist.
  Future<bool> needsKeeper(Place place) async {
    if (!await _hasBuckets(place.fs)) return false;
    final f = await _featuresOf((await _down(place)).fs);
    return f['BucketBased'] == true && f['CanHaveEmptyDirectories'] == false;
  }

  Future<Map<String, Object?>> _configOf(String head) async {
    final (:name, :options) = Natures.partsOf(head);
    return name.startsWith(':')
        ? {'type': name.substring(1), ...options}
        : {...await RcApi(_client).config.get(name), ...options};
  }

  static (String, String) _split(String fs) {
    final end = remoteEnd(fs);
    return (fs.substring(0, end), fs.substring(end));
  }

  static String _joined(String fs, String path) => path.isEmpty
      ? fs
      : fs.endsWith(':') || fs.endsWith('/')
      ? '$fs$path'
      : '$fs/$path';

  /// Where [place] really is when it is on a remote that puts several together
  /// under a name each. The top of such a remote stays what it is.
  Future<Place> _down(Place place, [int depth = 0]) async {
    if (depth > 5 || Natures.isDisk(place.fs)) return place;
    final Map<String, Object?> config;
    final (head, tail) = _split(place.fs);
    try {
      config = await _configOf(head);
    } catch (_) {
      return place;
    }
    if (config['type'] != 'combine') return place;
    final inPath = tail.isEmpty;
    final way = (inPath ? place.path : tail).split('/').where((p) => p != '');
    if (way.isEmpty) return place;
    final rest = way.skip(1).join('/');
    for (final up in splitUpstreams('${config['upstreams']}')) {
      final at = up.indexOf('=');
      if (at < 0 || up.substring(0, at) != way.first) continue;
      final fs = up.substring(at + 1);
      return _down((
        fs: inPath ? fs : _joined(fs, rest),
        path: inPath ? rest : place.path,
      ), depth + 1);
    }
    return place;
  }

  /// The items of a list as the engine writes it: with spaces between them, and
  /// quotes around one that has a space itself.
  static List<String> splitUpstreams(String text) {
    final out = <String>[];
    final now = StringBuffer();
    var quoted = false;
    for (var i = 0; i < text.length; i++) {
      final c = text[i];
      if (c == '"') {
        if (quoted && i + 1 < text.length && text[i + 1] == '"') {
          now.write(c); // Two of them stand for one.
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

  /// Remotes that show what is on another one, which `remote` names.
  static const _wrappers = {'alias', 'crypt', 'chunker', 'compress', 'hasher'};

  /// [fs] for a call that is to see the markers of other tools, or null where
  /// the engine knows none. Only for removing them: with it, the engine also
  /// writes one for every folder that it makes.
  Future<String?> _marked(String fs, [int depth = 0]) async {
    if (depth > 5 || Natures.isDisk(fs)) return null;
    final (head, tail) = _split(fs);
    if (head.isEmpty) return null;
    final Map<String, Object?> config;
    try {
      config = await _configOf(head);
    } catch (_) {
      return null;
    }
    String plus(String option) =>
        '${head.substring(0, head.length - 1)},$option:$tail';
    final type = config['type'];
    if (const {'s3', 'google cloud storage', 'azureblob'}.contains(type)) {
      return plus('directory_markers=true');
    }
    final behind = config['remote'];
    if (!_wrappers.contains(type) || behind is! String) return null;
    final place = await _down((fs: behind, path: ''));
    final inner = await _marked(_joined(place.fs, place.path), depth + 1);
    return inner == null
        ? null
        : plus('remote="${inner.replaceAll('"', '""')}"');
  }

  /// What the service calls the thing that a new folder in [folder] would be,
  /// `bucket` or `container`, or null when it is a plain folder.
  Future<String?> bucketIn(Place folder) async {
    if (!await _hasBuckets(folder.fs)) return null;
    var at = await _down(folder);
    if ((await _featuresOf(at.fs))['BucketBased'] != true) return null;
    Object? type;
    for (var depth = 0; depth < 6; depth++) {
      if (placeOf(at.fs, at.path).length > 1) return null;
      try {
        final config = await _configOf(_split(at.fs).$1);
        type = config['type'];
        final behind = config['remote'];
        if (!_wrappers.contains(type) || behind is! String) break;
        at = await _down((fs: behind, path: at.path));
      } catch (_) {
        break;
      }
    }
    return const {'azureblob', 'swift'}.contains(type) ? 'container' : 'bucket';
  }

  /// What to know before making a folder in [folder], or null when there is
  /// nothing special about it.
  Future<String?> noteFor(Place folder) async {
    if (await bucketIn(folder) case final word?) return bucketNote(word);
    return await needsKeeper(folder) ? kFolderKeeperNote : null;
  }

  static const _isFile = 'There is a file with this name already.';

  /// Whether there is a file at [at], and no folder with the same name.
  Future<bool> _hasFile(
    Place at, {
    Future<S3NameTaken> Function(String folder, String name)? nameTaken,
  }) async {
    if (nameTaken != null) {
      final (:folder, :name) = splitOff(at);
      try {
        return await nameTaken(folder.path, name) == S3NameTaken.file;
      } catch (_) {
        return false;
      }
    }
    try {
      if ((await _ops.stat(at.fs, at.path))?.isDir ?? true) return false;
      // Some remotes can have both, and show the file.
      final said = await _ops.send('operations/stat', {
        'fs': at.fs,
        'remote': at.path,
        'opt': {'dirsOnly': true},
      });
      return said.containsKey('item') && said['item'] == null;
    } catch (_) {
      return false;
    }
  }

  /// Whether what is at [at] is a folder, or null when nothing is there. A server
  /// can need a moment to show what was made. True when the engine does not say.
  Future<bool?> _isFolder(
    Place at, {
    Future<S3NameTaken> Function(String folder, String name)? nameTaken,
  }) async {
    const waits = [Duration(milliseconds: 400), Duration(milliseconds: 1200)];
    if (nameTaken != null) {
      final (:folder, :name) = splitOff(at);
      for (var i = 0; ; i++) {
        try {
          final taken = await nameTaken(folder.path, name);
          if (taken == S3NameTaken.folder) return true;
          if (taken == S3NameTaken.file || taken == S3NameTaken.both) {
            return false;
          }
        } catch (_) {
          throw _failed('Could not check whether the name is free.');
        }
        if (i == waits.length) return null;
        await Future<void>.delayed(waits[i]);
      }
    }
    for (var i = 0; ; i++) {
      try {
        final said = await _ops.send('operations/stat', {
          'fs': at.fs,
          'remote': at.path,
        });
        if (!said.containsKey('item')) return true;
        if (said['item'] case final Map item) return item['IsDir'] != false;
      } catch (_) {
        return true;
      }
      if (i == waits.length) return null;
      await Future<void>.delayed(waits[i]);
    }
  }

  static RcloneException _failed(String why) =>
      RcloneException('operations/mkdir', why);

  /// Makes the folder [place], and throws when it is not there afterwards. The
  /// engine's word is not enough: it also calls it a success when a server that
  /// may only be read has done nothing.
  Future<void> make(
    Place place, {
    Future<S3NameTaken> Function(String folder, String name)? nameTaken,
  }) async {
    final at = await _hasBuckets(place.fs) ? await _down(place) : place;
    final bucket = at.path.isEmpty ? null : await bucketIn(splitOff(at).folder);
    try {
      if (bucket == null && await needsKeeper(at)) {
        await _putKeeper(at, nameTaken: nameTaken);
      } else {
        await _ops.mkdir(at.fs, at.path);
      }
    } on RcloneException catch (e) {
      if (bucket == null &&
          !_isUnreachable(e.message) &&
          await _hasFile(at, nameTaken: nameTaken)) {
        throw _failed(_isFile);
      }
      throw _failed(
        bucket == null
            ? plainReason(e.message, at.path)
            : bucketTrouble(bucket, e.message),
      );
    }
    if (await _isFolder(at, nameTaken: nameTaken) case final isFolder?) {
      // A server can call it a success where a file has the name.
      if (!isFolder && await _hasFile(at, nameTaken: nameTaken)) {
        throw _failed(_isFile);
      }
      return;
    }
    throw _failed(
      // The engine is content when somebody else has a bucket of that name.
      bucket == null
          ? 'The server reported success, but the folder is not there. You may '
                'not have the right to change anything here.'
          : 'The service made no $bucket. The name may belong to somebody else '
                'already, or you may not have the right to make one.',
    );
  }

  Future<void> _putKeeper(
    Place at, {
    Future<S3NameTaken> Function(String folder, String name)? nameTaken,
  }) async {
    final path = '${at.path}/$kFolderKeeper';
    if (nameTaken != null) {
      final (:folder, :name) = splitOff(at);
      final S3NameTaken there;
      final S3NameTaken keeper;
      try {
        there = await nameTaken(folder.path, name);
        if (there == S3NameTaken.file || there == S3NameTaken.both) {
          throw _failed(_isFile);
        }
        if (there == S3NameTaken.folder) return;
        // Asked for by itself: it may be somebody's.
        keeper = await nameTaken(at.path, kFolderKeeper);
      } on RcloneException {
        rethrow;
      } catch (_) {
        throw _failed('Could not check whether the name is free.');
      }
      if (keeper != S3NameTaken.none) return;
    } else {
      final there = await _ops.stat(at.fs, at.path);
      if (there != null) {
        if (there.isDir) return;
        throw _failed(_isFile);
      }
      // Asked for by itself: it may be somebody's.
      if (await _ops.stat(at.fs, path) != null) return;
    }
    final client = _client;
    if (client is! ObjectUploader) {
      throw _failed("This storage can't keep an empty folder.");
    }
    final bytes = utf8.encode(kFolderKeeperText);
    await (client as ObjectUploader).putObject(
      at.fs,
      path,
      Stream.value(bytes),
      length: bytes.length,
    );
  }

  /// The folders below [at], by their paths from there. Throws when that cannot
  /// be read.
  Future<List<String>> foldersIn(Place at) async => [
    for (final f in await _all(at, dirsOnly: true)) f.path,
  ];

  /// Everything below [at], with the paths from there. As a job: it can take
  /// longer than one call may.
  Future<List<RcloneFile>> _all(Place at, {bool dirsOnly = false}) async {
    const method = 'operations/list';
    final started = await _ops.listAsync(
      at.fs,
      at.path,
      opt: {
        ...const {'recurse': true, 'noModTime': true, 'noMimeType': true},
        if (dirsOnly) 'dirsOnly': true,
      },
    );
    Object? out = started;
    if (started['jobid'] case final num id) {
      var wait = const Duration(milliseconds: 30);
      while (true) {
        final st = await RcApi(_client).job.status(id.toInt());
        if (st['finished'] == true) {
          if (st['success'] != true) {
            throw RcloneException(method, '${st['error']}');
          }
          out = st['output'];
          break;
        }
        await Future<void>.delayed(wait);
        if (wait < const Duration(seconds: 1)) wait *= 2;
      }
    }
    final files = out is Map
        ? RcOperations.parseList(out.cast<String, dynamic>())
        : null;
    if (files == null) throw RcloneException(method, 'No answer.');
    final from = at.path.isEmpty ? 0 : at.path.length + 1;
    return [
      for (final f in files)
        RcloneFile(
          name: f.name,
          path: f.path.substring(from),
          size: f.size,
          isDir: f.isDir,
        ),
    ];
  }

  /// Makes those of [folders] that did not get to [at] because they are empty.
  /// An empty path is [at] itself. Returns the ones that could not be made.
  Future<List<String>> keep(
    Place at,
    Iterable<String> folders, {
    Future<S3NameTaken> Function(String folder, String name)? nameTaken,
  }) async {
    var there = <String>{};
    try {
      there = {...await foldersIn(at)};
    } on RcloneException catch (e) {
      if (!e.message.contains('not found')) return [...folders];
    }
    // One with a folder in it comes with that one.
    final around = {
      for (final f in folders)
        if (f.isNotEmpty)
          f.contains('/') ? f.substring(0, f.lastIndexOf('/')) : '',
    };
    final missing = [
      for (final f in folders)
        if (!there.contains(f) && !around.contains(f)) f,
    ];
    final failed = <String>[];
    var next = 0;
    Future<void> work() async {
      while (next < missing.length) {
        final f = missing[next++];
        try {
          await make((
            fs: at.fs,
            path: f.isEmpty ? at.path : '${at.path}/$f',
          ), nameTaken: nameTaken);
        } catch (_) {
          failed.add(f);
        }
      }
    }

    await Future.wait([for (var i = 0; i < 6; i++) work()]);
    return failed;
  }

  static int _deep(String path) => '/'.allMatches(path).length;

  /// Removes the folder [at] when nothing is in it but folders, markers and files
  /// that this app made to keep one. Everything else stays, a [kFolderKeeper]
  /// with other content too: that is somebody's.
  Future<void> removeEmpty(Place at) async {
    if (at.path.isEmpty) return;
    try {
      final all = await _all(at);
      final files = [
        for (final f in all)
          if (!f.isDir) f,
      ];
      for (final f in files) {
        if (!await _isOurs(at.fs, f, '${at.path}/${f.path}')) return;
      }
      for (final f in files) {
        await _ops.deleteFile(at.fs, '${at.path}/${f.path}');
      }
      final folders = [
        for (final f in all)
          if (f.isDir) '${at.path}/${f.path}',
        at.path,
      ]..sort((a, b) => _deep(b).compareTo(_deep(a)));
      // Removes a marker and nothing else, should a file have come meanwhile.
      final place = await _down(at);
      final cut = at.path.length - place.path.length;
      final marked = await _marked(place.fs);
      for (final f in folders) {
        try {
          marked == null
              ? await _ops.rmdir(at.fs, f)
              : await _ops.rmdir(marked, f.substring(cut));
        } catch (_) {
          // The caller looks at what is left.
        }
      }
    } on RcloneException {
      // The same.
    }
  }

  /// Whether [f], at [path] on [fs], is a [kFolderKeeper] as this app writes it.
  Future<bool> _isOurs(String fs, RcloneFile f, String path) async {
    final ours = utf8.encode(kFolderKeeperText);
    if (f.name != kFolderKeeper || f.size != ours.length) return false;
    final stop = Completer<void>();
    try {
      final read = await readObject(
        _client.objectRef(fs, path),
        limit: ours.length,
        stop: stop.future,
      ).timeout(const Duration(seconds: 20));
      return !read.cut &&
          utf8.decode(read.bytes, allowMalformed: true) == kFolderKeeperText;
    } catch (_) {
      return false;
    } finally {
      stop.complete();
    }
  }

  static bool _has(String said, String words) =>
      RegExp(words, caseSensitive: false).hasMatch(said);

  static bool _isDenied(String said) => _has(
    said,
    r'Access ?(is )?Denied|Forbidden|not authorized|unauthorized|'
    r'AuthorizationFail|permission|read[- ]?only|InvalidAccessKey|'
    r'StatusCode: 40[13]|\b405 Method',
  );

  static bool _isUnreachable(String said) =>
      _has(said, r'\bdial (tcp|udp)|no such host|i/o timeout|TLS handshake');

  /// Why the folder [path] could not be made, from what the engine [said].
  static String plainReason(String said, [String path = '']) {
    // A folder can have any of these words in its name.
    var why = said;
    if (path.isNotEmpty) {
      why = why.replaceAll(path, '').replaceAll(path.replaceAll('/', r'\'), '');
    }
    if (_has(why, r'\bread[- ]?only\b|\bmethod not allowed\b')) {
      return 'This place can only be read, not changed.';
    }
    if (_isDenied(why)) return 'You do not have the right to write here.';
    if (_has(
      why,
      'quota|no space|not enough space|disk full|Insufficient ?Storage',
    )) {
      return 'There is no room left here.';
    }
    if (_has(
      why,
      r'name.{0,40}(syntax is incorrect|invalid|not valid|not allowed|too long)|'
      r'(invalid|illegal|malformed|disallowed).{0,20}(name|path|character)',
    )) {
      return 'This name is not allowed here.';
    }
    if (_isUnreachable(why)) return 'The server could not be reached.';
    if (_has(
      why,
      r'cannot find the (path|file|drive)|no such file or directory|'
      r'device is not ready|network (path|name)',
    )) {
      return 'The place for it is not there. It may have been renamed, deleted '
          'or disconnected.';
    }
    // All that the Web UI is told.
    if (_has(why, 'upload did not complete')) {
      return 'The small $kFolderKeeper file could not be written. You may not '
          'have the right to write here.';
    }
    // The service's own words, without the numbers around them.
    return RegExp(r'api error \w+: (.+)$').firstMatch(said)?[1] ?? said;
  }

  /// Why a [word] (a bucket) could not be made, from what the engine [said].
  static String bucketTrouble(String word, String said) {
    if (_has(said, 'AlreadyOwnedByYou|you already own')) {
      return 'You have a $word with this name already.';
    }
    if (_has(
      said,
      'AlreadyExists|already exists|name.{0,30}(taken|in use)|not available',
    )) {
      return word == 'bucket'
          ? 'Somebody else has a bucket with this name already.'
          : 'There is a $word with this name already.';
    }
    if (_has(
      said,
      'Invalid ?(Bucket|Container|Resource)? ?Name|'
      'invalid.{0,20}name|name.{0,20}(invalid|not valid)',
    )) {
      return 'This name is not allowed for a $word. $_bucketNames.';
    }
    if (_has(said, 'TooManyBuckets|quota|limit')) {
      return 'Your account cannot have more ${word}s.';
    }
    if (_isDenied(said)) {
      return 'You do not have the right to make a $word. Open one that is there '
          'and make the folder in it.';
    }
    return plainReason(said);
  }

  static const _bucketNames = 'Use 3 to 63 small letters, digits or hyphens';

  /// Said where a new folder would be a [word].
  static String bucketNote(String word) =>
      'Here, a new folder is a new $word. $_bucketNames'
      '${word == 'bucket' ? ', and a name that nobody else has' : ''}.';
}

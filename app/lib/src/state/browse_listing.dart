/// Listing a folder the fast way, for every layout and engine.
///
/// One rclone listing of a folder normally asks the S3 backend for each
/// object's metadata because the real modification time is stored in object
/// metadata, not in the bucket listing: one HEAD per file, one after another.
/// At 30 ms a request, a thousand files already outlast the app's 30-second
/// RPC timeout, and a million files can never finish.
///
/// The browse listing therefore:
///  * uses the server's listing date (LastModified) through a connection
///    string override, ONLY for the listing Fs, never for the cached remote Fs
///    that copies, syncs, checks and compares use;
///  * asks for no MIME type (which also reads metadata on some backends); the
///    UI takes the type from the file name;
///  * runs `operations/list` as a job, with progress and Stop, so there is no
///    30-second RPC timeout and leaving the folder cancels the engine work.
///
/// For folders small enough (<= kRealDateFolderLimit rows) a second job fetches
/// the real modification times and replaces the server dates afterwards. Bigger
/// folders keep the upload date and the file area says so.
library;

import 'dart:async';

import 'package:airclone_rc/airclone_rc.dart';

import '../rclone/models/remote.dart';

/// Backends whose rclone `ModTime` reads object metadata with one request per
/// object (source: rclone backend code; see PROOF-big / the handover table).
/// They understand `override.use_server_modtime=true`.
const Set<String> kServerModTimeBackends = {
  's3',
  'swift',
  'oracleobjectstorage',
};

/// How many rows may be in a folder before the real-date background job is
/// skipped and the upload date stays.
const int kRealDateFolderLimit = 1000;

/// The options a browse listing sends. `noMimeType` is true everywhere: the
/// app names types from the extension, and on S3/swift/oracle asking for the
/// type would read object metadata again (a request per file).
Map<String, Object?> browseListOpt({bool recurse = false}) => {
  'noModTime': false,
  'noMimeType': true,
  'showHash': false,
  if (recurse) 'recurse': true,
};

/// Whether [remote] uses the server-date fast listing (and therefore needs the
/// background real-date job or the upload-date notice).
bool usesServerDates(Remote remote) =>
    kServerModTimeBackends.contains(remote.type);

/// Inserts `key=value` as a backend parameter into an rclone connection string
/// (`name:` / `name:path` / `:type,params:path`), unless already present.
///
/// Kept pure and tested: the local backend's `copy_links` parameter uses the
/// same connection-string mechanism.
String _withFsOverride(String fs, String key, String value) {
  final eq = '$key=$value';
  final colon = fs.startsWith(':') ? fs.indexOf(':', 1) : fs.indexOf(':');
  if (fs.contains(eq)) return fs;
  if (colon < 0) return '$fs,$eq';
  final head = fs.substring(0, colon);
  final tail = fs.substring(colon);
  // A bare `name:` has no parameter separator yet; `name:a` / `:type,params:`
  // put the new parameter after the existing ones.
  return '$head,$eq$tail';
}

/// The Fs string used ONLY for the fast browse listing of [remote].
///
/// A connection string with `override.use_server_modtime=true` gets its own
/// Fs-cache entry, and that backend instance alone has `ci.UseServerModTime`
/// set. Copies, syncs, checks, compares and edits keep using [Remote.fs], so
/// they still compare real metadata dates. (A per-call `_config` does not work
/// for synchronous rc calls and can leak into a cached Fs; proved against the
/// real engine in the big-folder proof.)
String browseListFs(Remote remote, {String? fs}) {
  final base = fs ?? remote.listFs;
  if (!usesServerDates(remote)) return base;
  var out = _withFsOverride(base, 'override.use_server_modtime', 'true');
  // rclone's Fs cache key (fs.ConfigString) ignores extra config on a named
  // remote ({hash} suffix only for backend options, not global overrides).
  // A backend option that is harmless on this listing-only Fs gives the
  // override Fs its own cache entry, so copies/syncs/checks using the plain
  // remote never get the server-modtime Fs. Tested against a real engine.
  switch (remote.type) {
    case 's3':
      out = _withFsOverride(out, 'no_head_object', 'true');
    case 'swift':
      out = _withFsOverride(out, 'no_chunk', 'true');
    case 'oracleobjectstorage':
      out = _withFsOverride(out, 'disable_checksum', 'false');
  }
  return out;
}

/// The plain Fs used for the background real-date job: no server-date override.
String realDateListFs(Remote remote) => remote.listFs;

/// Thrown when a listing was stopped by the user or because its folder was
/// left. Callers drop it silently; it is not a folder error.
class FolderListCancelled implements Exception {
  const FolderListCancelled();
  @override
  String toString() => 'FolderListCancelled';
}

/// One `operations/list` job with progress and Stop. Works with an engine that
/// answers inline (tests, old engines) as well as one that returns a job id.
class FolderListJob {
  FolderListJob({
    required this.client,
    required this.remote,
    required this.folder,
    this.fs,
    this.opt,
    this.group,
    this.onProgress,
    this.progressEvery = const Duration(milliseconds: 200),
    this.firstPoll = const Duration(milliseconds: 50),
    this.maxPoll = const Duration(milliseconds: 400),
  });

  final RcloneClient client;
  final Remote remote;
  final String folder;

  /// Overrides for special callers (the plain date job uses the real Fs).
  final String? fs;
  final Map<String, Object?>? opt;

  /// Stats group to read progress from. Created unique by the caller; deleted
  /// when the job ends.
  final String? group;
  final void Function(int count)? onProgress;
  final Duration progressEvery;
  final Duration firstPoll;
  final Duration maxPoll;

  int? _jobId;
  bool _stopped = false;
  bool _done = false;
  Completer<void>? _wake;
  DateTime _lastProgressAt = DateTime.fromMillisecondsSinceEpoch(0);

  int? get jobId => _jobId;
  bool get stopped => _stopped;

  /// Ask the engine to stop, and wake the poll loop at once. Safe twice.
  void stop() {
    if (_stopped) return;
    _stopped = true;
    final id = _jobId;
    if (id != null) {
      unawaited(
        client.rpc('job/stop', {'jobid': id}).then((_) {}, onError: (_) {}),
      );
    }
    final w = _wake;
    _wake = null;
    if (w != null && !w.isCompleted) w.complete();
  }

  Future<void> _sleep(Duration d) {
    final w = Completer<void>();
    _wake = w;
    final timer = Timer(d, () {
      if (!w.isCompleted) w.complete();
    });
    return w.future.whenComplete(() {
      timer.cancel();
      if (identical(_wake, w)) _wake = null;
    });
  }

  Future<void> _progress(bool force) async {
    final g = group;
    final cb = onProgress;
    if (g == null || cb == null) return;
    final now = DateTime.now();
    if (!force && now.difference(_lastProgressAt) < progressEvery) return;
    _lastProgressAt = now;
    try {
      final stats = await RcApi(client).core.stats(group: g);
      final listed = stats['listed'];
      if (listed is num) {
        final raw = listed.toInt();
        if (raw > 0) {
          // rclone's WithListP counts each page, then DirSorted adds the whole
          // list once more at the end (2N). Until the job answers, report a
          // lower bound that is never above the true count: ceil(raw / 2) is
          // <= N both while pages are counted (raw <= N) and after DirSorted
          // doubles it (raw = 2N -> N). The finished answer reports exact N.
          final n = (raw + 1) ~/ 2;
          cb(n);
        }
      }
    } catch (_) {
      // The group does not exist until the job has started, or the engine has
      // no stats (in-process fakes).
    }
  }

  Future<void> _cleanupGroup() async {
    final g = group;
    if (g == null) return;
    try {
      await client.rpc('core/stats-delete', {'group': g});
    } catch (_) {
      // Best effort.
    }
  }

  /// Run the listing to completion, or throw [FolderListCancelled].
  Future<List<RcloneFile>> run() async {
    final params = <String, dynamic>{
      'fs': fs ?? browseListFs(remote),
      'remote': folder,
      'opt': opt ?? browseListOpt(),
      '_async': true,
      if (group != null) '_group': group,
    };
    final started = await client.rpc('operations/list', params);
    if (_stopped) {
      final id = (started['jobid'] as num?)?.toInt();
      if (id != null) {
        unawaited(
          client.rpc('job/stop', {'jobid': id}).then((_) {}, onError: (_) {}),
        );
      }
      throw const FolderListCancelled();
    }
    // Inline answer: an engine that ignored `_async` (fakes, some old paths).
    if (started.containsKey('list')) {
      final list = RcOperations.parseList(started);
      if (list == null) {
        throw RcloneException(
          'operations/list',
          'The answer held no list of files.',
        );
      }
      _done = true;
      onProgress?.call(list.length);
      return list;
    }
    final id = (started['jobid'] as num?)?.toInt();
    if (id == null) {
      throw RcloneException(
        'operations/list',
        'The answer held no job id or list.',
      );
    }
    _jobId = id;
    if (_stopped) {
      unawaited(
        client.rpc('job/stop', {'jobid': id}).then((_) {}, onError: (_) {}),
      );
      throw const FolderListCancelled();
    }
    var wait = firstPoll;
    while (true) {
      await _sleep(wait);
      if (_stopped) {
        throw const FolderListCancelled();
      }
      final status = await RcApi(client).job.status(id);
      if (_stopped) throw const FolderListCancelled();
      if (status['finished'] == true) {
        _done = true;
        _jobId = null;
        if (status['success'] != true) {
          final message = '${status['error'] ?? ''}';
          await _cleanupGroup();
          throw RcloneException(
            'operations/list',
            message.isEmpty ? 'Listing failed.' : message,
          );
        }
        final output = status['output'];
        final list = output is Map
            ? RcOperations.parseList(output.cast<String, dynamic>())
            : null;
        if (list == null) {
          await _cleanupGroup();
          throw RcloneException(
            'operations/list',
            'The answer held no list of files.',
          );
        }
        // The honest final count (never rclone's doubled DirSorted listing count).
        onProgress?.call(list.length);
        await _cleanupGroup();
        return list;
      }
      await _progress(false);
      wait = wait * 1.5 > maxPoll
          ? maxPoll
          : Duration(microseconds: (wait.inMicroseconds * 1.5).round());
    }
  }

  bool get done => _done;
}

/// Runs `operations/list` for [folder] through [FolderListJob]. Used by simple
/// callers that do not show progress or Stop; the 30-second sync RPC timeout is
/// avoided because it is a job.
Future<List<RcloneFile>> listFolderFast(
  RcloneClient client,
  Remote remote,
  String folder,
) => FolderListJob(client: client, remote: remote, folder: folder).run();

/// A background job that fetches the real modification times for a folder small
/// enough (<= kRealDateFolderLimit). The caller commits the server-date listing
/// first and applies the result when this finishes; stop it when the folder is
/// left.
class RealDatesJob {
  RealDatesJob({
    required this.client,
    required this.remote,
    required this.folder,
  }) : _job = FolderListJob(
         client: client,
         remote: remote,
         folder: folder,
         fs: realDateListFs(remote),
         opt: browseListOpt(),
       );

  final RcloneClient client;
  final Remote remote;
  final String folder;
  final FolderListJob _job;

  void stop() => _job.stop();
  bool get stopped => _job.stopped;

  /// Real dates by path; null values are left out by the merger. Throws
  /// [FolderListCancelled] when stopped.
  Future<Map<String, DateTime?>> run() async {
    final files = await _job.run();
    return {for (final f in files) f.path: f.modTime};
  }
}

/// Replace server dates in [entries] with the real dates from [realByPath],
/// keeping every other field (including selection-relevant names/paths).
List<RcloneFile> applyRealDates(
  List<RcloneFile> entries,
  Map<String, DateTime?> realByPath,
) => [
  for (final e in entries)
    if (realByPath.containsKey(e.path) &&
        realByPath[e.path] != null &&
        realByPath[e.path] != e.modTime)
      RcloneFile(
        name: e.name,
        path: e.path,
        isDir: e.isDir,
        size: e.size,
        mimeType: e.mimeType,
        modTime: realByPath[e.path],
        id: e.id,
        hashes: e.hashes,
        onlineOnly: e.onlineOnly,
      )
    else
      e,
];

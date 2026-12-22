import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:airclone_rc/airclone_rc.dart';
import '../rclone/models/remote.dart';
import 'engine_controller.dart';

/// Joins a remote-relative parent path with a leaf [name], avoiding a leading
/// slash when [parent] is empty (the remote root).
String join(String parent, String name) =>
    parent.isEmpty ? name : '$parent/$name';

/// Returns the parent portion of a remote-relative [path] (everything before the
/// last `/`), or the empty string when [path] is already at the root.
String _parentOf(String path) {
  final i = path.lastIndexOf('/');
  return i < 0 ? '' : path.substring(0, i);
}

/// Cancels a long [FileOps.compare].
///
/// A comparison over a large tree runs for minutes, and until now the dialog
/// offered no way out: closing it left the job running on the engine. Holding
/// the jobid is what makes a real cancel possible rather than a cosmetic one.
class CompareJob {
  RcloneClient? _client;
  int? _jobid;
  bool _cancelled = false;

  /// True once [cancel] has been called. [FileOps.compare] returns null.
  bool get cancelled => _cancelled;

  void _attach(RcloneClient client, int jobid) {
    _client = client;
    _jobid = jobid;
  }

  /// Stops the running comparison. Safe before the job exists and safe twice.
  Future<void> cancel() async {
    _cancelled = true;
    final c = _client;
    final j = _jobid;
    if (c == null || j == null) return;
    try {
      await RcApi(c).job.stop(j);
    } catch (_) {
      // Best effort: the job may already have finished. The caller has stopped
      // waiting either way, and a failed stop must not surface as an error.
    }
  }
}

/// Result of an `operations/check` comparison, bucketed by outcome. Each list
/// holds remote-relative file paths. [usedHash] is false when rclone had no
/// common hash to compare with (it then compared by size/modtime only, or by
/// streaming bytes when download was requested).
class CompareResult {
  const CompareResult({
    required this.success,
    required this.status,
    required this.hashType,
    required this.match,
    required this.missingOnSrc,
    required this.missingOnDst,
    required this.differ,
    required this.error,
  });

  final bool success;
  final String status;
  final String hashType;
  final List<String> match;
  final List<String> missingOnSrc;
  final List<String> missingOnDst;
  final List<String> differ;
  final List<String> error;

  bool get usedHash => hashType.isNotEmpty && hashType != 'none';

  factory CompareResult.fromRpc(Map<String, dynamic> m) {
    List<String> l(Object? v) =>
        (v as List?)?.whereType<String>().toList() ?? const [];
    return CompareResult(
      success: m['success'] == true,
      status: (m['status'] as Object?)?.toString() ?? '',
      hashType: (m['hashType'] as Object?)?.toString() ?? '',
      match: l(m['match']),
      missingOnSrc: l(m['missingOnSrc']),
      missingOnDst: l(m['missingOnDst']),
      differ: l(m['differ']),
      error: l(m['error']),
    );
  }
}

/// Synchronous, single-shot file operations against a [Remote] via the rclone RC.
///
/// These are the quick, non-streaming mutations the browser issues directly
/// (create / rename / delete). Long-running transfers belong to the jobs module.
/// Every method that changes something resolves once rclone reports success and
/// throws [RcloneException] on failure, a missing engine included; callers
/// refresh the browser afterwards.
class FileOps {
  FileOps(this._ref);

  final Ref _ref;

  /// The live engine client, or `null` when the engine is not ready.
  RcloneClient? get _client => _ref.read(engineControllerProvider).client;

  /// The live engine client, for an operation that must not look done when
  /// there is no engine to do it.
  RcloneClient _clientFor(String method) =>
      _client ?? (throw RcloneException(method, 'Engine not ready'));

  /// Creates a new folder named [name] under [parentPath] within [r].
  ///
  /// Maps to `operations/mkdir {fs, remote}` where `remote` is the full
  /// remote-relative path of the new folder.
  Future<void> newFolder(Remote r, String parentPath, String name) async {
    final client = _clientFor('operations/mkdir');
    await RcApi(client).operations.mkdir(r.fs, join(parentPath, name));
  }

  /// Renames the entry at [path] within [r] to [newName], keeping it in place.
  ///
  /// Maps to `operations/movefile` within a single remote (src/dst fs equal),
  /// which overwrites whatever already has the new name without a word. So the
  /// folder is listed first, and a name that is taken, or a folder that cannot
  /// be listed, throws and renames nothing. A file that appears between the two
  /// calls is still lost; rclone has no rename that refuses to overwrite.
  Future<void> rename(Remote r, String path, String newName) async {
    const method = 'operations/movefile';
    final client = _clientFor(method);
    final parent = _parentOf(path);
    final oldName = path.substring(path.lastIndexOf('/') + 1);
    if (newName == oldName) return;
    if (const {'', '.', '..'}.contains(newName) || newName.contains('/')) {
      throw RcloneException(method, '"$newName" cannot be used as a name.');
    }
    final there = await RcApi(
      client,
    ).operations.listOrNull(r.listFs, parent, opt: Remote.namesOpt);
    if (there == null) {
      throw RcloneException(
        method,
        'Could not check whether the name is free.',
      );
    }
    // Google Drive allows two files with one name; a path cannot say which.
    for (final dir in [false, true]) {
      if (there.where((e) => e.name == oldName && e.isDir == dir).length > 1) {
        throw RcloneException(
          method,
          'There are several here with the name "$oldName", and they '
          "can't be told apart by it.",
        );
      }
    }
    final taken = await _takenBy(client, r, there, oldName, newName);
    if (taken != null) {
      throw RcloneException(
        method,
        'A file or folder named "$taken" already exists here.',
      );
    }
    await RcApi(client).operations.moveFile(
      srcFs: r.fs,
      srcRemote: path,
      dstFs: r.fs,
      dstRemote: join(parent, newName),
    );
  }

  /// The name in [there] that a rename from [oldName] to [newName] would land
  /// on, or null when it is free. The entry's own old name does not count, so
  /// changing only the case of a name works.
  Future<String?> _takenBy(
    RcloneClient client,
    Remote r,
    List<RcloneFile> there,
    String oldName,
    String newName,
  ) async {
    String? otherCase;
    for (final e in there) {
      if (e.name == newName) return e.name;
      if (e.name != oldName && e.name.toLowerCase() == newName.toLowerCase()) {
        otherCase = e.name;
      }
    }
    if (otherCase == null) return null;
    // Two files on one backend, the same file on another. Without a clear
    // answer it counts as the same.
    try {
      final info = await RcApi(client).operations.fsInfo(r.fs);
      final features = info['Features'];
      if (features is Map && features['CaseInsensitive'] == false) return null;
    } catch (_) {
      // Not known.
    }
    return otherCase;
  }

  /// Deletes [f] (located under [parentPath]) within [r].
  ///
  /// Directories use `operations/purge` (recursive, removes contents); files use
  /// `operations/deletefile`. Returning normally means it is gone: anything
  /// else throws, a missing engine included.
  Future<void> deleteEntry(Remote r, RcloneFile f, String parentPath) async {
    final method = f.isDir ? 'operations/purge' : 'operations/deletefile';
    final client = _clientFor(method);
    // Any of these joined to a folder names that folder or the one above it.
    if (const {'', '.', '..'}.contains(f.name)) {
      throw RcloneException(method, 'This entry has no usable name.');
    }
    final remote = join(parentPath, f.name);
    if (!f.isDir) {
      await RcApi(client).operations.deleteFile(r.fs, remote);
      return;
    }
    // As a job: a big folder outlives the 30-second rpc timeout, which would
    // report "couldn't delete" while the engine is still deleting it.
    final started = await RcApi(
      client,
    ).operations.purge(r.fs, remote, options: const RcOptions(async: true));
    final jobid = (started['jobid'] as num?)?.toInt();
    if (jobid == null) return; // answered inline
    var wait = const Duration(milliseconds: 50);
    while (true) {
      final st = await RcApi(client).job.status(jobid);
      if (st['finished'] == true) {
        if (st['success'] == true) return;
        final err = (st['error'] ?? '').toString();
        throw RcloneException(method, err.isEmpty ? 'failed' : err);
      }
      await Future<void>.delayed(wait);
      if (wait < const Duration(seconds: 1)) wait *= 2;
    }
  }

  /// Compares [srcFs] against [dstFs] (`operations/check`) and returns the
  /// per-bucket file lists. Set [download] to compare by streaming bytes when
  /// the backends share no hash. Returns null only when the engine isn't ready.
  /// [config] and [filter] are passed straight through as rclone's `_config` /
  /// `_filter` blocks. The dry-run preview supplies the SAME ones the transfer
  /// will run with: check honours both, so a comparison made under different
  /// rules describes a different operation than the one about to happen.
  /// Pass a [CompareJob] to be able to cancel a long comparison.
  ///
  /// Runs ASYNC (`_async`) and polls `job/status`. The synchronous form could
  /// not survive its own success: every rpc carries a 30-second timeout, and a
  /// real tree does not answer inside it. A user comparing 13,356 files got
  /// `TimeoutException after 0:00:30` — the feature failing precisely on the
  /// trees big enough to need a preview. Each poll is a fast call, so there is
  /// no wall to hit, and the jobid gives the caller something to cancel.
  Future<CompareResult?> compare(
    String srcFs,
    String dstFs, {
    bool download = false,
    Map<String, dynamic>? config,
    Map<String, dynamic>? filter,
    CompareJob? job,
    Duration pollEvery = const Duration(milliseconds: 400),
  }) async {
    final client = _client;
    if (client == null) return null;
    final started = await RcApi(client).operations.check(
      srcFs: srcFs,
      dstFs: dstFs,
      download: download,
      // The four bucket flags default on, which is what this asked for.
      options: RcOptions(
        async: true,
        config: (config != null && config.isNotEmpty) ? config : null,
        filter: (filter != null && filter.isNotEmpty) ? filter : null,
      ),
    );
    final jobid = (started['jobid'] as num?)?.toInt();
    // An engine that answered inline rather than with a jobid is still a valid
    // answer - take it rather than insisting on the async shape.
    if (jobid == null) return CompareResult.fromRpc(started);
    job?._attach(client, jobid);
    if (job?.cancelled ?? false) {
      await job!.cancel(); // cancelled between dispatch and attach
      return null;
    }
    while (true) {
      await Future<void>.delayed(pollEvery);
      if (job?.cancelled ?? false) return null;
      final st = await RcApi(client).job.status(jobid);
      if (st['finished'] != true) continue;
      if (st['success'] != true) {
        final err = (st['error'] ?? '').toString();
        // A stopped job reports failure; that is a cancel, not a fault.
        if (job?.cancelled ?? false) return null;
        throw RcloneException('operations/check', err.isEmpty ? 'failed' : err);
      }
      final out = st['output'];
      return CompareResult.fromRpc(
        out is Map ? out.cast<String, dynamic>() : const <String, dynamic>{},
      );
    }
  }

  /// Whether [fs] has any entry at its ROOT: false when it is empty, true when
  /// it is not, null when it cannot be read at all.
  ///
  /// A SHALLOW list, deliberately. The empty-source guard used to answer this
  /// with `operations/size` - a full recursive walk - BEFORE the first dialog
  /// appeared. On a 13,000-file tree that is a multi-second dead click, and a
  /// spinner does not make an O(tree) call in that position the right design.
  /// One listing answers the cases that actually happen (the source was deleted,
  /// renamed, or emptied) at the cost of one round trip.
  ///
  /// What it does NOT catch is a source that is a tree of empty directories: its
  /// root lists non-empty while it holds no files, so a one-way sync from it
  /// still deletes everything at the destination. That case is caught later, on
  /// the destructive path only - see the caller.
  Future<bool?> isRootEmpty(String fs) async {
    final client = _client;
    if (client == null) return null;
    try {
      // listOrNull, not list: an answer with no listing in it must stay
      // distinguishable from an empty directory, because the caller is about
      // to decide whether writing here is safe.
      final entries = await RcApi(client).operations.listOrNull(
        fs,
        '',
        opt: const {'noModTime': true, 'showHash': false},
      );
      return entries?.isEmpty;
    } catch (_) {
      return null; // unreadable - the caller refuses rather than guesses
    }
  }

  /// File count + total byte size of [fs] (`operations/size`). [fs] is a full
  /// `remote:path` filesystem spec; `bytes` may be negative when unknown, and
  /// leaves out the `sizeless` files, whose size the backend does not know.
  Future<(int count, int bytes, {int sizeless})> folderSize(String fs) async {
    final client = _clientFor('operations/size');
    final res = await RcApi(client).operations.size(fs);
    int n(Object? v) => v is num ? v.toInt() : 0;
    return (n(res['count']), n(res['bytes']), sizeless: n(res['sizeless']));
  }

  /// Streams [url] straight into [r] at [folderPath] (`operations/copyurl`),
  /// deriving the filename from the URL — no local round-trip. Throws when the
  /// folder already has a file of that name: only rclone knows the name it
  /// derives, so there is nothing to ask the user about beforehand.
  Future<void> copyUrl(Remote r, String folderPath, String url) async {
    final client = _clientFor('operations/copyurl');
    await RcApi(client).operations.copyUrl(
      fs: r.fs,
      remote: folderPath,
      url: url,
      autoFilename: true,
      noClobber: true,
    );
  }

  /// Empties the backend trash / aborts incomplete uploads (`operations/cleanup`).
  /// Throws [RcloneException] when the backend doesn't support it.
  Future<void> cleanup(Remote r) async {
    final client = _clientFor('operations/cleanup');
    await RcApi(client).operations.cleanup(r.fs);
  }
}

/// Exposes a single [FileOps] bound to the provider [Ref].
final fileOpsProvider = Provider<FileOps>(FileOps.new);

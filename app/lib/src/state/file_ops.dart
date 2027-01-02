import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:airclone_rc/airclone_rc.dart';
import '../rclone/models/remote.dart';
import 'bucket_folders.dart';
import 'disk_links.dart';
import 'engine_controller.dart';
import 'engine_flags.dart';
import 'file_undo.dart';
import 'follows_links.dart';
import 'name_conflict.dart';
import 's3_pager.dart';
import 'server_links.dart';
import 'set_aside.dart';
import 'transfer_options.dart';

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

/// [path] within [r] as an fs of its own, for the `sync/*` calls, which take
/// whole folders.
///
/// Always ends in a slash: a bucket can hold a file and a folder with one name,
/// and without the slash the backend looks for the file first.
String folderFs(Remote r, String path) {
  final fs = r.fs;
  final joined = fs.isEmpty || fs.endsWith(':') || fs.endsWith('/');
  return '$fs${joined ? '' : '/'}$path/';
}

/// The engine stopped answering about a job it may still be running.
class _LostJob extends RcloneException {
  _LostJob(super.method, super.message);
}

/// Cancels a long [FileOps.compare], the delete of a folder, or as many counts of
/// [FileOps.folderSize] as it was given to.
///
/// A comparison over a large tree runs for minutes, and until now the dialog
/// offered no way out: closing it left the job running on the engine. Holding
/// the jobid is what makes a real cancel possible rather than a cosmetic one.
class CompareJob {
  RcloneClient? _client;
  final _jobids = <int>{};
  bool _cancelled = false;

  /// True once [cancel] has been called. [FileOps.compare] returns null.
  bool get cancelled => _cancelled;

  void _attach(RcloneClient client, int jobid) {
    _client = client;
    _jobids.add(jobid);
  }

  /// It has ended, so there is nothing to stop any more.
  void _detach(int jobid) => _jobids.remove(jobid);

  /// Stops what is running. Safe before the job exists and safe twice.
  Future<void> cancel() async {
    _cancelled = true;
    final c = _client;
    if (c == null) return;
    await Future.wait([
      for (final j in _jobids)
        // Best effort: the job may already have finished. The caller has stopped
        // waiting either way, and a failed stop must not surface as an error.
        RcApi(c).job.stop(j).then((_) {}, onError: (_) {}),
    ]);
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
  /// Returning normally means that it is there: see [BucketFolders.make].
  Future<void> newFolder(
    Remote r,
    String parentPath,
    String name, {
    bool parentPartial = false,
  }) async {
    final client = _clientFor('operations/mkdir');
    await BucketFolders(client).make(
      (fs: r.fs, path: join(parentPath, name)),
      nameTaken: parentPartial
          ? (folder, n) => _checkName(client, r, folder, n)
          : null,
    );
  }

  /// Whether [name] exists in [folder] on [r] through the direct S3 client.
  /// For partial listings only: throws [S3UnsupportedNameException] for an
  /// unsafe name, and [S3PagingException] when the pager or a request fails.
  Future<S3NameTaken> nameTaken(Remote r, String folder, String name) {
    final client = _clientFor('operations/stat');
    return _checkName(client, r, folder, name);
  }

  Future<S3NameTaken> _checkName(
    RcloneClient client,
    Remote r,
    String folder,
    String name,
  ) => s3NameTaken(
    client: client,
    remote: r,
    folder: folder,
    name: name,
    engineFlags: _ref.read(engineFlagsProvider),
  );

  /// What a new folder in [parentPath] would be to the service, `bucket` or
  /// `container`, or null when it is a plain folder.
  Future<String?> bucketIn(Remote r, String parentPath) async {
    final client = _client;
    // Only the first two folders can be the top of what is behind a remote.
    if (client == null || r.isLocal || parentPath.contains('/')) return null;
    try {
      return await BucketFolders(client).bucketIn((fs: r.fs, path: parentPath));
    } catch (_) {
      return null;
    }
  }

  /// What to know before making a folder in [parentPath], in a line, or null.
  Future<String?> newFolderNote(Remote r, String parentPath) async {
    final client = _client;
    if (client == null || r.isLocal) return null;
    try {
      return await BucketFolders(client).noteFor((fs: r.fs, path: parentPath));
    } catch (_) {
      return null;
    }
  }

  /// Whether there is anything called [name] in the folder [parentPath].
  Future<bool> isThere(Remote r, String parentPath, String name) async {
    final client = _clientFor('operations/stat');
    final path = join(parentPath, name);
    return await RcApi(client).operations.stat(r.fs, path) != null ||
        await DiskLinks(client).isAt((fs: r.fs, path: path));
  }

  /// Renames the entry at [path] within [r] to [newName], keeping it in place.
  ///
  /// A file maps to `operations/movefile` within a single remote (src/dst fs
  /// equal), which overwrites whatever already has the new name without a word.
  /// So the folder it is in is listed first, and a name that is taken, or a
  /// folder that cannot be listed, throws and renames nothing. The engine is
  /// told to leave alone what has the name by then; it calls that a success, so
  /// the old name is looked for afterwards. What remains is the moment between
  /// the engine's own look and the rename.
  ///
  /// `movefile` refuses folders, so those go through [_renameFolder]. [isDir]
  /// says which one is meant where a file and a folder share the name; without
  /// it the listing decides.
  Future<void> rename(
    Remote r,
    String path,
    String newName, {
    bool? isDir,
    bool recordUndo = false,
    bool folderPartial = false,
  }) async {
    if (!recordUndo || newName == path.split('/').last) {
      await _rename(
        r,
        path,
        newName,
        isDir: isDir,
        folderPartial: folderPartial,
      );
      return;
    }
    final client = _clientFor('operations/movefile');
    final partialFolder = folderPartial ? _parentOf(path) : null;
    final checks = FileUndoChecks(
      client,
      engineFlags: _ref.read(engineFlagsProvider),
      partial: folderPartial
          ? (place) =>
                place.remote.fs == r.fs &&
                _parentOf(place.path) == partialFolder
          : null,
    );
    final history = _ref.read(undoHistoryProvider.notifier);
    final generation = history.generation;
    final old = (remote: r, path: path);
    final target = (remote: r, path: join(_parentOf(path), newName));
    var wasLink = false;
    var known = true;
    try {
      wasLink = await checks.isLink(old);
    } catch (_) {
      // A rename may still work even when there is too little proof for undo.
      known = false;
    }
    if (!identical(_client, client)) {
      throw RcloneException('operations/movefile', 'The engine changed.');
    }
    final was = await _rename(
      r,
      path,
      newName,
      isDir: isDir,
      folderPartial: folderPartial,
    );
    if (!known) return;
    final item = await checks.arrival(
      old,
      target,
      isDir: was?.isDir ?? isDir ?? false,
      size: was?.size,
      link: wasLink,
      oldPartial: folderPartial,
      arrivedPartial: folderPartial,
    );
    if (item != null && identical(_client, client)) {
      history.remember(UndoAction(rename: true, items: [item]), generation);
    }
  }

  Future<String?> undoRename(
    UndoItem item, {
    required bool Function() valid,
    FileUndoChecks? checks,
  }) async {
    final client = _clientFor('operations/movefile');
    final folders = <(String, String)>{
      if (item.arrivedPartial)
        (item.arrived.remote.fs, _parentOf(item.arrived.path)),
      if (item.oldPartial) (item.old.remote.fs, _parentOf(item.old.path)),
    };
    FileUndoChecks makeChecks() =>
        checks?.fresh() ??
        FileUndoChecks(
          client,
          engineFlags: _ref.read(engineFlagsProvider),
          partial: (place) =>
              folders.contains((place.remote.fs, _parentOf(place.path))),
        );
    Future<void> checkAgain() async {
      // Looked at afresh each time: nothing is kept from the check before.
      final why = await makeChecks().canRestore(item);
      if (why != null || !valid() || !identical(_client, client)) {
        throw RcloneException(
          'operations/movefile',
          why ?? 'The location or engine changed.',
        );
      }
    }

    try {
      await checkAgain();
    } on RcloneException catch (error) {
      return error.message;
    }
    String? engineError;
    try {
      await _rename(
        item.arrived.remote,
        item.arrived.path,
        item.old.path.split('/').last,
        isDir: item.record.isDir,
        checkAgain: checkAgain,
        renameOnly: item.arrived.remote.isDisk,
        folderPartial: item.arrivedPartial || item.oldPartial,
      );
    } on RcloneException catch (error) {
      engineError = error.message;
    }
    if (engineError == null) return null;
    final where = await makeChecks().result(item, rename: true);
    return where == null ? null : [engineError, where].join(' ');
  }

  /// Renames, and returns what the listing said of the entry before.
  Future<RcloneFile?> _rename(
    Remote r,
    String path,
    String newName, {
    bool? isDir,
    Future<void> Function()? checkAgain,
    bool renameOnly = false,
    bool folderPartial = false,
  }) async {
    const method = 'operations/movefile';
    final client = _clientFor(method);
    final parent = _parentOf(path);
    final oldName = path.substring(path.lastIndexOf('/') + 1);
    if (newName == oldName) return null;
    if (const {'', '.', '..'}.contains(newName) || newName.contains('/')) {
      throw RcloneException(method, '"$newName" cannot be used as a name.');
    }
    if (folderPartial &&
        (!isSafeS3NamePart(newName) || newName.contains('/'))) {
      throw RcloneException(method, '"$newName" cannot be used as a name.');
    }
    final List<RcloneFile>? there;
    if (folderPartial) {
      final S3NameTaken oldTaken;
      final S3NameTaken targetTaken;
      try {
        oldTaken = await _checkName(client, r, parent, oldName);
        targetTaken = await _checkName(client, r, parent, newName);
      } on S3UnsupportedNameException catch (e) {
        throw RcloneException(method, e.message);
      } catch (_) {
        throw RcloneException(
          method,
          'Could not check whether the name is free.',
        );
      }
      if (targetTaken != S3NameTaken.none) {
        throw RcloneException(
          method,
          'A file or folder named "$newName" already exists here.',
        );
      }
      if (oldTaken == S3NameTaken.none) {
        throw RcloneException(
          method,
          'Could not check whether the name is free.',
        );
      }
      RcloneFile? oldFile;
      if (oldTaken == S3NameTaken.file || oldTaken == S3NameTaken.both) {
        try {
          final res = await RcApi(client).operations.send('operations/stat', {
            'fs': r.fs,
            'remote': path,
            'opt': {'filesOnly': true},
          });
          final item = res['item'];
          if (item is Map) {
            oldFile = RcloneFile.fromJson(item.cast<String, dynamic>());
          }
        } catch (_) {
          oldFile = null;
        }
        if (oldTaken == S3NameTaken.file && oldFile == null) {
          throw RcloneException(
            method,
            'Could not check whether the name is free.',
          );
        }
      }
      there = [
        ?oldFile,
        if (oldTaken == S3NameTaken.folder || oldTaken == S3NameTaken.both)
          RcloneFile(name: oldName, path: path, isDir: true, size: 0),
      ];
    } else {
      there = await RcApi(
        client,
      ).operations.listOrNull(r.listFs, parent, opt: Remote.namesOpt);
    }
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
    final kinds = {
      for (final e in there)
        if (e.name == oldName) e.isDir,
    };
    if (isDir == null && kinds.length > 1) {
      throw RcloneException(
        method,
        'There is both a file and a folder with the name "$oldName".',
      );
    }
    final was = there
        .where(
          (e) =>
              e.name == oldName && e.isDir == (isDir ?? kinds.contains(true)),
        )
        .firstOrNull;
    if (isDir ?? kinds.contains(true)) {
      final names = folderPartial
          ? const <String>{}
          : {for (final e in there) e.name};
      await _renameFolder(
        client,
        r,
        parent,
        oldName,
        newName,
        names,
        checkAgain: checkAgain,
        folderPartial: folderPartial,
        targetKnownFree: folderPartial,
      );
      return was;
    }
    final links = DiskLinks(client);
    final (from, to) = (
      (fs: r.fs, path: path),
      (fs: r.fs, path: join(parent, newName)),
    );
    if (await links.isUnseenAt(from)) {
      await checkAgain?.call();
      await links.rename(from, to);
      return was;
    }
    // One that leads nowhere is in no listing.
    if (newName.toLowerCase() != oldName.toLowerCase() &&
        await links.isAt(to)) {
      throw RcloneException(
        method,
        'A link named "$newName" already exists here.',
      );
    }
    await checkAgain?.call();
    await RcApi(client).operations.moveFile(
      srcFs: r.fs,
      srcRemote: path,
      dstFs: r.fs,
      dstRemote: join(parent, newName),
      options: RcOptions(
        config: {
          'IgnoreExisting': true,
          if (renameOnly) ...DiskLinks.renameOnly,
        },
      ),
    );
    if (await _stillCalled(
      client,
      r,
      path,
      newName,
      folderPartial: folderPartial,
    )) {
      throw RcloneException(
        method,
        'It was not renamed. There may be a file named "$newName" here by now, '
        'which was not replaced.',
      );
    }
    return was;
  }

  /// Whether the file at [path] has kept its name. Where only the case was to
  /// change, the remote may find it by either name, so its folder has to say.
  Future<bool> _stillCalled(
    RcloneClient client,
    Remote r,
    String path,
    String newName, {
    bool folderPartial = false,
  }) async {
    final ops = RcApi(client).operations;
    final oldName = path.substring(path.lastIndexOf('/') + 1);
    try {
      if (folderPartial) {
        final taken = await _checkName(client, r, _parentOf(path), oldName);
        return taken == S3NameTaken.file || taken == S3NameTaken.both;
      }
      if (oldName.toLowerCase() != newName.toLowerCase()) {
        return await ops.stat(r.fs, path) != null;
      }
      final there = await ops.listOrNull(
        r.listFs,
        _parentOf(path),
        opt: Remote.namesOpt,
      );
      if (there != null) return there.any((e) => e.name == oldName);
    } catch (_) {
      // Said below.
    }
    throw RcloneException(
      'operations/movefile',
      'Could not check the result. Refresh to see what it is called now.',
    );
  }

  /// Renames a folder with `sync/move`, which renames on the remote where the
  /// backend can and otherwise moves file by file.
  ///
  /// The danger is a target that already IS this folder, as `Photos` is
  /// `photos` on Windows: moving file by file then finds every file in place
  /// and deletes the "source". So the target is asked for first, and a change
  /// of case only goes through a temporary name when the target answers.
  Future<void> _renameFolder(
    RcloneClient client,
    Remote r,
    String parent,
    String oldName,
    String newName,
    Set<String> names, {
    Future<void> Function()? checkAgain,
    bool folderPartial = false,
    bool targetKnownFree = false,
  }) async {
    const method = 'sync/move';
    // The engine follows it, and would rename the folder that it leads to. Where
    // it moves file by file, it would also empty what a link in it leads to.
    final links = ServerLinks(client);
    final from = (fs: r.fs, path: join(parent, oldName));
    if (await links.isLink(from)) {
      throw RcloneException(
        method,
        '"$oldName" is a link to another folder on the server. It cannot be '
        'renamed from here, and nothing was changed.',
      );
    }
    var link = await links.linkInRename(from);
    link ??= await links.following.linkInRename(from);
    if (link == null && followsLinks(_ref) != false) {
      link = await links.anyDisk.linkInRename(from);
    }
    if (link != null) {
      throw RcloneException(
        method,
        '"$link" in it is a link to another folder, and renaming '
        'would empty that folder: the files are moved one by one here. Nothing '
        'was changed.',
      );
    }
    // An engine on Windows reads a backslash in an fs as a path separator, so
    // this would move another folder, or move this one into a new folder.
    if ('$parent$oldName$newName'.contains(r'\')) {
      final about = await RcApi(client).core.send('core/version', const {});
      if (about['os'] == 'windows') {
        throw RcloneException(
          method,
          r'A folder with "\" in its path or name cannot be renamed here.',
        );
      }
    }
    String at(String name) => folderFs(r, join(parent, name));
    Future<bool> inUseNow() async {
      if (!folderPartial) return _answers(client, at(newName));
      try {
        return await _checkName(client, r, parent, newName) != S3NameTaken.none;
      } on S3UnsupportedNameException catch (e) {
        throw RcloneException(method, e.message);
      } catch (_) {
        throw RcloneException(
          method,
          'Could not check whether the name is free.',
        );
      }
    }

    final inUse = folderPartial && targetKnownFree ? false : await inUseNow();
    if (inUse && newName.toLowerCase() != oldName.toLowerCase()) {
      throw RcloneException(
        method,
        'A file or folder named "$newName" already exists here.',
      );
    }

    String? temp;
    if (inUse) {
      var n = DateTime.now().millisecondsSinceEpoch;
      do {
        temp = 'airclone-rename-${(n++).toRadixString(36)}';
      } while (names.contains(temp));
    }
    final candidates = [oldName, newName, ?temp];
    // Object storage does not move folders, only the files in them.
    final folders = BucketFolders(client);
    final inside = await folders.needsKeeper(from)
        ? ['', ...await folders.foldersIn(from)]
        : null;
    await checkAgain?.call();
    try {
      if (temp == null) {
        await _moveFolder(client, at(oldName), at(newName));
      } else {
        await _moveFolder(client, at(oldName), at(temp));
        if (await inUseNow()) {
          throw RcloneException(method, '"$newName" is still in use.');
        }
        await _moveFolder(client, at(temp), at(newName));
      }
    } on _LostJob catch (e) {
      // Not undone: two moves of one folder at a time could lose files.
      final now = await _present(
        client,
        r,
        parent,
        candidates,
        folderPartial: folderPartial,
      );
      throw RcloneException(method, '${e.message} ${_whereabouts(now)}'.trim());
    } catch (e) {
      var now = await _present(
        client,
        r,
        parent,
        candidates,
        folderPartial: folderPartial,
      );
      if (temp != null && (now == null || now.contains(temp))) {
        try {
          await _moveFolder(client, at(temp), at(oldName));
        } catch (_) {
          // The message below says where it is.
        }
        now = await _present(
          client,
          r,
          parent,
          candidates,
          folderPartial: folderPartial,
        );
      }
      final why = _reason(e);
      if (now != null && now.length == 1 && now.single == oldName) {
        throw RcloneException(method, why);
      }
      throw RcloneException(
        method,
        '${_whereabouts(now, orElse: candidates)} ($why)',
      );
    }
    if (inside != null) {
      final lost = await folders.keep(
        (fs: r.fs, path: join(parent, newName)),
        inside,
        nameTaken: folderPartial
            ? (folder, name) => _checkName(client, r, folder, name)
            : null,
      );
      if (lost.isNotEmpty) {
        final now = await _present(
          client,
          r,
          parent,
          candidates,
          folderPartial: folderPartial,
        );
        if (now != null && !now.contains(newName)) {
          throw RcloneException(
            method,
            '"$oldName" was not renamed, because "$newName" could not be made. '
            'You may not have the right to write here.',
          );
        }
        throw RcloneException(
          method,
          'The files are in "$newName" now, but the empty folders could not be '
          'made there. They are still in "$oldName".',
        );
      }
      await folders.removeEmpty(from);
    }
    // A move that skipped something still counts as a success for the engine.
    final now = await _present(
      client,
      r,
      parent,
      candidates,
      folderPartial: folderPartial,
    );
    if (now != null && now.contains(oldName)) {
      throw RcloneException(
        method,
        'Not everything was moved. ${_whereabouts(now)}',
      );
    }
  }

  /// Whether [fs] leads to a folder. Throws when that is not clear.
  ///
  /// Asked with the very fs the move will use, so it sees what the move sees:
  /// the engine keeps an fs, and what it knows about it, for some minutes.
  Future<bool> _answers(RcloneClient client, String fs) async {
    final unclear = RcloneException(
      'sync/move',
      'Could not check whether the name is free.',
    );
    final List<RcloneFile>? inside;
    try {
      inside = await RcApi(client).operations.listOrNull(
        fs,
        '',
        opt: const {'noModTime': true, 'showHash': false},
      );
    } on RcloneException catch (e) {
      if (e.message.contains('directory not found')) return false;
      throw unclear;
    }
    if (inside == null) throw unclear;
    if (inside.isNotEmpty) return true;
    // A bucket lists any name at all as an empty folder.
    try {
      final info = await RcApi(client).operations.fsInfo(fs);
      final features = info['Features'];
      return !(features is Map && features['CanHaveEmptyDirectories'] == false);
    } catch (_) {
      return true;
    }
  }

  /// Moves everything in [srcFs] to [dstFs], empty folders included, and waits.
  /// What has the same name there is left alone, and its twin stays in [srcFs].
  Future<void> _moveFolder(
    RcloneClient client,
    String srcFs,
    String dstFs, {
    Map<String, Object?> config = const {'IgnoreExisting': true},
    Map<String, Object?>? filter,
    CompareJob? stop,
  }) async {
    const method = 'sync/move';
    final int jobid;
    try {
      final job = await RcApi(client).sync.move(
        srcFs: srcFs,
        dstFs: dstFs,
        // Both, or a backend that moves file by file drops the empty ones.
        extra: const {'createEmptySrcDirs': true, 'deleteEmptySrcDirs': true},
        options: RcOptions(async: true, config: config, filter: filter),
      );
      jobid = job.id;
    } catch (e) {
      // rclone itself says 500 at most. Anything else, such as no answer or a
      // proxy's error page, leaves open whether it has started.
      final status = e is RcloneException ? e.statusCode : null;
      if (status != null && status <= 500) rethrow;
      throw _LostJob(method, 'The engine did not answer (${_reason(e)}).');
    }
    stop?._attach(client, jobid);
    if (stop?.cancelled ?? false) await stop!.cancel();
    await _finished(client, method, jobid, patience: 10);
  }

  /// Moves what is in the folder [from] at the top of [r] to the top itself,
  /// over what has the same names there. With [aside], what it replaces is kept
  /// in the folder of that name meanwhile, and what did not get its new one is
  /// put back when this fails. Neither folder is left when it works.
  Future<void> moveUp(
    Remote r,
    String from, {
    String? aside,
    CompareJob? stop,
  }) async {
    final client = _clientFor('sync/move');
    var filter = filterLeavingOut(null, from);
    if (aside != null) filter = filterLeavingOut(filter, aside);
    try {
      await _moveFolder(
        client,
        folderFs(r, from),
        r.fs,
        config: {
          'IgnoreTimes': true,
          ...oneByOne(r.fs, r.fs),
          if (aside != null) 'BackupDir': folderFs(r, aside),
        },
        filter: filter,
        stop: stop,
      );
    } on _LostJob {
      rethrow; // It may still be busy with it.
    } catch (_) {
      if (aside != null) await putFolderBack(r, aside, '');
      rethrow;
    }
    if (aside != null) await removeFolder(r, aside);
    await removeFolder(r, from);
  }

  /// Puts the files in folder [aside] back into [path] on [r], except those that
  /// have another one in their place, and removes [aside] with these. An empty
  /// [path] is the top of [r], where [aside] is then too.
  ///
  /// With [keepsRest] those stay in [aside], and it goes only when it is empty.
  Future<void> putFolderBack(
    Remote r,
    String aside,
    String path, {
    bool keepsRest = false,
  }) async {
    final client = _clientFor('sync/move');
    final ops = RcApi(client).operations;
    if (await ops.stat(r.fs, aside) == null) return;
    // A server may still be busy with a rename that was stopped, and put one
    // more file there. So a remote is looked at again before the rest goes.
    for (final _ in [1, if (!r.isLocal && !keepsRest) 2]) {
      await _moveFolder(
        client,
        folderFs(r, aside),
        path.isEmpty ? r.fs : folderFs(r, path),
        config: {'IgnoreExisting': true, ...oneByOne(r.fs, r.fs)},
        filter: path.isEmpty ? filterLeavingOut(null, aside) : null,
      );
      if (await ops.stat(r.fs, aside) == null) return;
    }
    if (!keepsRest) return removeFolder(r, aside);
    try {
      await ops.rmdir(r.fs, aside);
    } on RcloneException {
      // There is something in it.
    }
  }

  /// Removes the folder [path] with everything in it, if there is one.
  Future<void> removeFolder(Remote r, String path) async {
    if (path.isEmpty) return;
    final client = _clientFor('operations/purge');
    if (await RcApi(client).operations.stat(r.fs, path) == null) return;
    if (r.isDisk) return _deleteDiskFolder(client, r, path, null);
    await _deleteServerFolder(client, r, path, null);
  }

  /// Which of [candidates] are folders in [parent] now, or null when it can't be
  /// read.
  Future<List<String>?> _present(
    RcloneClient client,
    Remote r,
    String parent,
    List<String> candidates, {
    bool folderPartial = false,
  }) async {
    if (folderPartial) {
      try {
        final out = <String>[];
        for (final c in candidates) {
          final taken = await _checkName(client, r, parent, c);
          if (taken == S3NameTaken.folder || taken == S3NameTaken.both) {
            out.add(c);
          }
        }
        return out;
      } catch (_) {
        return null;
      }
    }
    try {
      final there = await RcApi(
        client,
      ).operations.listOrNull(r.listFs, parent, opt: Remote.namesOpt);
      if (there == null) return null;
      final names = {
        for (final e in there)
          if (e.isDir) e.name,
      };
      return [
        for (final c in candidates)
          if (names.contains(c)) c,
      ];
    } catch (_) {
      return null;
    }
  }

  /// [e] in a few words. The text of a failed decode is a piece of the answer.
  String _reason(Object e) => switch (e) {
    RcloneException() => e.message,
    FormatException() => 'unreadable answer',
    _ => '$e',
  };

  /// Tells the user where to look for a folder whose rename went wrong.
  String _whereabouts(List<String>? names, {List<String> orElse = const []}) {
    String quoted(List<String> l) => l.map((n) => '"$n"').join(' and ');
    if (names == null) {
      return orElse.isEmpty
          ? 'Refresh to see what the folder is called now.'
          : 'The folder may now be called one of these: ${quoted(orElse)}.';
    }
    return switch (names.length) {
      0 => 'The folder is no longer listed here.',
      1 => 'The folder is now called ${quoted(names)}.',
      _ => 'Its contents are now split between ${quoted(names)}.',
    };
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
      if (canonicalName(e.name) == canonicalName(newName)) return e.name;
      if (e.name != oldName &&
          canonicalName(e.name.toLowerCase()) ==
              canonicalName(newName.toLowerCase())) {
        otherCase = e.name;
      }
    }
    if (otherCase == null || !await _ignoresCase(client, r)) return null;
    return otherCase;
  }

  /// Whether names on [r] that differ only in case are one name: two files on
  /// one backend, the same file on another. Without a clear answer they are.
  Future<bool> ignoresCase(Remote r) async {
    final client = _client;
    return client == null || await _ignoresCase(client, r);
  }

  Future<bool> _ignoresCase(RcloneClient client, Remote r) async {
    try {
      final info = await RcApi(client).operations.fsInfo(r.fs);
      final features = info['Features'];
      return !(features is Map && features['CaseInsensitive'] == false);
    } catch (_) {
      return true;
    }
  }

  /// Deletes [f] (located under [parentPath]) within [r].
  ///
  /// Directories use `operations/purge` (recursive, removes contents); files use
  /// `operations/deletefile`. Returning normally means it is gone: anything
  /// else throws, a missing engine included. [job] can stop it half way through
  /// a folder.
  Future<void> deleteEntry(
    Remote r,
    RcloneFile f,
    String parentPath, {
    CompareJob? job,
  }) async {
    final method = f.isDir ? 'operations/purge' : 'operations/deletefile';
    final client = _clientFor(method);
    // Any of these joined to a folder names that folder or the one above it.
    if (const {'', '.', '..'}.contains(f.name)) {
      throw RcloneException(method, 'This entry has no usable name.');
    }
    final remote = join(parentPath, f.name);
    if (!f.isDir) {
      // On a disk the way it is listed: otherwise a link is not found. It is the
      // link that goes.
      final fs = r.isDisk ? r.listFs : r.fs;
      try {
        await RcApi(client).operations.deleteFile(fs, remote);
      } on RcloneException catch (e) {
        // A link to nothing looks like a file that is not there.
        if (r.isDisk ||
            !e.message.contains('not found') ||
            !await ServerLinks(client).clearBroken((fs: fs, path: remote))) {
          rethrow;
        }
      }
      return;
    }
    if (r.isDisk) return _deleteDiskFolder(client, r, remote, job);
    await _deleteServerFolder(client, r, remote, job);
    // The engine leaves the markers of other tools, and the folder with them.
    final folders = BucketFolders(client);
    final at = (fs: r.fs, path: remote);
    if (await folders.needsKeeper(at) &&
        await _folderStillThere(client, r, remote)) {
      await folders.removeEmpty(at);
    }
  }

  /// Whether the folder at [path] on [r] still has something under it after a
  /// delete.
  ///
  /// On a plain S3 remote the direct client asks S3 for one key under
  /// `[path]/`; an rclone `operations/stat` of a directory that is gone (or
  /// kept only by a marker) lists its whole parent folder to find it.
  /// Any doubt about the direct answer keeps that stat, unchanged.
  Future<bool> _folderStillThere(
    RcloneClient client,
    Remote r,
    String path,
  ) async {
    try {
      final target = s3FolderTarget(path);
      // A whole bucket has no prefix: an empty one is still there.
      if (target == null || target.prefix.isEmpty) {
        throw const S3PagingException('no folder to check');
      }
      return await withS3Pager(
        client,
        r,
        engineFlags: _ref.read(engineFlagsProvider),
        work: (pager) async {
          final page = await pager.fetchPage(
            bucket: target.bucket,
            prefix: target.prefix,
            maxKeys: 1,
          );
          return page.entries.isNotEmpty;
        },
      );
    } catch (_) {
      return await RcApi(client).operations.stat(r.fs, path) != null;
    }
  }

  /// A purge of a link to a folder empties the folder that it leads to. So this
  /// first removes [remote] as if it were empty, which takes a link and nothing
  /// else, and goes on only for what is certain to be a folder itself.
  Future<void> _deleteDiskFolder(
    RcloneClient client,
    Remote r,
    String remote,
    CompareJob? job,
  ) async {
    final fs = r.unlinkedFs;
    if (await _removeEmpty(client, fs, remote)) return;
    if (job?.cancelled ?? false) {
      throw RcloneException('operations/purge', 'Stopped.');
    }
    await _purge(client, fs, remote, job);
  }

  /// Removes [remote] on [fs], which follows no links, when it is a link or an
  /// empty folder. False when it is a folder with something in it.
  Future<bool> _removeEmpty(
    RcloneClient client,
    String fs,
    String remote,
  ) async {
    final ops = RcApi(client).operations;
    try {
      await ops.rmdir(fs, remote);
      return true;
    } on RcloneException catch (e) {
      // No system says that of a link. Another answer is not clear enough.
      if (!_notEmpty(e) && (await ops.stat(fs, remote))?.isDir != true) {
        rethrow;
      }
      return false;
    }
  }

  static bool _notEmpty(RcloneException e) =>
      e.message.toLowerCase().contains('not empty');

  /// A remote may lead to a disk of this computer, and follow the links there
  /// (`copy_links`). So on such a one this goes on like [_deleteDiskFolder]. The
  /// links in the folder are only looked for when they are what is left of it.
  Future<void> _deleteServerFolder(
    RcloneClient client,
    Remote r,
    String remote,
    CompareJob? job,
  ) async {
    final links = ServerLinks(client);
    final fs = await links.onDisk.without(r.fs);
    if (fs == r.fs) return _deleteBehind(client, links, fs, remote, job);
    final at = (fs: r.fs, path: remote);
    bool stopped() => job?.cancelled ?? false;
    try {
      // Of a union, a part of it may still be in object storage, which has no
      // empty folders to remove.
      if (await _removeEmpty(client, fs, remote) &&
          await RcApi(client).operations.stat(fs, remote) == null) {
        return;
      }
    } on RcloneException {
      // A union does not find a link that it is not to follow. Each of its
      // remotes does.
      if (!await links.onDisk.clear(at, stopped: stopped)) return;
      rethrow;
    }
    if (stopped()) throw RcloneException('operations/purge', 'Stopped.');
    try {
      return await _deleteBehind(client, links, fs, remote, job);
    } on _LostJob {
      rethrow;
    } on RcloneException catch (e) {
      if (stopped() || !_notEmpty(e)) rethrow;
    }
    if (!await links.onDisk.clear(at, stopped: stopped, begun: true)) return;
    // Links to files are left. Those are safe to delete.
    await _purge(client, r.fs, remote, job);
  }

  /// On an SFTP server the same goes for every link in the folder too, and the
  /// engine does not say what is one. So these go first (see [ServerLinks]). When
  /// one cannot be removed, or it is not known what is behind the remote, this
  /// throws and nothing is deleted.
  Future<void> _deleteBehind(
    RcloneClient client,
    ServerLinks links,
    String fs,
    String remote,
    CompareJob? job,
  ) async {
    final noLinks = await links.without(fs);
    if (noLinks == fs) return _purge(client, fs, remote, job);
    final at = (fs: fs, path: remote);
    bool stopped() => job?.cancelled ?? false;
    if (!await links.clear(at, stopped: stopped)) return;
    try {
      // Follows none that has come meanwhile.
      return await _purge(client, noLinks, remote, job);
    } on _LostJob {
      rethrow;
    } on RcloneException {
      if (stopped()) rethrow;
    }
    // Links to files are left, which it did not see. Those are safe to delete.
    if (!await links.clear(at, stopped: stopped, begun: true)) return;
    await _purge(client, fs, remote, job);
  }

  Future<void> _purge(
    RcloneClient client,
    String fs,
    String remote,
    CompareJob? job,
  ) async {
    const method = 'operations/purge';
    // As a job: a big folder outlives the 30-second rpc timeout, which would
    // report "couldn't delete" while the engine is still deleting it.
    final started = await RcApi(
      client,
    ).operations.purge(fs, remote, options: const RcOptions(async: true));
    final jobid = (started['jobid'] as num?)?.toInt();
    if (jobid == null) return; // answered inline
    job?._attach(client, jobid);
    if (job?.cancelled ?? false) await job!.cancel();
    await _finished(client, method, jobid, patience: 10);
  }

  /// Waits for job [jobid], returns its answer, and throws when it failed. The
  /// engine may leave up to [patience] status calls in a row unanswered before
  /// this gives up on it. It waits no longer once [unless] is cancelled.
  Future<Map<String, dynamic>> _finished(
    RcloneClient client,
    String method,
    int jobid, {
    int patience = 0,
    CompareJob? unless,
  }) async {
    var wait = const Duration(milliseconds: 50);
    var missed = 0;
    while (true) {
      if (unless?.cancelled ?? false) throw RcloneException(method, 'Stopped.');
      Map<String, dynamic>? st;
      try {
        st = await RcApi(client).job.status(jobid);
        missed = 0;
      } catch (e) {
        if (patience == 0) rethrow;
        if (++missed > patience) {
          throw _LostJob(
            method,
            'The engine stopped answering, and may still be busy with it '
            '(${_reason(e)}).',
          );
        }
      }
      if (st != null && st['finished'] == true) {
        if (st['success'] == true) {
          return (st['output'] as Map?)?.cast<String, dynamic>() ?? const {};
        }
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
  /// A file that only keeps the folder ([kFolderKeeper]) is nothing: a sync from
  /// there deletes as much as one from an empty folder.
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
      return entries?.every((e) => e.name == kFolderKeeper && !e.isDir);
    } catch (_) {
      return null; // unreadable - the caller refuses rather than guesses
    }
  }

  /// File count + total byte size of [fs] (`operations/size`). [fs] is a full
  /// `remote:path` filesystem spec; `bytes` may be negative when unknown, and
  /// leaves out the `sizeless` files, whose size the backend does not know. A
  /// file that only keeps a folder ([kFolderKeeper]) does not count.
  ///
  /// The engine lists the whole tree for it, which can take many minutes, so it
  /// runs as a job like [compare]. Cancel [job] when nobody wants the answer any
  /// more: this then throws, and the engine stops counting.
  Future<(int count, int bytes, {int sizeless})> folderSize(
    String fs, {
    CompareJob? job,
  }) async {
    const method = 'operations/size';
    final client = _clientFor(method);
    if (job?.cancelled ?? false) throw RcloneException(method, 'Stopped.');
    var res = await RcApi(client).operations.size(
      fs,
      extra: const {'_filter': kNoFolderKeepers, '_async': true},
    );
    // Without a number it is the answer.
    if (res['jobid'] case final num id) {
      final jobid = id.toInt();
      job?._attach(client, jobid);
      if (job?.cancelled ?? false) await job!.cancel();
      try {
        res = await _finished(client, method, jobid, patience: 10, unless: job);
      } finally {
        job?._detach(jobid);
      }
    }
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

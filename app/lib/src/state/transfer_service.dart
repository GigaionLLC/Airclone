import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../rclone/models/job.dart';
import '../rclone/models/remote.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'engine_controller.dart';
import 'file_ops.dart';
import 'jobs_controller.dart';
import 'name_conflict.dart';
import 'transfer_options.dart';

/// Builds async rclone transfers and registers them as [Job]s so the Jobs panel
/// can track progress.
///
/// Every transfer runs with `_async: true` and a unique `_group` of the form
/// `airclone/<jobId>` so the poller in [JobsController] can scope `core/stats`
/// to exactly this transfer. The rclone `{jobid}` from the kick-off response is
/// stored back on the job.
class TransferService {
  TransferService(this._ref);

  final Ref _ref;

  /// Copy or move [srcPath] within [srcRemote] to [dstPath] within [dstRemote].
  ///
  /// Decides file-vs-directory by stat'ing the source: a single file uses
  /// `operations/copyfile`/`operations/movefile`; a directory (or unknown) uses
  /// `sync/copy`/`sync/move` over the full fs strings. A folder takes its empty
  /// folders along, and a moved one does not stay behind itself.
  ///
  /// Only with [replaces] may it write over what has the name already: the user
  /// has said so. Otherwise the name was free when they were last asked, and the
  /// engine is told to leave alone what may have come since, while the job was
  /// waiting or before a [retry]. The job then fails and says why.
  Future<void> transfer({
    required Remote srcRemote,
    required String srcPath,
    required Remote dstRemote,
    required String dstPath,
    required JobType type,
    bool replaces = false,
  }) async {
    final jobs = _ref.read(jobsControllerProvider.notifier);

    final job = jobs.add(
      type: type,
      source: '${srcRemote.name}:$srcPath',
      dest: '${dstRemote.name}:$dstPath',
      status: JobStatus.queued,
    );

    if (_ref.read(engineControllerProvider).client == null) {
      jobs.markDone(job.id, JobStatus.failed, error: 'Engine not ready');
      return;
    }

    final isMove = type == JobType.move;
    final folderMethod = isMove ? 'sync/move' : 'sync/copy';
    final where = {
      'srcFs': srcRemote.fs,
      'srcRemote': srcPath,
      'dstFs': dstRemote.fs,
      'dstRemote': dstPath,
    };
    jobs.update(job.id, rcMethod: folderMethod, rcParams: where);

    // Dispatched by the jobs queue once a transfer slot is free, and again by
    // [retry]: what failed may have been the look at the source.
    jobs.enqueue(job.id, () async {
      final client = _ref.read(engineControllerProvider).client;
      if (client == null) {
        jobs.markDone(job.id, JobStatus.failed, error: 'Engine not ready');
        return;
      }
      final attempt = _attemptOf(job.id);
      // Learn whether the source is a directory.
      var isDir = false;
      try {
        final item = await RcApi(client).operations.stat(srcRemote.fs, srcPath);
        if (item?.isDir ?? false) isDir = true;
      } catch (_) {
        // If stat fails, fall back to the directory-safe sync path.
        isDir = true;
      }
      final keepsEmpty =
          isDir && (isMove || await _holdsEmptyFolders(client, dstRemote));
      // Stopped meanwhile.
      if (!jobs.isUnderWay(job.id, attempt)) return;

      final Map<String, dynamic> params;
      final String method;
      if (isDir) {
        method = folderMethod;
        params = {
          'srcFs': folderFs(srcRemote, srcPath),
          'dstFs': folderFs(dstRemote, dstPath),
          // A move needs both, or it leaves the empty folders where they were.
          if (keepsEmpty) 'createEmptySrcDirs': true,
          if (isMove) 'deleteEmptySrcDirs': true,
          // `Immutable` accepts what an earlier attempt has copied and names
          // what differs, but a move would then delete sources it did not copy.
          if (!replaces)
            '_config': {isMove ? 'IgnoreExisting' : 'Immutable': true},
          '_async': true,
        };
        jobs.onEnded(
          job.id,
          (error) => _folderEnded(
            client,
            srcRemote,
            srcPath,
            error,
            isMove: isMove,
            replaces: replaces,
            // One with files in it is there.
            mayBeMissing: keepsEmpty && (jobs.filesSent(job.id) ?? 0) == 0
                ? (dstRemote, dstPath)
                : null,
          ),
        );
      } else {
        method = isMove ? 'operations/movefile' : 'operations/copyfile';
        params = {
          ...where,
          // Not `Immutable`, which these two calls take no notice of.
          if (!replaces) '_config': const {'IgnoreExisting': true},
          '_async': true,
        };
        if (!replaces) {
          final sent = _sent;
          final crowded = jobs.runningCount > _crowd;
          jobs.onEnded(job.id, (error) async {
            if (error != null) return error;
            // The engine forgets the numbers of the oldest of 1000 jobs, and
            // says 0 then.
            final forgotten = crowded || _sent - sent > _crowd;
            final files = jobs.filesSent(job.id);
            if (jobs.wasSending(job.id) || (files ?? 0) != 0) {
              return null;
            }
            // Without a number the files have to say it.
            return !forgotten && files != null ||
                    await _notThere(client, where, isMove: isMove)
                ? 'There is a file with this name there by now. It was not '
                      'replaced. ${isMove ? 'Move' : 'Copy'} it again to choose '
                      'what to do.'
                : null;
          });
        }
      }
      await _dispatchResolved(jobs, client, job.id, method, params);
    }, many: true);
  }

  /// Dispatches so far, to know how many came after one of them.
  int _sent = 0;
  static const _crowd = 300;

  Job? _job(int id) => _ref.read(jobsControllerProvider.notifier).jobOf(id);
  int _attemptOf(int id) => _job(id)?.attempts ?? 1;
  String _groupOf(int id) => _job(id)?.statsGroup ?? 'airclone/$id';

  /// Whether [remote] says it can hold an empty folder. Object storage cannot,
  /// and some of it fails when it is asked to make one.
  Future<bool> _holdsEmptyFolders(RcloneClient client, Remote remote) async {
    try {
      final info = await RcApi(client).operations.fsInfo(remote.fs);
      final features = info['Features'];
      return features is Map && features['CanHaveEmptyDirectories'] == true;
    } catch (_) {
      return false;
    }
  }

  /// Whether the files show that a transfer the engine called a success did not
  /// happen: the source of a move is still there, or the two of a copy differ in
  /// size. False when that cannot be told.
  Future<bool> _notThere(
    RcloneClient client,
    Map<String, String> where, {
    required bool isMove,
  }) async {
    final ops = RcApi(client).operations;
    try {
      final from = await ops.stat(where['srcFs']!, where['srcRemote']!);
      if (from == null || isMove) return from != null;
      final to = await ops.stat(where['dstFs']!, where['dstRemote']!);
      return to != null &&
          from.size >= 0 &&
          to.size >= 0 &&
          from.size != to.size;
    } catch (_) {
      return false;
    }
  }

  /// Makes the folder [path] on [remote] unless it is there, and returns whether
  /// it is there now.
  Future<bool> _folderIsThere(
    RcloneClient client,
    Remote remote,
    String path,
  ) async {
    final ops = RcApi(client).operations;
    try {
      if (await ops.stat(remote.fs, path) != null) return true;
      await ops.mkdir(remote.fs, path);
      // Object storage makes nothing, and calls that a success.
      return await ops.stat(remote.fs, path) != null;
    } catch (_) {
      return false;
    }
  }

  /// The end of the transfer of a folder: removes the source of a move, and puts
  /// [error] in words. Returns what the job ends with.
  ///
  /// The engine does not make the folder itself when there is nothing in it, and
  /// calls that a success. [mayBeMissing] is where to look for it, or null when
  /// it is there for sure or cannot be. The source of a move stays without it.
  Future<String?> _folderEnded(
    RcloneClient client,
    Remote srcRemote,
    String srcPath,
    String? error, {
    required bool isMove,
    required bool replaces,
    (Remote, String)? mayBeMissing,
  }) async {
    if (error != null) {
      return error.contains('immutable file modified')
          ? 'There are other files with the same names there by now. They were '
                'not replaced. Copy the folder again to choose what to do.'
          : error;
    }
    if (mayBeMissing case (
      final remote,
      final path,
    ) when !await _folderIsThere(client, remote, path)) {
      return isMove
          ? 'The new folder could not be made. The old one was left where it is.'
          : 'The new folder could not be made.';
    }
    if (!isMove) return null;
    // Where rclone moves file by file, or into a folder that exists, it empties
    // the source folder and keeps it. This call removes only an empty one.
    try {
      await RcApi(client).operations.rmdir(srcRemote.fs, srcPath);
    } on RcloneException catch (e) {
      if (!replaces && e.message.contains('not empty')) {
        return 'Not everything was moved. What is left in the old folder may '
            'have a file with the same name in the new one, which was not '
            'replaced. Move the folder again to choose what to do.';
      }
    } catch (_) {
      // Gone already.
    }
    return null;
  }

  /// Stores the resolved [method]/[params] on the job (so it can be replayed by
  /// [retry]), fires the async RC call under the group of this attempt, and
  /// records the rclone jobid — or marks the job failed. Never throws.
  Future<void> _dispatchResolved(
    JobsController jobs,
    RcloneClient client,
    int jobId,
    String method,
    Map<String, dynamic> params,
  ) async {
    final attempt = _attemptOf(jobId);
    final call = {...params, '_group': _groupOf(jobId)};
    _sent++;
    jobs.update(jobId, rcMethod: method, rcParams: call);
    try {
      final res = await client.rpc(method, call);
      final jobid = res['jobid'];
      if (!jobs.isUnderWay(jobId, attempt)) {
        // Stopped before there was a number to stop it by.
        if (jobid is num) await RcApi(client).job.stop(jobid.toInt());
      } else if (jobid is num) {
        jobs.update(jobId, jobid: jobid.toInt());
      } else {
        jobs.markDone(
          jobId,
          JobStatus.failed,
          error: 'rclone did not return a job id',
        );
      }
    } catch (e) {
      if (jobs.isUnderWay(jobId, attempt)) {
        jobs.markDone(jobId, JobStatus.failed, error: '$e');
      }
    }
  }

  /// Re-runs a failed/canceled job in the SAME row: the job goes back to queued,
  /// keeps its id, and gets a fresh per-attempt `_group` ([Job.statsGroup]).
  /// Reusing the row is the point: a retry that works must not leave the old
  /// Failed line behind looking like it failed again. It may replace no more than
  /// the first attempt. No-op if the job has nothing to run, or is already
  /// re-running.
  Future<void> retry(int jobId) async {
    final jobs = _ref.read(jobsControllerProvider.notifier);
    final job = jobs.beginRetry(jobId);
    final method = job?.rcMethod;
    final params = job?.rcParams;
    if (job == null || method == null || params == null) return;
    final client = _ref.read(engineControllerProvider).client;
    if (client == null) {
      jobs.markDone(job.id, JobStatus.failed, error: 'Engine not ready');
      return;
    }
    jobs.enqueue(
      job.id,
      jobs.runOf(job.id) ??
          () => _dispatchResolved(jobs, client, job.id, method, params),
    );
  }

  Future<void> transferAdvanced({
    required Remote srcRemote,
    required String srcPath,
    required Remote dstRemote,
    required String dstPath,
    required TransferOptions options,
  }) => transferAdvancedRaw(
    srcFs: '${srcRemote.fs}$srcPath',
    dstFs: '${dstRemote.fs}$dstPath',
    srcLabel: '${srcRemote.name}:$srcPath',
    dstLabel: '${dstRemote.name}:$dstPath',
    options: options,
  );

  /// Advanced transfer from full `fs<path>` strings (used by saved tasks).
  /// [srcLabel]/[dstLabel] are human-readable for the job row.
  /// Returns the local job id (so a caller can watch it to terminal state —
  /// used by the bisync baseline flow). [forceResync] forces a bisync
  /// `--resync` run regardless of the saved baseline flag.
  Future<int> transferAdvancedRaw({
    required String srcFs,
    required String dstFs,
    required String srcLabel,
    required String dstLabel,
    required TransferOptions options,
    bool forceResync = false,
  }) async {
    final client = _ref.read(engineControllerProvider).client;
    final jobs = _ref.read(jobsControllerProvider.notifier);
    final jtype = switch (options.mode) {
      TransferMode.copy => JobType.copy,
      TransferMode.move => JobType.move,
      TransferMode.sync => JobType.sync,
      TransferMode.bisync => JobType.sync,
    };
    final job = jobs.add(
      type: jtype,
      source: '$srcLabel${options.dryRun ? ' (dry run)' : ''}',
      dest: dstLabel,
      status: JobStatus.queued,
    );
    if (client == null) {
      jobs.markDone(job.id, JobStatus.failed, error: 'Engine not ready');
      return job.id;
    }
    // bisync needs the one-time --resync to build its baseline listings, until
    // a successful baseline run has been recorded for this pair.
    final resync =
        forceResync ||
        (options.mode == TransferMode.bisync && !options.baselineEstablished);
    final call = buildRcCall(options, srcFs, dstFs, resync: resync);
    jobs.update(job.id, rcMethod: call.method, rcParams: call.params);
    jobs.enqueue(job.id, () async {
      final client = _ref.read(engineControllerProvider).client;
      if (client == null) {
        jobs.markDone(job.id, JobStatus.failed, error: 'Engine not ready');
        return;
      }
      await _dispatchResolved(jobs, client, job.id, call.method, call.params);
    });
    return job.id;
  }

  /// The names that waiting and running transfers are going to write in
  /// [folder] (see [placeOf]), which a listing of it may not show yet.
  ///
  /// A transfer of a whole folder writes the names its source has, so that is
  /// listed when [folder] is in one. Throws when it cannot be read.
  Future<Set<String>> namesOnTheWay(
    List<String> folder,
    Future<bool> Function() ignoresCase,
  ) async {
    final names = <String>{};
    // No job yet: asking would only start the poller.
    if (!_ref.exists(jobsControllerProvider)) return names;
    // A copy: jobs can be added while this waits.
    for (final job in [..._ref.read(jobsControllerProvider)]) {
      final p = job.rcParams;
      if (!job.isActive || p == null) continue;
      final config = p['_config'];
      if (p['dryRun'] == true || (config is Map && config['DryRun'] == true)) {
        continue;
      }
      for (final (srcFs, srcRemote, dstFs, dstRemote) in [
        (p['srcFs'], p['srcRemote'], p['dstFs'], p['dstRemote']),
        // A two-way sync writes on both sides.
        (p['path1'], null, p['path2'], null),
        (p['path2'], null, p['path1'], null),
      ]) {
        if (srcFs is! String || dstFs is! String) continue;
        final target = placeOf(dstFs, dstRemote is String ? dstRemote : '');
        if (target.length > folder.length) {
          if (await isWithin(target, folder, ignoresCase)) {
            names.add(target[folder.length]);
          }
        } else if (!(job.rcMethod ?? '').startsWith('operations/') &&
            await isWithin(folder, target, ignoresCase)) {
          final inside = [
            if (srcRemote is String && srcRemote.isNotEmpty) srcRemote,
            ...folder.skip(target.length),
          ];
          names.addAll(await _namesIn(srcFs, inside.join('/')));
        }
      }
    }
    return names;
  }

  /// The names in a source folder; none when there is no such folder.
  Future<Iterable<String>> _namesIn(String fs, String path) async {
    const method = 'operations/list';
    final client = _ref.read(engineControllerProvider).client;
    if (client == null) throw RcloneException(method, 'Engine not ready');
    try {
      final there = await RcApi(
        client,
      ).operations.listOrNull(fs, path, opt: Remote.namesOpt);
      if (there == null) throw RcloneException(method, 'No listing');
      return there.map((f) => f.name);
    } on RcloneException catch (e) {
      if (e.message.contains('directory not found') ||
          e.message.contains('is a file not a directory')) {
        return const [];
      }
      rethrow;
    }
  }
}

final transferServiceProvider = Provider<TransferService>(
  (ref) => TransferService(ref),
);

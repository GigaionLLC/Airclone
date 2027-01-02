import 'dart:async';
import 'dart:io'
    show
        Directory,
        File,
        FileSystemEntity,
        FileSystemEntityType,
        FileSystemException;
import 'dart:math' show max;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../rclone/models/job.dart';
import '../rclone/models/remote.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'bucket_folders.dart';
import 'diagnostics.dart';
import 'disk_identity.dart';
import 'engine_flags.dart';
import 'disk_links.dart';
import 'engine_controller.dart';
import 'file_undo.dart';
import 'follows_links.dart';
import 'file_ops.dart';
import 'file_times.dart';
import 'host_platform.dart';
import 'in_browser.dart';
import 'jobs_controller.dart';
import 'old_engine_guard.dart';
import 'leftovers.dart';
import 'name_conflict.dart';
import 'old_copies.dart';
import 'replacement_check.dart';
import 's3_pager.dart';
import 'same_place.dart';
import 'server_links.dart';
import 'set_aside.dart';
import 'task_runner.dart' show kNeedsFirstSyncAgain;
import 'transfer_options.dart';

/// Thrown by a `mayStart` check when a transfer must not start, with what the
/// job says about why.
class MayNotStart implements Exception {
  const MayNotStart(this.reason);

  final String reason;
}

/// Builds async rclone transfers and registers them as [Job]s so the Jobs panel
/// can track progress.
///
/// Every transfer runs with `_async: true` and a unique `_group` of the form
/// `airclone/<jobId>` so the poller in [JobsController] can scope `core/stats`
/// to exactly this transfer. The rclone `{jobid}` from the kick-off response is
/// stored back on the job.
class TransferService {
  /// A move that replaces sets the old file aside until the new one is there. A
  /// closed tab or a lost engine would leave it there with no list of it in a
  /// browser, so a browser does not do such a move.
  static const _browserKeepsNothing =
      'Nothing was moved: the Web UI cannot replace files in a move. Copy them, '
      'then delete the originals, or use Airclone on the computer.';

  TransferService(this._ref);

  final Ref _ref;

  static String _folderOf(String path) {
    final at = path.lastIndexOf('/');
    return at < 0 ? '' : path.substring(0, at);
  }

  Future<String?> undoMove(
    UndoItem item, {
    required bool Function() valid,
    FileUndoChecks? checks,
  }) async {
    final client = _ref.read(engineControllerProvider).client;
    if (client == null || !valid()) return 'The location or engine changed.';
    final result = Completer<Job>();
    await transfer(
      srcRemote: item.arrived.remote,
      srcPath: item.arrived.path,
      dstRemote: item.old.remote,
      dstPath: item.old.path,
      type: JobType.move,
      sourcePartial: item.arrivedPartial,
      destinationPartial: item.oldPartial,
      restore: item,
      validRestore: valid,
      undoChecks: checks,
      finished: result.complete,
    );
    final job = await result.future;
    if (job.status == JobStatus.success) return null;
    if (!valid()) return 'The location or engine changed.';
    if (job.status == JobStatus.canceled) {
      final folders = <(String, String)>{
        if (item.arrivedPartial)
          (item.arrived.remote.fs, _folderOf(item.arrived.path)),
        if (item.oldPartial) (item.old.remote.fs, _folderOf(item.old.path)),
      };
      final fresh =
          checks?.fresh() ??
          FileUndoChecks(
            client,
            engineFlags: _ref.read(engineFlagsProvider),
            partial: (place) =>
                folders.contains((place.remote.fs, _folderOf(place.path))),
          );
      final where = await fresh.result(item, rename: false);
      return where == null ? null : 'Stopped. $where';
    }
    return job.error ?? 'The item could not be put back.';
  }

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
  ///
  /// A move within one remote keeps what it replaces until the new one is there
  /// (see [SetAside]).
  ///
  /// The engine takes two files of one size and time for the same file, and of
  /// one size alone where a remote has no times. It would then copy nothing, and
  /// a move would still delete the new one. Where that matters it is told to
  /// send the file whatever it looks like.
  ///
  /// A link that is copied by itself arrives as what it leads to (see
  /// [_linkedAt]). A move takes the link and leaves the rest where it is.
  ///
  /// The source and the target can be one thing under two names (see
  /// [SamePlace]), and another transfer can be busy with the target (see
  /// [_turnComes]).
  ///
  /// [mayStart] is asked when its turn comes, for a transfer that somebody else
  /// than the user has asked for. A [retry] is by the user.
  ///
  /// Returns the job as soon as it is in the list.
  Future<int> transfer({
    required Remote srcRemote,
    required String srcPath,
    required Remote dstRemote,
    required String dstPath,
    required JobType type,
    bool replaces = false,
    bool sourcePartial = false,
    bool destinationPartial = false,
    void Function(UndoItem?)? onArrival,
    UndoItem? restore,
    bool Function()? validRestore,
    FileUndoChecks? undoChecks,
    void Function(Job)? finished,
    ReplacementCheck? approval,
    Future<bool> Function()? mayStart,
  }) async {
    final jobs = _ref.read(jobsControllerProvider.notifier);

    final job = jobs.add(
      type: type,
      source: '${srcRemote.name}:$srcPath',
      dest: '${dstRemote.name}:$dstPath',
      status: JobStatus.queued,
    );

    UndoItem? arrival;
    if (onArrival != null || finished != null) {
      jobs.whenTerminal(job.id, (terminal) {
        onArrival?.call(arrival);
        finished?.call(terminal);
      });
    }

    if (_ref.read(engineControllerProvider).client == null) {
      jobs.markDone(job.id, JobStatus.failed, error: 'Engine not ready');
      return job.id;
    }

    final isMove = type == JobType.move;
    final folderMethod = isMove ? 'sync/move' : 'sync/copy';
    var where = {
      'srcFs': srcRemote.fs,
      'srcRemote': srcPath,
      'dstFs': dstRemote.fs,
      'dstRemote': dstPath,
    };
    jobs.update(job.id, rcMethod: folderMethod, rcParams: where);
    var from = (fs: srcRemote.fs, path: srcPath);
    final to = (fs: dstRemote.fs, path: dstPath);

    final tag = SetAside.tagFor(job.id);
    // Dispatched by the jobs queue once a transfer slot is free, and again by
    // [retry]: what failed may have been the look at the source.
    jobs.enqueue(job.id, () async {
      final client = _ref.read(engineControllerProvider).client;
      if (client == null) {
        jobs.markDone(job.id, JobStatus.failed, error: 'Engine not ready');
        return;
      }
      final attempt = _attemptOf(job.id);
      final write = _begins(job.id, attempt, [(from: from, to: to)]);
      // Learn whether the source is a directory. A partial S3 source only
      // stats as a file (filesOnly), never listing its big parent.
      var isDir = restore?.record.isDir ?? false;
      RcloneFile? item;
      if (restore != null) {
        if (!isDir) {
          try {
            final res = await RcApi(client).operations.send('operations/stat', {
              'fs': srcRemote.fs,
              'remote': srcPath,
              'opt': {'filesOnly': true},
            });
            final raw = res['item'];
            if (raw is Map) {
              item = RcloneFile.fromJson(raw.cast<String, dynamic>());
            }
          } catch (_) {}
        }
      } else if (sourcePartial) {
        try {
          final res = await RcApi(client).operations.send('operations/stat', {
            'fs': srcRemote.fs,
            'remote': srcPath,
            'opt': {'filesOnly': true},
          });
          final raw = res['item'];
          if (raw is Map) {
            item = RcloneFile.fromJson(raw.cast<String, dynamic>());
          }
          isDir = item == null;
        } catch (_) {
          isDir = true;
        }
      } else {
        try {
          item = await RcApi(client).operations.stat(srcRemote.fs, srcPath);
          if (item?.isDir ?? false) isDir = true;
        } catch (_) {
          // If stat fails, fall back to the directory-safe sync path.
          isDir = true;
        }
      }
      final link = isMove || isDir
          ? null
          : await _linkedAt(client, srcRemote, srcPath, item);
      if (link != null) {
        isDir = link.isDir;
        // The engine does not follow a link to a file by itself.
        if (!isDir) {
          from = (fs: srcRemote.listFs, path: srcPath);
          where = {...where, 'srcFs': srcRemote.listFs};
        }
      }
      write.isFolder = isDir;
      if (!await _turnComes(client, write)) return;
      if (!await _mayStart(mayStart, job.id, attempt)) return;
      final hugeFolders = <(String, String)>{
        if (sourcePartial) (srcRemote.fs, _folderOf(srcPath)),
        if (destinationPartial) (dstRemote.fs, _folderOf(dstPath)),
      };
      bool isHuge(String fs, String folder) =>
          hugeFolders.contains((fs, folder));
      final one = link == null
          ? await _isItself(
              client,
              from,
              to,
              isDir: isDir,
              replaces: replaces,
              isHuge: hugeFolders.isEmpty ? null : isHuge,
            )
          : await _leadsTo(client, from, to, isDir: isDir, replaces: replaces);
      if (one != null) {
        jobs.markDone(job.id, JobStatus.failed, error: one);
        return;
      }
      // Leaves links alone in a move that is to be one rename.
      ServerLinks? unlinked;
      if (isDir && isMove) {
        if (restore == null) await _lookAgain(client, srcRemote.fs, to);
        final link = await _linkInTheWay(
          client,
          jobs,
          (id: job.id, attempt: attempt),
          TransferMode.move,
          from,
          to,
          onRename: (links) => unlinked = links,
        );
        if (!jobs.isUnderWay(job.id, attempt)) return;
        if (link != null) {
          jobs.markDone(job.id, JobStatus.failed, error: link);
          return;
        }
      }
      final folders = BucketFolders(client);
      Future<S3NameTaken> Function(String folder, String name)?
      destinationNameTaken() => destinationPartial
          ? (folder, name) => s3NameTaken(
              client: client,
              remote: dstRemote,
              folder: folder,
              name: name,
              engineFlags: _ref.read(engineFlagsProvider),
            )
          : null;
      final keepsEmpty =
          isDir && (isMove || await folders.holdsEmpty(dstRemote.fs));
      // Object storage gets the files alone. Read before: a move removes the empty
      // folders as it goes.
      List<String>? inside;
      if (isDir && await folders.needsKeeper(to)) {
        inside = [''];
        try {
          inside.addAll(await folders.foldersIn(from));
        } catch (_) {
          // The transfer will say what is wrong with it.
        }
      }
      final links = _diskLinks(client);
      // The engine has no word for a link that is to be moved.
      final linked = isMove && !isDir && item == null
          ? await links.isAt(from)
                ? await links.moving(from, to)
                : null
          : null;
      final inTheWay = !isDir && await links.isAt(to);
      if (inTheWay && !replaces) {
        jobs.markDone(job.id, JobStatus.failed, error: _thereByNow(isMove));
        return;
      }
      if (linked != null) {
        if (await links.onlyCase(from, to) case final why?) {
          jobs.markDone(job.id, JobStatus.failed, error: why);
          return;
        }
      }
      final keepsOld =
          replaces &&
          isMove &&
          (linked != null ||
              await _movesByItself(client, srcRemote, dstRemote));
      // Before anything is touched: see [_browserKeepsNothing].
      if (keepsOld && _ref.read(inBrowserProvider)) {
        jobs.markDone(job.id, JobStatus.failed, error: _browserKeepsNothing);
        return;
      }
      // The engine sets only a file aside, and only for another file.
      if (approval != null && !await approval.stillApproved(client)) {
        jobs.markDone(job.id, JobStatus.failed, error: replacementChanged);
        return;
      }
      final asideFirst = keepsOld && (linked != null || inTheWay);
      _Replacing? old;
      if (keepsOld) {
        old = isDir
            ? _ReplacingFolder(
                _ref.read(fileOpsProvider),
                dstRemote,
                dstPath,
                SetAside.folderFor(dstPath, tag),
              )
            : _ReplacingFile(
                client,
                SetAside(client, dstRemote.fs, dstPath, tag),
                srcRemote.fs,
                srcPath,
                asLink: linked != null,
              );
        // Of an attempt that was cut off. Another one could go over it.
        if (attempt > 1 && !await _tidied(job.id, old)) return;
        jobs.sayWhenCut(job.id, _cut(old));
        await old.begin(_ref.read(leftoverStoreProvider), tag);
        if (asideFirst && old is _ReplacingFile) {
          try {
            await old.take();
          } catch (e) {
            final left = await old.putBack();
            final why = e is RcloneException ? e.message : '$e';
            jobs.markDone(
              job.id,
              JobStatus.failed,
              error: left == null ? why : '$why${Job.note}$left',
            );
            return;
          }
        }
      }
      // Where nothing is kept, a failed upload may have taken the old file along.
      final mayLose = replaces && old == null;
      final sendsAll =
          replaces &&
          (isMove ||
              !isDir ||
              !await _hasTimes(client, [srcRemote, dstRemote]));
      final before = mayLose && !isDir ? await _look(client, to) : null;
      // Stopped meanwhile.
      if (!jobs.isUnderWay(job.id, attempt)) {
        if (asideFirst) await old?.putBack();
        return;
      }

      final UndoPlace source = (remote: srcRemote, path: srcPath);
      final UndoPlace target = (remote: dstRemote, path: dstPath);
      final partialFolders = <(String, String)>{
        if (sourcePartial) (srcRemote.fs, _folderOf(srcPath)),
        if (destinationPartial) (dstRemote.fs, _folderOf(dstPath)),
      };
      final checks =
          undoChecks ??
          FileUndoChecks(
            client,
            links: links,
            engineFlags: _ref.read(engineFlagsProvider),
            partial: (place) => partialFolders.contains((
              place.remote.fs,
              _folderOf(place.path),
            )),
          );
      // A move that replaces nothing has proof of its arrival in its success, so
      // nothing is listed here. Only a folder that is already there has to be
      // known: the move would go into it.
      var records = restore == null && onArrival != null && isMove && !replaces;
      var wasLink = false;
      if (records) {
        try {
          wasLink = await checks.isLink(source);
          if (isDir && await checks.current(target) != null) records = false;
        } catch (_) {
          // The move can still go ahead. There is no proof for undo in this case.
          records = false;
        }
      }

      void onEnded(Future<String?> Function(String? error) settle) {
        jobs.onEnded(job.id, (error) async {
          final why = await settle(error);
          if (restore != null) {
            if (why == null) return null;
            final where = await checks.result(restore, rename: false);
            return where == null ? null : [why, where].join(' ');
          }
          if (why == null && records) {
            arrival = await checks.arrival(
              source,
              target,
              isDir: isDir,
              size: item?.size,
              link: wasLink,
              oldPartial: sourcePartial,
              arrivedPartial: destinationPartial,
            );
          }
          return why;
        });
      }

      final Map<String, dynamic> params;
      final String method;
      final config = {
        // `Immutable` accepts what an earlier attempt has copied and names what
        // differs, but a move would then delete sources it did not copy, and
        // the calls for one file take no notice of it.
        if (!replaces) isDir && !isMove ? 'Immutable' : 'IgnoreExisting': true,
        if (sendsAll) 'IgnoreTimes': true,
        if (isDir && isMove) ...oneByOne(srcRemote.fs, dstRemote.fs),
        ...?old?.config,
      };
      if (isDir) {
        method = folderMethod;
        params = {
          'srcFs': await _unfollowed(unlinked, folderFs(srcRemote, srcPath)),
          'dstFs': await _unfollowed(unlinked, folderFs(dstRemote, dstPath)),
          // A move needs both, or it leaves the empty folders where they were.
          if (keepsEmpty) 'createEmptySrcDirs': true,
          if (isMove) 'deleteEmptySrcDirs': true,
          if (config.isNotEmpty) '_config': config,
          '_async': true,
        };
        onEnded(
          (error) => _settled(old, error, () async {
            final said = await _folderEnded(
              client,
              job.id,
              srcRemote,
              srcPath,
              error,
              isMove: isMove,
              replaces: replaces,
              arrives: inside == null ? null : (to, inside),
              // One with files in it is there.
              mayBeMissing: keepsEmpty && (jobs.filesSent(job.id) ?? 0) == 0
                  ? (dstRemote, dstPath)
                  : null,
              destinationPartial: destinationPartial,
              nameTaken: destinationNameTaken(),
            );
            if (error != null) {
              return mayLose
                  ? _orAllGone(client, job.id, from, to, said!)
                  : said;
            }
            // Of a move, others are left as well when nothing is replaced.
            final ends = isMove && !replaces
                ? said
                : await _alikeInSource(client, job.id, from, to) ?? said;
            if (ends == null && !isMove) await _sayLinks(client, job.id, from);
            return ends;
          }),
        );
      } else {
        method = isMove ? 'operations/movefile' : 'operations/copyfile';
        params = {
          ...linked ?? where,
          '_config': {...config, if (linked != null) ...DiskLinks.renameOnly},
          '_async': true,
        };
        Future<String?> reason(String? error) async => error == null || !isMove
            ? error
            : await _orLink(client, srcRemote, srcPath, error);
        if (replaces) {
          onEnded(
            (error) async => old != null
                ? _settled(
                    old,
                    error,
                    () async => _orBoth(client, job.id, await reason(error)),
                  )
                : _orGone(client, job.id, from, to, await reason(error)),
          );
        }
        if (!replaces) {
          final sent = _sent;
          final crowded = jobs.runningCount > _crowd;
          onEnded((error) async {
            if (error != null) {
              return _orBoth(client, job.id, await reason(error));
            }
            // The engine forgets the numbers of the oldest of 1000 jobs, and
            // says 0 then.
            final forgotten = crowded || _sent - sent > _crowd;
            final files = jobs.filesSent(job.id);
            if (jobs.wasSending(job.id) || (files ?? 0) != 0) {
              return null;
            }
            // Without a number the files have to say it.
            return !forgotten && files != null ||
                    await _notThere(
                      client,
                      linked ?? where,
                      isMove: isMove,
                      sourcePartial: sourcePartial,
                    )
                ? _thereByNow(isMove)
                : null;
          });
        }
      }
      if (!asideFirst && approval != null) {
        final approved = await approval.stillApproved(client);
        if (!jobs.isUnderWay(job.id, attempt) || !approved) {
          await old?.putBack();
          if (!approved) {
            jobs.markDone(job.id, JobStatus.failed, error: replacementChanged);
          }
          return;
        }
      }
      if (restore != null) {
        final why = validRestore?.call() != true
            ? 'The location or engine changed.'
            : await checks.canRestore(restore);
        if (!jobs.isUnderWay(job.id, attempt)) return;
        if (why != null || validRestore?.call() != true) {
          jobs.markDone(
            job.id,
            JobStatus.failed,
            error: why ?? 'The location or engine changed.',
          );
          return;
        }
      }
      if (!jobs.isUnderWay(job.id, attempt)) return;
      final sending = _dispatchResolved(jobs, client, job.id, method, params);
      jobs.registerCancel(
        job.id,
        () => restore != null
            ? _stopUndo(jobs, client, job.id, attempt, sending)
            : old != null
            ? _stopReplacing(jobs, client, job.id, sending, old)
            : _stopAndLook(jobs, client, write, sending, () async {
                if (!replaces) {
                  return _withoutPart(client, job.id, from, to, isDir: isDir);
                }
                if (isDir) return _orAllGone(client, job.id, from, to, '');
                final part = before == null
                    ? null
                    : await _withoutPart(
                        client,
                        job.id,
                        from,
                        to,
                        isDir: false,
                        before: before.file,
                      );
                return part ?? await _orGone(client, job.id, from, to, '');
              }),
      );
      await sending;
    }, many: true);
    return job.id;
  }

  Future<void> _stopUndo(
    JobsController jobs,
    RcloneClient client,
    int id,
    int attempt,
    Future<int?> sending,
  ) async {
    final halt = await _halt(client, sending);
    if (!jobs.isUnderWay(id, attempt)) return;
    if (halt == _Halt.done) return jobs.wasDone(id, attempt);
    jobs.markDone(id, JobStatus.canceled);
  }

  /// Ends job [id] when it may not begin.
  Future<bool> _mayStart(
    Future<bool> Function()? asked,
    int id,
    int attempt,
  ) async {
    if (asked == null || attempt > 1) return true;
    String? reason;
    try {
      if (await asked()) return true;
    } on MayNotStart catch (e) {
      reason = e.reason;
    }
    _ref
        .read(jobsControllerProvider.notifier)
        .markDone(
          id,
          JobStatus.failed,
          error:
              reason ??
              'While this was waiting, something changed: what assistants or '
                  'commands may do, or a file or folder. Nothing was done.',
        );
    return false;
  }

  static String _thereByNow(bool isMove) =>
      'There is a file with this name there by now. It was not replaced. '
      '${isMove ? 'Move' : 'Copy'} it again to choose what to do.';

  static String _cut(_Replacing old) =>
      'If an old file is missing in the destination, it is in "${old.aside}". '
      'Retry puts it back first.';

  /// Puts back what an earlier attempt that was cut off has set aside. Ends job
  /// [jobId] and returns false when that does not work.
  Future<bool> _tidied(int jobId, _Replacing old) async {
    final left = await old.putBack();
    if (left == null) return true;
    _ref
        .read(jobsControllerProvider.notifier)
        .markDone(jobId, JobStatus.failed, error: left);
    return false;
  }

  SamePlace? _known;
  SamePlace _places(
    RcloneClient client, {
    bool Function(String fs, String folder)? isHuge,
  }) {
    if (isHuge != null) {
      return SamePlace(
        client,
        identity: _ref.read(diskIdentityProvider),
        isHuge: isHuge,
      );
    }
    final known = _known;
    return known != null && identical(known.client, client)
        ? known
        : _known = SamePlace(client, identity: _ref.read(diskIdentityProvider));
  }

  DiskLinks _diskLinks(RcloneClient client) => DiskLinks(
    client,
    places: _places(client),
    isLink: _ref.read(linkCheckProvider),
  );

  /// What [path] on [disk] leads to, when it is a link. Null when it is none, or
  /// one that leads nowhere or around in a circle: the engine refuses those.
  /// [itself] is what the engine calls it.
  ///
  /// The engine says of a link to a folder that it is a file, and of one that
  /// OneDrive makes that there is nothing. A listing shows both as what they lead
  /// to.
  Future<RcloneFile?> _linkedAt(
    RcloneClient client,
    Remote disk,
    String path,
    RcloneFile? itself,
  ) async {
    if (!disk.isDisk) return null;
    try {
      final shown = await RcApi(client).operations.stat(disk.listFs, path);
      if (shown == null || shown.isDir) return shown;
      return itself != null && _isAlike(itself, shown) ? null : shown;
    } catch (_) {
      return null; // The transfer will say what is wrong with it.
    }
  }

  /// What to say when the move of [path] on [disk] ended with [error]: the engine
  /// has no word for a link, and says that a file is changing or is not there.
  Future<String> _orLink(
    RcloneClient client,
    Remote disk,
    String path,
    String error,
  ) async {
    final shown = await _linkedAt(client, disk, path, null);
    if (!(shown?.isDir ?? false) &&
        !await _diskLinks(client).isAt((fs: disk.fs, path: path))) {
      return error;
    }
    final what = [
      shown?.isDir ?? false
          ? 'This is a link, or a folder that OneDrive looks after, '
          : 'This is a link, ',
      'and it was left where it is. A link can only be moved within one disk',
      HostPlatform.isWeb ? ', and not from the Web UI.' : '.',
      if (shown != null) ' Copy it instead: you get what it leads to.',
    ].join();
    return error.contains('source file is being updated') ||
            DiskLinks.isOtherDisk(error) ||
            error.contains('object not found')
        ? what
        : '$error${Job.note}$what';
  }

  /// Why what the link [from] leads to cannot be copied to [to], or null when it
  /// can.
  ///
  /// The engine copies a folder into itself without end, and the name of a link
  /// does not tell where it leads. So on a disk this has to be known.
  Future<String?> _leadsTo(
    RcloneClient client,
    Place from,
    Place to, {
    required bool isDir,
    required bool replaces,
  }) async {
    final places = _places(client);
    final realPath = _ref.read(realPathProvider);
    final (source, target) = (
      await places.diskPath(from),
      await places.diskPath(to),
    );
    final mine = source.path == null ? null : await realPath(source.path!);
    if (target.onDisk) {
      final its = target.path == null ? null : await realPath(target.path!);
      if (mine != null && its != null) {
        final (a, b) = (placeOf(mine), placeOf(its));
        final ops = _ref.read(fileOpsProvider);
        final there = Remote(name: '', type: '', fs: to.fs);
        if (await isWithin(b, a, () => ops.ignoresCase(there))) {
          return a.length < b.length
              ? 'The destination is inside the folder that the link leads to. '
                    'Nothing was copied.'
              : 'The link leads to the same ${isDir ? 'folder' : 'file'} as the '
                    'destination. Nothing was copied.';
        }
      } else if (isDir) {
        return 'This is a link, and Airclone cannot tell whether the '
            'destination is inside the folder that it leads to. Nothing was '
            'copied. Copy that folder itself instead.';
      } else if (replaces) {
        return 'This is a link, and Airclone cannot tell whether it leads to '
            'the file that is to be replaced. Nothing was copied. Copy that '
            'file itself instead.';
      }
    }
    // Another remote can have it under its own name and under that of the link.
    final (:folder, :name) = splitPlace(mine ?? '');
    for (final place in [
      if (mine != null)
        isDir
            ? (fs: mine.endsWith('/') ? mine : '$mine/', path: '')
            : (fs: folder, path: name),
      from,
    ]) {
      final one = await _isItself(
        client,
        place,
        to,
        isDir: isDir,
        replaces: replaces,
        byName: mine != null && place == from,
      );
      if (one != null) return one;
    }
    return null;
  }

  /// Why [from] cannot go to [to]: they are one thing under two names, or the
  /// target is in the folder itself. Null when it can.
  ///
  /// This is asked even when there seems to be nothing to replace, and of a copy
  /// too: a server may not show yet what is there, and the engine then empties the
  /// very file it is reading.
  Future<String?> _isItself(
    RcloneClient client,
    Place from,
    Place to, {
    required bool isDir,
    required bool replaces,
    bool filtered = false,
    bool byName = true,
    bool Function(String fs, String folder)? isHuge,
  }) async {
    final places = _places(client, isHuge: isHuge);
    try {
      if (isDir
          ? await places.isOneFolder(from, to, trusts: false)
          : await places.isOneFile(
              from,
              to,
              compare: replaces,
              trusts: false,
            )) {
        return 'The source and the destination are the same '
            '${isDir ? 'folder' : 'file'} under two names. Nothing was changed.';
      }
      return isDir &&
              !filtered &&
              await places.isInside(to, from, byName: byName)
          ? 'The destination is inside the folder itself, under another name. '
                'Nothing was changed.'
          : null;
    } on SamePlaceUnknown catch (e) {
      return e.message;
    }
  }

  /// Why a transfer that deletes cannot go on, or null when it can: a link to a
  /// folder on a server is in a place where it deletes. The engine goes into it
  /// and would empty the folder that it leads to, which may hold much more than
  /// what is meant.
  ///
  /// A move that is one rename on the server takes the links along as they are.
  ///
  /// Within a remote on a disk it is one too, except from one drive to another:
  /// there the engine moves file by file, and does not say so before. So
  /// [onRename] gets what both sides are to be called with (see [_unfollowed]).
  ///
  /// This can take long in a big tree. The [job] says so meanwhile, and Stop ends
  /// it.
  Future<String?> _linkInTheWay(
    RcloneClient client,
    JobsController jobs,
    ({int id, int attempt}) job,
    TransferMode mode,
    Place from,
    Place to, {
    Object? filter,
    required void Function(ServerLinks) onRename,
  }) async {
    if (mode == TransferMode.copy) return null;
    final servers = ServerLinks(client);
    bool stopped() => !jobs.isUnderWay(job.id, job.attempt);
    final shown = Stopwatch()..start();
    Future<String?> linkIn(ServerLinks links, Place at) => links.linkIn(
      at,
      filter: filter,
      stopped: stopped,
      looked: (folders) {
        if (shown.elapsedMilliseconds < 500 || stopped()) return;
        shown.reset();
        jobs.update(job.id, looked: folders);
      },
    );
    try {
      if (mode == TransferMode.move) {
        final configured = await servers.following.without(from.fs) != from.fs;
        final follows = followsLinks(_ref);
        for (final (links, where) in [
          (servers, ' on the server'),
          (servers.following, ''),
          if (!configured && follows != false) (servers.anyDisk, ''),
        ]) {
          if (await links.without(from.fs) == from.fs) continue;
          final onServer = links == servers;
          Future<bool> isOneRename() async =>
              filter == null &&
              await _isOneRename(client, links, from, to, onServer: onServer);
          // On a disk that takes a link itself along too.
          if (!onServer && await isOneRename()) {
            if (links != servers.anyDisk ||
                await links.unfollowsTogether(from.fs, to.fs)) {
              onRename(links);
              continue;
            }
          }
          if (await links.isLink(from)) {
            return 'This is a link to another folder$where, and moving it '
                'would empty that folder. Nothing was moved. Copy it, and then '
                'delete the link.';
          }
          if (onServer && await isOneRename()) continue;
          final link = await linkIn(links, from);
          if (link == null) continue;
          return '"$link" is a link to another folder$where, and moving '
              'would empty that folder. Nothing was moved. Copy the folder, and '
              'then delete the old one.';
        }
        return null;
      }
      for (final at in [to, if (mode == TransferMode.bisync) from]) {
        final link = await linkIn(servers, at);
        if (link == null) continue;
        final rule = link.replaceAllMapped(
          RegExp(r'[*?\[\]{}\\]'),
          (m) => '\\${m[0]}',
        );
        return '"$link" is a link to another folder on the server, and this '
            'could delete files in that folder. Nothing was changed. The filter '
            '"- /$rule/**" leaves it out.';
      }
      return null;
    } on RcloneException catch (e) {
      return e.message;
    } finally {
      if (!stopped()) jobs.update(job.id, looked: 0);
    }
  }

  /// [fs] without following links there, when there are [links] to see to.
  Future<String> _unfollowed(ServerLinks? links, String fs) async =>
      await links?.without(fs) ?? fs;

  /// Whether the engine moves the folder [from] to [to] by one rename on an SFTP
  /// server, or on a disk. False when that is not certain.
  Future<bool> _isOneRename(
    RcloneClient client,
    ServerLinks links,
    Place from,
    Place to, {
    required bool onServer,
  }) async {
    try {
      final info = await RcApi(client).operations.fsInfo(from.fs);
      final features = info['Features'];
      return (onServer
              ? '${info['String']}'.startsWith('sftp://')
              : features is Map && features['DirMove'] == true) &&
          await _isOneRemote(client, _whole(from.fs), _whole(to.fs)) &&
          !await links.isFiltered() &&
          await _namesAt(client, to) == null;
    } catch (_) {
      return false;
    }
  }

  /// The transfers at work or waiting for another one, in the order in which
  /// they began.
  final _writes = <_Write>[];

  _Write _begins(int jobId, int attempt, List<_Leg> legs) {
    _writes.removeWhere((w) => !_isBusy(w));
    final write = _Write(jobId, attempt, legs);
    _writes.add(write);
    return write;
  }

  /// Does [work] in the folder or file [at]. Transfers to the same place that
  /// begin meanwhile wait until it is done.
  Future<T> whileOthersWait<T>(Place at, Future<T> Function() work) async {
    final write = _Write(-1, 0, [(from: at, to: at)])..isHeld = true;
    _writes.add(write);
    try {
      return await work();
    } finally {
      write.isHeld = false;
      _writes.remove(write);
    }
  }

  bool _isBusy(_Write w) {
    if (w.jobId < 0) return w.isHeld;
    if (w.tidies) return true;
    try {
      final jobs = _ref.read(jobsControllerProvider.notifier);
      return jobs.isUnderWay(w.jobId, w.attempt);
    } catch (_) {
      return false; // The window was closed while something waited.
    }
  }

  /// Waits until no transfer that began before [mine] writes to the same place.
  /// Two at once would mix up or lose what they write. False when it was stopped
  /// meanwhile.
  ///
  /// What the user has said about replacing holds for what is there afterwards:
  /// without Replace the first one stays, and the second says so.
  Future<bool> _turnComes(RcloneClient client, _Write mine) async {
    for (final other in _writes.takeWhile((w) => w != mine).toList()) {
      if (!_isBusy(other) || !await _meet(client, other, mine)) continue;
      while (_isBusy(other) && _isBusy(mine)) {
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
    }
    return _isBusy(mine);
  }

  Future<bool> _meet(RcloneClient client, _Write a, _Write b) async {
    for (final one in a.legs) {
      for (final other in b.legs) {
        if (await _meetAt(client, a, one, b, other)) return true;
      }
    }
    return false;
  }

  Future<bool> _meetAt(
    RcloneClient client,
    _Write a,
    _Leg one,
    _Write b,
    _Leg other,
  ) async {
    final (x, y) = (one.place, other.place);
    Future<bool> ignoresCase() => _ref
        .read(fileOpsProvider)
        .ignoresCase(Remote(name: '', type: '', fs: other.to.fs));
    // A folder writes only the names that its source has.
    Future<bool> has(Place from, Iterable<String> inside) async {
      final path = [if (from.path.isNotEmpty) from.path, ...inside].join('/');
      try {
        return await RcApi(client).operations.stat(from.fs, path) != null;
      } catch (_) {
        return true;
      }
    }

    if (await isWithin(y, x, ignoresCase)) {
      final inside = y.skip(x.length);
      return inside.isEmpty || a.isFolder && await has(one.from, inside);
    }
    if (await isWithin(x, y, ignoresCase)) {
      return b.isFolder && await has(other.from, x.skip(y.length));
    }
    // The same name in two folders, which may be one.
    if (x.length < 2 || y.length < 2) return false;
    return x.last.toLowerCase() == y.last.toLowerCase() &&
        await _places(
          client,
        ).areOne(splitOff(one.to).folder, splitOff(other.to).folder);
  }

  /// Whether the engine asks [to] itself to move things there from [from], and
  /// so deletes what is in the way first.
  Future<bool> _movesByItself(
    RcloneClient client,
    Remote from,
    Remote to,
  ) async {
    // Two disks are one remote to the engine.
    final same =
        from.isLocal && to.isLocal ||
        placeOf(from.fs).first == placeOf(to.fs).first ||
        await _isOneRemote(client, from, to);
    return same && await SetAside.neededOn(client, to.fs);
  }

  /// Makes a file server read the folder [to] again when it says that there is
  /// none, before a folder from [srcFs] is moved there.
  ///
  /// It may not show yet what was put there on its disk. The engine then asks it
  /// to rename the whole folder, and the server puts that over the files that are
  /// there: none of them is set aside, and Stop does not reach it. A server reads
  /// a folder that it was asked to make, so this makes it, and removes it again
  /// when it is empty. With files in it, the engine moves one file at a time.
  Future<void> _lookAgain(RcloneClient client, String srcFs, Place to) async {
    final ops = RcApi(client).operations;
    try {
      if (!await _isOneRemote(client, _whole(srcFs), _whole(to.fs)) ||
          !await _places(client).mayBeBehind(to.fs)) {
        return;
      }
      if (await _namesAt(client, to) != null) return;
      await ops.mkdir(to.fs, to.path);
      if ((await _namesAt(client, to))?.isEmpty ?? false) {
        // It refuses when there is something after all.
        await ops.rmdir(to.fs, to.path);
      }
    } catch (_) {
      // The move will not get there either.
    }
  }

  /// What is in the folder [at], or null when there is none.
  Future<List<String>?> _namesAt(RcloneClient client, Place at) async {
    try {
      final inside = await RcApi(
        client,
      ).operations.listOrNull(at.fs, at.path, opt: Remote.namesOpt);
      return inside?.map((f) => f.name).toList();
    } on RcloneException catch (e) {
      if (e.message.contains('directory not found')) return null;
      rethrow;
    }
  }

  /// Whether two remotes are one to the engine: an alias is what it leads to.
  Future<bool> _isOneRemote(RcloneClient client, Remote from, Remote to) async {
    final ops = RcApi(client).operations;
    try {
      final there = await ops.fsInfo(to.fs);
      final features = there['Features'];
      if (features is Map && features['ServerSideAcrossConfigs'] == true) {
        return true;
      }
      final name = there['Name'];
      return name != null && (await ops.fsInfo(from.fs))['Name'] == name;
    } catch (_) {
      return false;
    }
  }

  /// Whether all of [remotes] keep the time of a file. False when one does not
  /// say.
  Future<bool> _hasTimes(RcloneClient client, List<Remote> remotes) async {
    try {
      for (final r in remotes) {
        final precision = (await RcApi(
          client,
        ).operations.fsInfo(r.fs))['Precision'];
        // The engine says a hundred years when there are no times.
        if (precision is! num || precision > 1e18) return false;
      }
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Adds to [error] that the file at [to], which was to be replaced, is gone as
  /// well, and where the new one is. On some remotes the engine deletes what a
  /// failed upload has left, and with it what was there before.
  Future<String?> _orGone(
    RcloneClient client,
    int jobId,
    Place from,
    Place to,
    String? error,
  ) async {
    if (error == null) return null;
    final ops = RcApi(client).operations;
    try {
      if (await ops.stat(to.fs, to.path) == null) {
        final there = await ops.stat(from.fs, from.path) != null;
        final note = [
          'The file that was to be replaced is no longer there either.',
          if (there) 'The new one is still at ${_job(jobId)?.source}.',
        ].join(' ');
        return error.isEmpty ? note : '$error${Job.note}$note';
      }
    } catch (_) {
      // Then nobody knows.
    }
    return error;
  }

  /// The same for a transfer of many files into [to]. Which of them had an old
  /// one there is not known.
  Future<String> _orAllGone(
    RcloneClient client,
    int jobId,
    Place from,
    Place to,
    String error,
  ) async {
    final api = RcApi(client);
    final gone = <String>[];
    var kept = true;
    try {
      final sent = await api.core.transferred(group: _groupOf(jobId));
      final failed = {
        if (sent['transferred'] case final List<Object?> all)
          for (final t in all)
            if (t case {'name': final String name, 'error': final String why})
              if (why.isNotEmpty) name,
      };
      for (final name in failed) {
        final path = _in(to, name).path;
        if (await api.operations.stat(to.fs, path) != null) continue;
        gone.add(name);
        final mine = _in(from, name).path;
        kept = kept && await api.operations.stat(from.fs, mine) != null;
      }
    } catch (_) {
      kept = false; // Says what is known.
    }
    if (gone.isEmpty) return error;
    final note = [
      'The destination now has neither a new nor an old file of this name: '
          '${_some(gone)}.',
      if (kept) 'The new ones are still in ${_job(jobId)?.source}.',
    ].join(' ');
    return error.isEmpty ? note : '$error${Job.note}$note';
  }

  /// What the engine says about each file of job [jobId] that it has worked on.
  Future<List<Map<String, dynamic>>> _worked(
    RcloneClient client,
    int jobId,
  ) async {
    final sent = await RcApi(client).core.transferred(group: _groupOf(jobId));
    return [
      if (sent['transferred'] case final List<Object?> all)
        for (final t in all)
          if (t is Map) t.cast<String, dynamic>(),
    ];
  }

  /// What is at [at], or null when that cannot be told.
  Future<({RcloneFile? file})?> _look(RcloneClient client, Place at) async {
    try {
      return (file: await RcApi(client).operations.stat(at.fs, at.path));
    } catch (_) {
      return null;
    }
  }

  /// Adds to the [error] of a move that files have arrived whose originals could
  /// not be deleted. The engine tells it only file by file, and may give a
  /// reason for the whole that explains nothing.
  Future<String?> _orBoth(RcloneClient client, int jobId, String? error) async {
    if (error == null || _job(jobId)?.type != JobType.move) return error;
    try {
      final all = await _worked(client, jobId);
      final arrived = {
        for (final t in all)
          if (t case {'name': final String name, 'what': 'transferring'})
            if (t['error'] == '') name,
      };
      final kept = {
        for (final t in all)
          if (t case {
            'name': final String name,
            'what': 'deleting',
            'error': final String why,
          })
            if (why.isNotEmpty && arrived.contains(name)) name: why,
      };
      if (kept.isEmpty) return error;
      final one = kept.length == 1;
      return [
        kept.values.first,
        one
            ? '1 file is now in both places, because the original could not be '
                  'deleted.'
            : '${kept.length} files are now in both places, because the '
                  'originals could not be deleted.',
      ].join(Job.note);
    } catch (_) {
      return error;
    }
  }

  /// Removes what the stopped job [jobId] has written of a file into [to], and
  /// returns what is still there of it, or null. The engine removes it after a
  /// failure, but not when it is stopped, and some servers show it under the
  /// file's own name. [before] is the file that was to be replaced.
  Future<String?> _withoutPart(
    RcloneClient client,
    int jobId,
    Place from,
    Place to, {
    required bool isDir,
    RcloneFile? before,
  }) async {
    final jobs = _ref.read(jobsControllerProvider.notifier);
    final sent = <String, int>{};
    for (final t in await _worked(client, jobId)) {
      if (t case {
        'name': final String name,
        'bytes': final num bytes,
        'error': final String why,
      } when bytes > 0 && why.contains('context canceled')) {
        sent[name] = max(sent[name] ?? 0, bytes.toInt());
      }
    }
    final left = <String>[];
    // Others wait for this, so it has to end.
    final since = Stopwatch()..start();
    for (final MapEntry(key: name, value: bytes) in sent.entries) {
      final mine = isDir ? _in(from, name) : from;
      final there = isDir ? _in(to, name) : to;
      var seen = 0;
      // Nothing else may be deleted: it is shorter than the file, no longer than
      // what was sent of it, and does not shrink.
      Future<bool> isPart() async {
        final ops = RcApi(client).operations;
        final whole = await ops.stat(mine.fs, mine.path);
        final now = await ops.stat(there.fs, there.path);
        final part =
            whole != null &&
            now != null &&
            !now.isDir &&
            now.size >= seen &&
            now.size < whole.size &&
            now.size <= bytes &&
            (before == null || !_isAlike(now, before));
        if (part) seen = now.size;
        return part;
      }

      var wait = const Duration(seconds: 1);
      while (true) {
        var gone = false;
        try {
          gone = !await isPart();
          if (!gone) {
            await _deleteNow(client, there);
            gone = !await isPart();
          }
        } catch (_) {
          // A slow server still writes what it got before the stop, and locks
          // the file meanwhile.
        }
        if (gone) break;
        if (since.elapsed + wait > _tidiesFor) {
          left.add(name.split('/').last);
          break;
        }
        await jobs.rest(wait);
        wait *= 2;
      }
    }
    if (left.isEmpty) return null;
    return left.length == 1
        ? 'Only a part of ${left.single} arrived, and it could not be deleted. '
              'It may show up in the destination later.'
        : 'Only a part of each of these arrived, and could not be deleted: '
              '${_some(left)}. They may show up in the destination later.';
  }

  static const _tidiesFor = Duration(seconds: 20);

  /// Deletes the file at [at] with one attempt, which is over when this returns.
  /// One that goes on in the engine could take a later file of that name.
  Future<void> _deleteNow(RcloneClient client, Place at) async {
    const method = 'operations/deletefile';
    final started = await client.rpc(method, {
      'fs': at.fs,
      'remote': at.path,
      '_config': {'LowLevelRetries': 1},
      '_async': true,
    });
    final jobid = started['jobid'];
    if (jobid is! num) return;
    final api = RcApi(client).job;
    final jobs = _ref.read(jobsControllerProvider.notifier);
    final since = Stopwatch()..start();
    var stopped = false;
    while (true) {
      final now = await api.status(jobid.toInt());
      if (now['finished'] == true) {
        if (now['success'] == true) return;
        throw RcloneException(method, '${now['error']}');
      }
      if (!stopped && since.elapsed > const Duration(seconds: 8)) {
        stopped = true;
        await api.stop(jobid.toInt());
      }
      if (since.elapsed > const Duration(seconds: 16)) {
        throw RcloneException(method, 'It takes too long.');
      }
      await jobs.rest(const Duration(milliseconds: 100));
    }
  }

  static bool _isAlike(RcloneFile a, RcloneFile b) =>
      a.size == b.size && a.modTime == b.modTime;

  static Place _in(Place folder, String name) => (
    fs: folder.fs,
    path: folder.path.isEmpty ? name : '${folder.path}/$name',
  );

  static String _some(List<String> names) {
    final more = names.length > 3 ? ' and ${names.length - 3} more' : '';
    return '${names.take(3).join(', ')}$more';
  }

  /// Above this many names, a source is not listed once more only to see whether
  /// some of them differ in nothing but case.
  static const _tooMany = 50000;

  /// Says which names in [from] are one name in [to], where upper and lower case
  /// are the same. The engine takes one of them, leaves the others out, and calls
  /// that a success. After a move of everything, only those are left.
  Future<String?> _alikeInSource(
    RcloneClient client,
    int jobId,
    Place from,
    Place to, {
    Object? filter,
  }) async {
    final api = RcApi(client);
    const why =
        'The destination takes upper and lower case in names for the same';
    try {
      Future<Object?> ignoresCase(String fs) async {
        final features = (await api.operations.fsInfo(fs))['Features'];
        return features is Map ? features['CaseInsensitive'] : null;
      }

      if (await ignoresCase(to.fs) != true ||
          await ignoresCase(from.fs) != false) {
        return null;
      }
      final listed = (await api.core.stats(group: _groupOf(jobId)))['listed'];
      if (listed is num && listed > _tooMany) return null;
      final out = await _askLong(client, 'operations/list', {
        'fs': from.fs,
        'remote': from.path,
        'opt': {...Remote.namesOpt, 'recurse': true},
        '_filter': ?filter,
      }, stops: () => _isHurried(jobId));
      final there = RcOperations.parseList(out) ?? const [];
      if (_job(jobId)?.type == JobType.move) {
        final left = [
          for (final f in there)
            if (!f.isDir) f.name,
        ];
        return left.isEmpty
            ? null
            : 'Not everything was moved. $why, and it has another one for each '
                  'of these, which are still in the source: ${_some(left)}.';
      }
      final lost = namesAlike(there.map((f) => f.path), below: from.path);
      return lost.isEmpty
          ? null
          : 'Not everything was copied. $why, so only one of these arrived: '
                '${_some(lost)}. The source still has the rest.';
    } on _CutShort {
      return 'Stopped before Airclone knew whether everything has arrived. '
          '$why, so some files may still be in the source alone.';
    } catch (_) {
      return null;
    }
  }

  bool _isHurried(int jobId) =>
      _ref.read(jobsControllerProvider.notifier).isHurried(jobId);

  /// Whether nobody waits any more for what is only to explain the end of job
  /// [jobId].
  bool _isLeft(int jobId) =>
      _isHurried(jobId) || !(_job(jobId)?.isRunning ?? false);

  /// The links in the folder [at] that the engine leaves out of a transfer, by
  /// their paths in it. Empty when there are none, or that cannot be told: a
  /// browser may not set these options. Throws [_CutShort] when job [jobId] is
  /// stopped meanwhile. With [own] false, those that Windows itself has made do
  /// not count.
  ///
  /// It says nothing about them but in its log. So it is asked to list the folder
  /// with each link as a file with a [mark] behind its name. That follows none of
  /// them, and is over long before the transfer was: it reads names alone.
  Future<List<String>> _linksIn(
    RcloneClient client,
    int jobId,
    Place at, {
    bool own = true,
  }) async {
    if (HostPlatform.isWeb) return const [];
    const mark = '.rclonelink';
    try {
      final (:onDisk, :path) = await _places(client).diskPath(at);
      if (!onDisk || path == null) return const [];
      // The folder can be behind a link itself.
      final folder = await _ref.read(realPathProvider)(path) ?? path;
      Future<List<String>> marked(String options) async {
        final out = await _askLong(client, 'operations/list', {
          'fs': ':local,$options:$folder',
          'remote': '',
          'opt': {...Remote.namesOpt, 'recurse': true, 'filesOnly': true},
          '_filter': {
            'FilterRule': ['+ *$mark', '- *'],
          },
        }, stops: () => _isLeft(jobId));
        return [
          for (final f in RcOperations.parseList(out) ?? const []) f.path,
        ];
      }

      final links = await marked('links=true,copy_links=false');
      if (links.isEmpty) return const [];
      // A file can have such a name.
      (await marked('skip_links=true,copy_links=false')).forEach(links.remove);
      if (links.isEmpty) return const [];
      final all = [
        for (final link in links) link.substring(0, link.length - mark.length),
      ];
      // An engine can be told to follow links, or to take them along.
      final first = splitOff(_in(at, all.first));
      final beside = await _namesAt(client, first.folder) ?? const [];
      if (beside.contains(first.name) ||
          beside.contains('${first.name}$mark')) {
        return const [];
      }
      return [
        for (final link in all)
          if (own || !await isWindowsOwnLink('$folder/$link')) link,
      ];
    } on _CutShort {
      rethrow;
    } catch (_) {
      return const []; // Nothing is wrong with the transfer because of that.
    }
  }

  static String _links(List<String> links) =>
      links.length == 1 ? '1 link' : '${links.length} links';

  static String _linksStayed(List<String> links) =>
      '${_links(links)} ${links.length == 1 ? 'is' : 'are'} still in the old '
      'folder: ${_some(links)}. A link is not taken along when files are moved '
      'one by one, as to another disk or into a cloud.';

  /// Says with job [jobId], which went well, that links in [from] were left out.
  Future<void> _sayLinks(RcloneClient client, int jobId, Place from) async {
    String notice;
    try {
      final links = await _linksIn(client, jobId, from, own: false);
      if (links.isEmpty) return;
      notice = _job(jobId)?.type == JobType.move
          ? _linksStayed(links)
          : 'Without the ${_links(links)} in it: ${_some(links)}. A folder '
                'is copied without its links. One that you copy by itself '
                'arrives as what it leads to.';
    } on _CutShort {
      notice =
          'Stopped before Airclone had looked for links in the folder. They '
          'would not have been taken along.';
    }
    _ref.read(jobsControllerProvider.notifier).update(jobId, notice: notice);
  }

  /// Whether there are files in the folder [at] of a disk, or in a folder in it.
  /// Null when that cannot be told, and elsewhere: only a disk has links that
  /// could have stayed behind instead. For [jobId] see [_linksIn].
  Future<bool?> _holdsFilesBelow(
    RcloneClient client,
    int jobId,
    Place at,
  ) async {
    try {
      if (!(await _places(client).diskPath(at)).onDisk) return null;
      final top = await RcApi(
        client,
      ).operations.listOrNull(at.fs, at.path, opt: Remote.namesOpt);
      if (top?.any((f) => !f.isDir) ?? false) return true;
      final count = (await _askLong(client, 'operations/size', {
        'fs': folderFs(_whole(at.fs), at.path),
      }, stops: () => _isLeft(jobId)))['count'];
      return count is num ? count > 0 : null;
    } on _CutShort {
      rethrow;
    } catch (_) {
      return null;
    }
  }

  /// What a move ends with that has left something in the folder [from].
  Future<String> _leftBehind(
    RcloneClient client,
    int jobId,
    Place from, {
    required bool replaces,
  }) async {
    const start = 'Not everything was moved.';
    try {
      final links = await _linksIn(client, jobId, from);
      final noFiles = await _holdsFilesBelow(client, jobId, from) == false;
      return [
        start,
        if (!noFiles)
          replaces
              ? 'The rest is still in the old folder. Move it again to try once '
                    'more.'
              : 'What is left in the old folder may have a file with the same '
                    'name in the new one, which was not replaced. Move the '
                    'folder again to choose what to do.',
        if (links.isNotEmpty)
          _linksStayed(links)
        else if (noFiles)
          // It can also be a file whose name the remote cannot read.
          'Airclone sees no more files in the old folder, but it is not empty. '
              'It may hold links, which are not taken along when files are '
              'moved one by one. Look into it before you delete it.',
      ].join(' ');
    } on _CutShort {
      return '$start The rest is still in the old folder. Look into it before '
          'you delete it.';
    }
  }

  /// The answer of a call that may take longer than one may. Once [stops] says
  /// so, the engine is told to end it, and this throws [_CutShort].
  Future<Map<String, dynamic>> _askLong(
    RcloneClient client,
    String method,
    Map<String, dynamic> params, {
    bool Function()? stops,
  }) async {
    if (stops?.call() ?? false) throw _CutShort();
    final started = await runZoned(
      () => client.rpc(method, {...params, '_async': true}),
      zoneValues: {kLookStopped: stops},
    );
    final jobid = started['jobid'];
    if (jobid is! num) return started;
    var wait = const Duration(milliseconds: 50);
    while (true) {
      final now = await RcApi(client).job.status(jobid.toInt());
      if (now['finished'] == true) {
        if (now['success'] == true && now['output'] is Map) {
          return (now['output'] as Map).cast();
        }
        throw RcloneException(method, '${now['error']}');
      }
      if (stops?.call() ?? false) {
        unawaited(
          RcApi(client).job.stop(jobid.toInt()).then((_) {}, onError: (_) {}),
        );
        throw _CutShort();
      }
      await Future<void>.delayed(wait);
      if (wait < const Duration(seconds: 1)) wait *= 2;
    }
  }

  /// What a job ends with that may have set something aside: what [ended] says,
  /// and where the old file is when it is not where it should be.
  Future<String?> _settled(
    _Replacing? old,
    String? error,
    Future<String?> Function() ended,
  ) async {
    final said = await ended();
    if (old == null) return said;
    // Stop is at it, and ends the job unless the engine had done it by then.
    if (old.stopping case final stop?) {
      await stop.future;
      if (old.stopping != null) return said;
    }
    final left = error == null ? await old.drop() : await old.putBack();
    return left == null
        ? said
        : said == null
        ? left
        : '$said${Job.note}$left';
  }

  /// Stops what the engine does for a job, and waits until it has let go of the
  /// files.
  Future<_Halt> _halt(
    RcloneClient client,
    Future<int?> sending, {
    Duration patience = const Duration(seconds: 10),
  }) async {
    final jobid = await sending;
    if (jobid == null) return _Halt.stopped;
    final api = RcApi(client).job;
    var asked = false;
    var wait = const Duration(milliseconds: 25);
    while (true) {
      try {
        final now = await api.status(jobid);
        if (now['finished'] == true) {
          return now['success'] != true
              ? _Halt.stopped
              : asked
              ? _Halt.saysDone
              : _Halt.done;
        }
      } catch (_) {
        // Asked again.
      }
      if (!asked) {
        asked = true;
        try {
          await api.stop(jobid);
        } catch (_) {
          // It may have ended.
        }
        continue;
      }
      if (patience <= Duration.zero) return _Halt.busy;
      await _ref.read(jobsControllerProvider.notifier).rest(wait);
      patience -= wait;
      if (wait < const Duration(milliseconds: 200)) wait *= 2;
    }
  }

  /// Stop, for a move that may have set something aside: the engine has to be
  /// done with it before that can be put back.
  Future<void> _stopReplacing(
    JobsController jobs,
    RcloneClient client,
    int jobId,
    Future<int?> sending,
    _Replacing old,
  ) async {
    final attempt = _attemptOf(jobId);
    final stopping = old.stopping = Completer<void>();
    final halt = await _halt(client, sending);
    if (halt == _Halt.done) {
      old.stopping = null;
      stopping.complete();
      return jobs.wasDone(jobId, attempt);
    }
    String? left;
    try {
      left = halt == _Halt.busy
          ? 'The engine is still busy with it. If something is missing, it is '
                'now called "${old.aside}".'
          : await old.putBack();
    } finally {
      jobs.markDone(
        jobId,
        left == null ? JobStatus.canceled : JobStatus.failed,
        error: left == null ? null : 'Stopped. $left',
      );
      stopping.complete();
    }
  }

  /// Stop, for a transfer that keeps nothing: the job is over at once. It is done
  /// after all when the engine was faster, and says afterwards what [look] finds
  /// to be wrong now.
  Future<void> _stopAndLook(
    JobsController jobs,
    RcloneClient client,
    _Write write,
    Future<int?> sending,
    Future<String?> Function() look,
  ) async {
    final _Write(:jobId, :attempt) = write;
    write.tidies = true;
    Future<void> tidy() async {
      try {
        final halt = await _halt(client, sending);
        if (halt == _Halt.done || halt == _Halt.saysDone && !write.isFolder) {
          return await jobs.wasDone(jobId, attempt);
        }
        final left = halt == _Halt.busy ? null : await look();
        final job = _job(jobId);
        if (left == null || left.isEmpty || job == null) return;
        if (job.attempts != attempt || job.status != JobStatus.canceled) return;
        jobs.update(jobId, status: JobStatus.failed, error: 'Stopped. $left');
      } catch (_) {
        // The window was closed meanwhile.
      } finally {
        write.tidies = false;
      }
    }

    // Before the row says canceled: who reads that asks what is still to come.
    jobs.lookingInto(jobId, tidy());
    jobs.markDone(jobId, JobStatus.canceled);
  }

  /// Dispatches so far, to know how many came after one of them.
  int _sent = 0;
  static const _crowd = 300;

  Job? _job(int id) => _ref.read(jobsControllerProvider.notifier).jobOf(id);
  int _attemptOf(int id) => _job(id)?.attempts ?? 1;
  String _groupOf(int id) => _job(id)?.statsGroup ?? 'airclone/$id';

  /// Whether the files show that a transfer the engine called a success did not
  /// happen: the source of a move is still there, or the two of a copy differ in
  /// size. False when that cannot be told.
  Future<bool> _notThere(
    RcloneClient client,
    Map<String, String> where, {
    required bool isMove,
    bool sourcePartial = false,
  }) async {
    final ops = RcApi(client).operations;
    try {
      RcloneFile? from;
      if (sourcePartial) {
        final res = await ops.send('operations/stat', {
          'fs': where['srcFs']!,
          'remote': where['srcRemote']!,
          'opt': {'filesOnly': true},
        });
        final raw = res['item'];
        if (raw is Map) {
          from = RcloneFile.fromJson(raw.cast<String, dynamic>());
        }
      } else {
        from = await ops.stat(where['srcFs']!, where['srcRemote']!);
      }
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
    String path, {
    Future<S3NameTaken> Function(String folder, String name)? nameTaken,
  }) async {
    if (nameTaken != null) {
      try {
        final slash = path.lastIndexOf('/');
        final folder = slash < 0 ? '' : path.substring(0, slash);
        final name = path.substring(slash + 1);
        if (await nameTaken(folder, name) != S3NameTaken.none) return true;
        await BucketFolders(
          client,
        ).make((fs: remote.fs, path: path), nameTaken: nameTaken);
        return true;
      } catch (_) {
        return false;
      }
    }
    final ops = RcApi(client).operations;
    try {
      if (await ops.stat(remote.fs, path) != null) return true;
      await BucketFolders(client).make((fs: remote.fs, path: path));
      return true;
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
  /// [arrives] has the folders that are to be in the new one, where the engine
  /// does not make empty ones.
  Future<String?> _folderEnded(
    RcloneClient client,
    int jobId,
    Remote srcRemote,
    String srcPath,
    String? error, {
    required bool isMove,
    required bool replaces,
    (Remote, String)? mayBeMissing,
    (Place, List<String>)? arrives,
    bool destinationPartial = false,
    Future<S3NameTaken> Function(String folder, String name)? nameTaken,
  }) async {
    if (error != null) {
      return error.contains('immutable file modified')
          ? 'There are other files with the same names there by now. They were '
                'not replaced. Copy the folder again to choose what to do.'
          : await _orBoth(client, jobId, error);
    }
    final folders = BucketFolders(client);
    final lost = switch ((arrives, mayBeMissing)) {
      ((final to, final all), _) => await folders.keep(
        to,
        all,
        nameTaken: nameTaken,
      ),
      (_, (final remote, final path))
          when !await _folderIsThere(
            client,
            remote,
            path,
            nameTaken: nameTaken,
          ) =>
        const [''],
      _ => const <String>[],
    };
    if (lost.contains('')) {
      return isMove
          ? 'The new folder could not be made. The old one was left where it is.'
          : 'The new folder could not be made.';
    }
    if (lost.isNotEmpty) {
      final names = [for (final f in lost) f.split('/').last];
      return 'The files are there, but these empty folders could not be made: '
          '${_some(names)}.';
    }
    if (!isMove) return null;
    // Where rclone moves file by file, or into a folder that exists, it empties
    // the source folder and keeps it. This call removes only an empty one.
    final ops = RcApi(client).operations;
    try {
      final from = (fs: srcRemote.fs, path: srcPath);
      await folders.needsKeeper(from)
          ? await folders.removeEmpty(from)
          : await ops.rmdir(srcRemote.fs, srcPath);
      // Object storage calls it a success whatever is in there.
      final features = (await ops.fsInfo(srcRemote.fs))['Features'];
      if (features is! Map ||
          features['CanHaveEmptyDirectories'] != false ||
          !await _holdsSomething(client, srcRemote, srcPath)) {
        return null;
      }
    } on RcloneException catch (e) {
      if (!e.message.contains('not empty') &&
          !await _holdsSomething(client, srcRemote, srcPath)) {
        return null; // Gone already.
      }
    } catch (_) {
      return null;
    }
    return _leftBehind(client, jobId, (
      fs: srcRemote.fs,
      path: srcPath,
    ), replaces: replaces);
  }

  /// Whether there is anything in the folder [path]. Not every remote words the
  /// refusal to remove a full folder alike.
  Future<bool> _holdsSomething(
    RcloneClient client,
    Remote remote,
    String path,
  ) async {
    try {
      final inside = await RcApi(
        client,
      ).operations.listOrNull(remote.fs, path, opt: Remote.namesOpt);
      return inside != null && inside.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// Stores the resolved [method]/[params] on the job (so it can be replayed by
  /// [retry]), fires the async RC call under the group of this attempt, and
  /// records the rclone jobid — or marks the job failed. Never throws.
  ///
  /// Returns the number the engine gave it. When the user has pressed Stop before
  /// there was one, it goes on until somebody stops it: the job's cancel hook
  /// does, and with [stops] this.
  Future<int?> _dispatchResolved(
    JobsController jobs,
    RcloneClient client,
    int jobId,
    String method,
    Map<String, dynamic> params, {
    bool stops = false,
  }) async {
    final attempt = _attemptOf(jobId);
    // Stamped here, where every attempt and every Retry passes.
    final call = {
      ...stampedNow(params, DateTime.now()),
      '_group': _groupOf(jobId),
    };
    _sent++;
    jobs.update(jobId, rcMethod: method, rcParams: call);
    try {
      // A look for links before the call ends when this row is stopped.
      final res = await runZoned(
        () => client.rpc(method, call),
        zoneValues: {kLookStopped: () => !jobs.isUnderWay(jobId, attempt)},
      );
      final jobid = (res['jobid'] as num?)?.toInt();
      if (!jobs.isUnderWay(jobId, attempt)) {
        if (stops && jobid != null) await RcApi(client).job.stop(jobid);
      } else if (jobid != null) {
        jobs.update(jobId, jobid: jobid);
      } else {
        jobs.markDone(
          jobId,
          JobStatus.failed,
          error: 'rclone did not return a job id',
        );
      }
      return jobid;
    } catch (e) {
      if (jobs.isUnderWay(jobId, attempt)) {
        jobs.markDone(jobId, JobStatus.failed, error: '$e');
      }
    }
    return null;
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
          () => _dispatchResolved(
            jobs,
            client,
            job.id,
            method,
            params,
            stops: true,
          ),
    );
  }

  Future<void> transferAdvanced({
    required Remote srcRemote,
    required String srcPath,
    required Remote dstRemote,
    required String dstPath,
    required TransferOptions options,
    bool isFile = false,
  }) => isFile
      ? _advancedFile(
          srcRemote: srcRemote,
          srcPath: srcPath,
          dstRemote: dstRemote,
          dstPath: dstPath,
          options: options,
        )
      : transferAdvancedRaw(
          srcFs: '${srcRemote.fs}$srcPath',
          dstFs: '${dstRemote.fs}$dstPath',
          srcLabel: '${srcRemote.name}:$srcPath',
          dstLabel: '${dstRemote.name}:$dstPath',
          options: options,
        );

  /// [transferAdvanced] for one file, to the name it has already (see
  /// [oneFileOnly]). A file that is not there, or that the filters leave out,
  /// is said: the engine would end with success and nothing done.
  Future<int> _advancedFile({
    required Remote srcRemote,
    required String srcPath,
    required Remote dstRemote,
    required String dstPath,
    required TransferOptions options,
  }) async {
    String folderOf(String path) =>
        path.substring(0, path.contains('/') ? path.lastIndexOf('/') : 0);
    final name = srcPath.substring(srcPath.lastIndexOf('/') + 1);
    final folder = folderOf(srcPath);
    var srcFs = '${srcRemote.fs}$folder';
    final client = _ref.read(engineControllerProvider).client;
    String? why;
    if (client != null) {
      try {
        final api = RcApi(client);
        final item = await api.operations.stat(srcRemote.fs, srcPath);
        final link = await _linkedAt(client, srcRemote, srcPath, item);
        if (link != null && !link.isDir) {
          if (options.mode == TransferMode.move) {
            why = await _orLink(client, srcRemote, srcPath, 'object not found');
          } else {
            srcFs = '${srcRemote.listFs}$folder';
          }
        } else if (item == null || item.isDir) {
          why = 'object not found';
        }
        final filter = filterBlock(options);
        if (why == null && filter != null) {
          final listed = await client.rpc('operations/list', {
            'fs': srcFs,
            'remote': '',
            'opt': Remote.namesOpt,
            '_filter': filter,
          });
          final names = RcOperations.parseList(listed) ?? const [];
          if (!names.any((f) => f.name == name)) {
            why = 'Nothing was done: your filters leave "$name" out.';
          }
        }
      } on RcloneException catch (e) {
        why = e.message;
      }
    }
    if (why != null) {
      final jobs = _ref.read(jobsControllerProvider.notifier);
      final job = jobs.add(
        type: options.mode == TransferMode.move ? JobType.move : JobType.copy,
        source: '${srcRemote.name}:$srcPath',
        dest: '${dstRemote.name}:$dstPath',
        status: JobStatus.queued,
      );
      jobs.markDone(job.id, JobStatus.failed, error: why);
      return job.id;
    }
    return transferAdvancedRaw(
      srcFs: srcFs,
      dstFs: '${dstRemote.fs}${folderOf(dstPath)}',
      srcLabel: '${srcRemote.name}:$srcPath',
      dstLabel: '${dstRemote.name}:$dstPath',
      options: oneFileOnly(options, name),
    );
  }

  /// Advanced transfer from full `fs<path>` strings (used by saved tasks).
  /// [srcLabel]/[dstLabel] are human-readable for the job row.
  /// Returns the local job id (so a caller can watch it to terminal state —
  /// used by the bisync baseline flow). [forceResync] forces a bisync
  /// `--resync` run regardless of the saved baseline flag. [inBackground]: not
  /// started by the user.
  ///
  /// A move is protected as in [transfer]. What it replaces is kept inside the
  /// destination, which can be a whole remote, and the engine is told to leave
  /// that folder alone. The other options that a move can have leave alone what is
  /// there, or keep it under another name.
  Future<int> transferAdvancedRaw({
    required String srcFs,
    required String dstFs,
    required String srcLabel,
    required String dstLabel,
    required TransferOptions options,
    bool forceResync = false,
    bool inBackground = false,
    Future<bool> Function()? mayStart,
    // Told the folder in which an attempt keeps what it replaces, before it
    // starts; see [TransferOptions.keepsReplaced].
    Future<void> Function(String folder)? keeping,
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
      inBackground: inBackground,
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
    final times = _ref.read(fileTimesProvider);
    // Two-way writes to both sides.
    final noDetails =
        options.keepFileDetails &&
        (refusesDetails(dstFs, times) ||
            options.mode == TransferMode.bisync &&
                refusesDetails(srcFs, times));
    if (noDetails) options = options.copyWith(keepFileDetails: false);
    final call = buildRcCall(options, srcFs, dstFs, resync: resync);
    // Whoever asks: the listings of before would be read as if nothing were
    // there, or with times that are not the files' own.
    if (!forceResync &&
        needsFirstSyncAgain(
          options,
          srcFs,
          dstFs,
          _ref.read(fileTimesProvider),
        )) {
      jobs.markDone(job.id, JobStatus.failed, error: kNeedsFirstSyncAgain);
      return job.id;
    }
    final from = (fs: srcFs, path: '');
    final to = (fs: dstFs, path: '');
    final tag = SetAside.tagFor(job.id);
    final settles = !options.dryRun && options.mode != TransferMode.bisync;
    final moves = settles && options.mode == TransferMode.move;
    final replaces = !leavesExisting(options) && !options.immutable;
    jobs.update(job.id, rcMethod: call.method, rcParams: call.params);
    jobs.enqueue(job.id, () async {
      final client = _ref.read(engineControllerProvider).client;
      if (client == null) {
        jobs.markDone(job.id, JobStatus.failed, error: 'Engine not ready');
        return;
      }
      final attempt = _attemptOf(job.id);
      var params = call.params;
      _Replacing? old;
      final write = _begins(job.id, attempt, [
        if (!options.dryRun) ...[
          (from: from, to: to),
          if (options.mode == TransferMode.bisync) (from: to, to: from),
        ],
      ]);
      if (!options.dryRun && !await _turnComes(client, write)) return;
      if (!await _mayStart(mayStart, job.id, attempt)) return;
      final byTimes =
          options.compare == null || options.compare == CompareMode.sizeModTime;
      final sayBefore = [
        if (noDetails) 'Copied without file details. $kNoFileDetails',
      ];
      // Where this attempt keeps what it replaces, said wherever it ends.
      String? kept;
      if (byTimes && sizeMayBeAll(srcFs, dstFs, times)) {
        final twoWay = options.mode == TransferMode.bisync;
        // A move sends everything, whatever it looks like.
        final note = twoWay
            ? (options.comparesContents ? null : kSizeOnlyTask)
            : options.mode != TransferMode.move &&
                  !await haveCommonHash(client, srcFs, dstFs)
            ? kSizeOnlyHere
            : null;
        if (note != null) sayBefore.add(note);
      }
      if (sayBefore.isNotEmpty) {
        jobs.update(job.id, notice: sayBefore.join(' '));
      }
      if (options.mode != TransferMode.bisync) {
        final more = timesConfig(srcFs, dstFs, times, byTimes: byTimes);
        if (more.isNotEmpty) {
          params = {
            ...params,
            '_config': {...?params['_config'] as Map?, ...more},
          };
          jobs.update(job.id, rcParams: params);
        }
      }
      if (options.keepsReplaced) {
        for (final (fs, label) in [(srcFs, srcLabel), (dstFs, dstLabel)]) {
          if (await _canKeepReplaced(client, fs)) continue;
          jobs.markDone(
            job.id,
            JobStatus.failed,
            error:
                'Nothing was done: "$label" cannot keep the files that this '
                'first sync would replace.',
          );
          return;
        }
        // One of its own for every attempt: what an earlier one has kept is
        // never written over.
        final String name;
        try {
          name = await _newKeptFolder(
            client,
            srcFs,
            dstFs,
            options.keptFolders,
          );
        } catch (e) {
          jobs.markDone(
            job.id,
            JobStatus.failed,
            error: 'Nothing was done: $e',
          );
          return;
        }
        options = options.copyWith(keptFolders: [...options.keptFolders, name]);
        params = buildRcCall(options, srcFs, dstFs, resync: resync).params;
        jobs.update(job.id, rcParams: params);
        if (!options.dryRun) {
          // Written before anything is put in it: a run after a restart has
          // to know the folder to leave it alone.
          try {
            await keeping?.call(name);
          } catch (e) {
            jobs.markDone(
              job.id,
              JobStatus.failed,
              error:
                  'Nothing was done: the name of the folder for replaced files '
                  'could not be saved. $e',
            );
            return;
          }
          kept =
              'What this first sync replaced is kept in '
              '"${insideFs(srcLabel, name)}" and "${insideFs(dstLabel, name)}". '
              'A folder is there only where something was replaced.';
          jobs.update(job.id, notice: [...sayBefore, kept].join(' '));
          jobs.sayWhenCut(job.id, kept);
          logDiagnostic(DiagLevel.notice, 'task', kept);
          jobs.onEnded(job.id, (error) async {
            if (error == null) return null;
            logDiagnostic(DiagLevel.warning, 'task', kept!);
            return '$error${Job.note}$kept';
          });
          // Stopped before there was anything to wait for.
          if (!jobs.isUnderWay(job.id, attempt)) return;
          if (times == FileTimes.kept) {
            // Stop ends what the engine is doing for this and waits for it;
            // the job stays under way, and its task taken, until then.
            final stop = _Stop(client);
            jobs.registerCancel(job.id, stop.ask);
            Object? failed;
            try {
              await _takeTrueTimes(
                client,
                srcFs,
                dstFs,
                filter: params['_filter'],
                stop: stop,
              );
            } catch (e) {
              failed = e;
            }
            jobs.unregisterCancel(job.id);
            if (!jobs.isUnderWay(job.id, attempt)) return;
            if (stop.asked) {
              jobs.markDone(job.id, JobStatus.canceled);
              return;
            }
            if (failed != null) {
              jobs.markDone(
                job.id,
                JobStatus.failed,
                error:
                    'The first sync did not run: $failed. No file contents were '
                    'changed; some files on this device may carry a new time.',
              );
              return;
            }
          }
        }
      }
      // Always asked: what looks apart may have become one meanwhile.
      if (!options.dryRun) {
        final one = await _isItself(
          client,
          from,
          to,
          isDir: true,
          replaces: false,
          // It may leave out the one that is inside the other.
          filtered: filterBlock(options) != null,
        );
        if (one != null) {
          jobs.markDone(job.id, JobStatus.failed, error: one);
          return;
        }
      }
      if (moves) {
        // A rule makes the engine move file by file.
        if (params['_filter'] == null) await _lookAgain(client, srcFs, to);
        params = {
          ...params,
          '_config': {...oneByOne(srcFs, dstFs), ...?params['_config'] as Map?},
        };
      }
      if (options.mode == TransferMode.sync && options.keepReplaced) {
        try {
          final spared = await sparingOldCopies(
            client,
            options,
            srcFs,
            dstFs,
            params['_filter'] as Map<String, dynamic>?,
          );
          params = {...params, '_filter': ?spared};
        } catch (e) {
          jobs.markDone(
            job.id,
            JobStatus.failed,
            error:
                'Nothing was done: the copies kept earlier could not be '
                'looked for. $e',
          );
          return;
        }
        if (!jobs.isUnderWay(job.id, attempt)) return;
      }
      if (!options.dryRun) {
        ServerLinks? unlinked;
        final link = await _linkInTheWay(
          client,
          jobs,
          (id: job.id, attempt: attempt),
          options.mode,
          from,
          to,
          filter: params['_filter'],
          onRename: (links) => unlinked = links,
        );
        if (!jobs.isUnderWay(job.id, attempt)) return;
        if (link != null) {
          jobs.markDone(job.id, JobStatus.failed, error: link);
          return;
        }
        if (unlinked != null) {
          params = {
            ...params,
            'srcFs': await _unfollowed(unlinked, srcFs),
            'dstFs': await _unfollowed(unlinked, dstFs),
          };
        }
      }
      if (moves) {
        if (replaces &&
            !options.keepReplaced &&
            await _movesByItself(client, _whole(srcFs), _whole(dstFs)) &&
            await _holdsFiles(client, dstFs)) {
          if (_ref.read(inBrowserProvider)) {
            jobs.markDone(
              job.id,
              JobStatus.failed,
              error: _browserKeepsNothing,
            );
            return;
          }
          final aside = SetAside.folderFor('', tag);
          old = _ReplacingFolder(
            _ref.read(fileOpsProvider),
            _whole(dstFs),
            '',
            aside,
          );
          if (attempt > 1 && !await _tidied(job.id, old)) return;
          jobs.sayWhenCut(job.id, _cut(old));
          await old.begin(_ref.read(leftoverStoreProvider), tag);
          params = {
            ...params,
            '_config': {...?params['_config'] as Map?, ...old.config},
            '_filter': filterLeavingOut(params['_filter'], aside),
          };
        }
      }
      if (!jobs.isUnderWay(job.id, attempt)) return;
      if (settles) {
        jobs.onEnded(
          job.id,
          (error) => _settled(old, error, () async {
            final ends = await _taskEnded(
              client,
              job.id,
              from,
              to,
              options,
              error,
              old,
            );
            // With a rule it is not known which of them were wanted.
            if (error == null && ends == null && filterBlock(options) == null) {
              await _sayLinks(client, job.id, from);
            }
            return ends;
          }),
        );
      }
      final sending = _dispatchResolved(
        jobs,
        client,
        job.id,
        call.method,
        params,
      );
      jobs.registerCancel(
        job.id,
        () => old != null
            ? _stopReplacing(jobs, client, job.id, sending, old)
            : _stopAndLook(
                jobs,
                client,
                write,
                sending,
                () async => !settles
                    ? kept
                    : replaces
                    ? await _orAllGone(client, job.id, from, to, '')
                    : await _withoutPart(client, job.id, from, to, isDir: true),
              ),
      );
      await sending;
    });
    return job.id;
  }

  static Remote _whole(String fs) => Remote(name: '', type: '', fs: fs);

  /// Whether there is something at the top of [fs] that could be replaced.
  /// Whether the engine can keep what a sync replaces in another folder of the
  /// same place. Unknown counts as not.
  Future<bool> _canKeepReplaced(RcloneClient client, String fs) async {
    try {
      final info = await client.rpc('operations/fsinfo', {'fs': fs});
      final can = info['Features'];
      return can is Map && (can['Move'] == true || can['Copy'] == true);
    } catch (_) {
      return false;
    }
  }

  /// Before the first sync again: a file of this device whose contents the
  /// other side has too takes that side's time, so that the sync finds it
  /// unchanged. Only the time is set, never anything in a file, so there is
  /// nothing to keep. A file given the other side's time must not look
  /// unchanged when it is not, so:
  ///
  ///  * one written in the last [_justWritten] is left alone (the time of a copy
  ///    made before the update is older). The sync then gives its time to the
  ///    other side where the contents are the same, and else replaces the loser
  ///    and keeps it;
  ///  * the checksums of the files that were set are asked for once more, and
  ///    any that is not confirmed, also because of a failure or a Stop, gets
  ///    the present time: it counts as changed;
  ///  * links are never followed (see [_plainFile]).
  ///
  /// Where the two have no checksum in common the sync sends such a file anyway.
  Future<void> _takeTrueTimes(
    RcloneClient client,
    String a,
    String b, {
    required Object? filter,
    required _Stop stop,
  }) async {
    final (phone, other) = a.startsWith('/') ? (a, b) : (b, a);
    if (!phone.startsWith('/')) return;
    Future<Set<Object?>> hashes(String fs) async => {
      ...?(await client.rpc('operations/fsinfo', {'fs': fs}))['Hashes']
          as List<Object?>?,
    };
    final common = (await hashes(phone)).intersection(await hashes(other));
    if (common.isEmpty) return;
    final type = common.first;

    Future<Map<String, Map<dynamic, dynamic>>> files(
      String fs,
      Object? only,
    ) async {
      final out = await _asJob(client, 'operations/list', {
        'fs': fs,
        'remote': '',
        'opt': {
          'recurse': true,
          'filesOnly': true,
          'showHash': true,
          'hashTypes': [type],
        },
        '_filter': ?only,
      }, stop);
      return {
        for (final e in (out['list'] as List<Object?>).whereType<Map>())
          e['Path'] as String: e,
      };
    }

    // A file's time is set, and compared here, to the second.
    int? second(Object? time) {
      final at = DateTime.tryParse('$time');
      return at == null ? null : at.millisecondsSinceEpoch ~/ 1000;
    }

    final theirs = await files(other, filter);
    final mine = await files(phone, filter);
    await trueTimesListed?.call();
    String below(String path) =>
        '${phone.endsWith('/') ? phone : '$phone/'}$path';
    // Set, and not yet seen to hold the contents it was listed with.
    final unconfirmed = <String, String>{};
    try {
      for (final MapEntry(key: path, value: here) in mine.entries) {
        if (stop.asked) return;
        final its = theirs[path];
        final hash = (here['Hashes'] as Map?)?[type];
        final listed = second(here['ModTime']);
        final wanted = second(its?['ModTime']);
        if (its == null ||
            here['Size'] != its['Size'] ||
            hash is! String ||
            hash.isEmpty ||
            hash != (its['Hashes'] as Map?)?[type] ||
            listed == null ||
            wanted == null ||
            listed == wanted ||
            DateTime.now().millisecondsSinceEpoch ~/ 1000 - listed <
                _justWritten.inSeconds ||
            // A list of names is read line by line.
            path.contains('\n') ||
            path.contains('\r')) {
          continue;
        }
        try {
          if (!await _plainFile(phone, path)) continue;
          final file = File(below(path));
          final now = await file.stat();
          if (now.size != here['Size'] ||
              now.modified.millisecondsSinceEpoch ~/ 1000 != listed) {
            continue;
          }
          unconfirmed[path] = hash;
          await file.setLastModified(
            DateTime.fromMillisecondsSinceEpoch(wanted * 1000),
          );
        } on FileSystemException {
          // The sync then sends it, and keeps what it replaces.
        }
      }
      await trueTimesUnchecked?.call();
      if (unconfirmed.isNotEmpty) {
        final dir = await Directory.systemTemp.createTemp('airclone-times');
        try {
          final list = File('${dir.path}/set');
          await list.writeAsString(unconfirmed.keys.map((p) => '$p\n').join());
          final seen = await files(phone, {
            'FilesFromRaw': [list.path],
          });
          unconfirmed.removeWhere(
            (path, hash) => (seen[path]?['Hashes'] as Map?)?[type] == hash,
          );
        } finally {
          await dir.delete(recursive: true);
        }
      }
    } finally {
      for (final path in unconfirmed.keys) {
        try {
          if (await _plainFile(phone, path)) {
            await File(below(path)).setLastModified(DateTime.now());
          }
        } on FileSystemException {
          // Gone meanwhile, or nothing this app may touch.
        }
      }
    }
    await trueTimesSet?.call();
  }

  static const _justWritten = Duration(minutes: 10);

  /// Whether [path] below [root] is a file in folders, with no link on the way:
  /// what a link leads to can be anywhere.
  Future<bool> _plainFile(String root, String path) async {
    final parts = path.split('/');
    var at = root.endsWith('/') ? root.substring(0, root.length - 1) : root;
    for (var i = 0; i < parts.length; i++) {
      at = '$at/${parts[i]}';
      final type = await FileSystemEntity.type(at, followLinks: false);
      final wanted = i == parts.length - 1
          ? FileSystemEntityType.file
          : FileSystemEntityType.directory;
      if (type != wanted) return false;
    }
    return true;
  }

  /// For a test: called when both sides have been listed, when the times have
  /// been set, and when they have been checked.
  @visibleForTesting
  Future<void> Function()? trueTimesListed, trueTimesUnchecked, trueTimesSet;

  /// Runs [method] as a job of the engine, which takes as long as it takes, and
  /// gives what it answered. Over only when the engine says the job is.
  Future<Map<String, dynamic>> _asJob(
    RcloneClient client,
    String method,
    Map<String, dynamic> params,
    _Stop stop,
  ) async {
    if (stop.asked) throw _CutShort();
    final started = await client.rpc(method, {...params, '_async': true});
    final jobid = (started['jobid'] as num?)?.toInt();
    if (jobid == null) return started;
    stop.engineJob = jobid;
    // Asked for while the engine was still giving the job its number.
    if (stop.asked) await stop.ask();
    try {
      while (true) {
        final st = await RcApi(client).job.status(jobid);
        if (st['finished'] == true) {
          if (st['success'] != true) {
            throw RcloneException(method, '${st['error'] ?? 'failed'}');
          }
          final out = st['output'];
          return out is Map ? out.cast<String, dynamic>() : {};
        }
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
    } finally {
      stop.engineJob = null;
    }
  }

  /// A name for a kept folder that neither side has and that is not in [taken].
  Future<String> _newKeptFolder(
    RcloneClient client,
    String a,
    String b,
    List<String> taken,
  ) async {
    final base = keptFolderName(DateTime.now());
    for (var n = 1; ; n++) {
      final name = n == 1 ? base : '$base $n';
      if (taken.contains(name)) continue;
      final api = RcApi(client).operations;
      if (await api.stat(a, name) == null && await api.stat(b, name) == null) {
        return name;
      }
    }
  }

  Future<bool> _holdsFiles(RcloneClient client, String fs) async {
    try {
      final there = await RcApi(
        client,
      ).operations.listOrNull(fs, '', opt: Remote.namesOpt);
      return there == null || there.isNotEmpty;
    } on RcloneException catch (e) {
      return !e.message.contains('directory not found');
    } catch (_) {
      return true;
    }
  }

  /// What an advanced transfer ends with, when the engine has ended it with
  /// [error].
  Future<String?> _taskEnded(
    RcloneClient client,
    int jobId,
    Place from,
    Place to,
    TransferOptions options,
    String? error,
    _Replacing? old,
  ) async {
    if (error != null) {
      if (options.keepReplaced) {
        return '$error If an old file is missing in the destination, it is '
            'still there with ".replaced" in its name.';
      }
      return old == null && !leavesExisting(options) && !options.immutable
          ? _orAllGone(client, jobId, from, to, error)
          : _orBoth(client, jobId, error);
    }
    final filter = filterBlock(options);
    final leaves = leavesExisting(options) || options.immutable;
    if (options.mode != TransferMode.move || !leaves) {
      final alike = await _alikeInSource(
        client,
        jobId,
        from,
        to,
        filter: filter,
      );
      if (alike != null) return alike;
    }
    if (options.mode != TransferMode.move ||
        !options.skipNewer ||
        options.skipExisting) {
      return null;
    }
    // Asked for something else than it got (see [leavesExisting]).
    try {
      final left = (await _askLong(client, 'operations/size', {
        'fs': from.fs,
        '_filter': ?filter,
      }, stops: () => _isHurried(jobId)))['count'];
      if (left is! num || left <= 0) return null;
      return 'Files that the destination has already were not replaced and are '
          'still in the source (${left.toInt()}). A move with "Skip newer '
          'files" would delete the older ones.';
    } on _CutShort {
      return 'Stopped before Airclone knew whether files are left in the source. '
          'Those that the destination has already were not replaced.';
    } catch (_) {
      return null;
    }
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

/// The user has pressed Stop while something was looked at for a job.
class _CutShort implements Exception {}

/// The user's Stop, for work that runs as jobs of the engine before the job in
/// the list has one of its own.
class _Stop {
  _Stop(this._client);

  final RcloneClient _client;
  bool asked = false;
  int? engineJob;

  Future<void> ask() async {
    asked = true;
    final id = engineJob;
    if (id == null) return;
    try {
      await RcApi(_client).job.stop(id);
    } catch (_) {
      // It may have ended already.
    }
  }
}

/// How the engine ended a job that it was told to stop.
enum _Halt {
  /// It has not.
  busy,

  /// It was not finished.
  stopped,

  /// As a success. That is no proof for a folder: the engine can say it when
  /// some of the files were still missing.
  saysDone,

  /// It had finished before it was told.
  done,
}

typedef _Leg = ({Place from, Place to});

extension on _Leg {
  List<String> get place => placeOf(to.fs, to.path);
}

/// A transfer that is going to write, for others that want to.
class _Write {
  _Write(this.jobId, this.attempt, this.legs);
  final int jobId;
  final int attempt;

  /// More than one when it writes on both sides.
  final List<_Leg> legs;

  /// True as long as it is not known.
  bool isFolder = true;

  /// For one that is no job (see [TransferService.whileOthersWait]).
  bool isHeld = false;

  /// It was stopped, and what it has left in its target is being removed.
  bool tidies = false;
}

/// What a move is about to replace, kept until the new one is there.
abstract class _Replacing {
  /// Goes with the call that moves.
  Map<String, dynamic> get config;

  /// Where the old one is meanwhile.
  String get aside;

  /// Set by Stop, and done when that has put things right.
  Completer<void>? stopping;

  LeftoverStore? _notes;
  String _tag = '';

  /// Writes it down, so that it is offered at the next start when the app is
  /// ended in the middle.
  Future<void> begin(LeftoverStore notes, String tag) =>
      note(_notes = notes, _tag = tag);

  /// Both return what is wrong, or null.
  Future<String?> drop() => _ended(dropNow());
  Future<String?> putBack() => _ended(putBackNow());

  Future<String?> _ended(Future<String?> left) async {
    final what = await left;
    if (what == null) await _notes?.end(_tag);
    return what;
  }

  Future<void> note(LeftoverStore notes, String tag);
  Future<String?> dropNow();
  Future<String?> putBackNow();
}

class _ReplacingFile extends _Replacing {
  _ReplacingFile(
    this._client,
    this._old,
    this._srcFs,
    this._srcPath, {
    this.asLink = false,
  });
  final RcloneClient _client;
  final SetAside _old;
  final String _srcFs;
  final String _srcPath;

  /// What takes its place is a link.
  final bool asLink;

  Future<void> take() => _old.take();

  @override
  Map<String, dynamic> get config => {'Suffix': _old.suffix};
  @override
  String get aside => _old.aside;
  @override
  Future<void> note(LeftoverStore notes, String tag) => notes.begin(
    tag,
    kind: LeftoverKind.file,
    fs: _old.fs,
    path: _old.path,
    old: aside,
  );
  @override
  Future<String?> dropNow() => _old.drop();

  /// The new one can be there after an error too, as when only its source could
  /// not be deleted.
  @override
  Future<String?> putBackNow() => _old.putBack(
    asLink: asLink,
    arrived: (now) async {
      if (asLink) return false; // What the engine sees is no link.
      final from = await RcApi(_client).operations.stat(_srcFs, _srcPath);
      return from == null || from.size >= 0 && from.size == now.size;
    },
  );
}

class _ReplacingFolder extends _Replacing {
  _ReplacingFolder(this._ops, this._remote, this._path, this.aside);
  final FileOps _ops;
  final Remote _remote;
  final String _path;
  @override
  final String aside;

  @override
  Map<String, dynamic> get config => {'BackupDir': folderFs(_remote, aside)};

  @override
  Future<void> note(LeftoverStore notes, String tag) => notes.begin(
    tag,
    kind: LeftoverKind.folder,
    fs: _remote.fs,
    path: _path,
    old: aside,
  );

  @override
  Future<String?> dropNow() async {
    try {
      await _ops.removeFolder(_remote, aside);
      return null;
    } catch (_) {
      return 'The new files are there, but the old ones could not be deleted. '
          'They are now in "$aside".';
    }
  }

  @override
  Future<String?> putBackNow() async {
    try {
      await _ops.putFolderBack(_remote, aside, _path);
      return null;
    } catch (_) {
      return 'Files that were to be replaced are now in "$aside".';
    }
  }
}

final transferServiceProvider = Provider<TransferService>(
  (ref) => TransferService(ref),
);

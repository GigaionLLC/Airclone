import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../rclone/models/job.dart';
import '../rclone/beta_engine.dart';
import '../rclone/rclone_engine.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'archive_command.dart';
import 'archive_inventory.dart';
import 'cache_crypto.dart';
import 'disk_links.dart';
import 'display_name.dart';
import 'engine_controller.dart';
import 'quick/quick_client.dart';
import 'file_ops.dart';
import 'jobs_controller.dart';
import 'old_engine_guard.dart';
import 'leftovers.dart';
import 'name_conflict.dart';
import 'replacement_check.dart';
import '../rclone/models/remote.dart';
import 'same_place.dart';
import 'set_aside.dart';
import 'settings_controller.dart';
import 'build_flavor.dart';

/// A user-actionable archive failure (binary missing, list failed).
class ArchiveError implements Exception {
  const ArchiveError(this.message);
  final String message;
  @override
  String toString() => 'ArchiveError: $message';
}

/// Shown when an extract is refused because the engine predates the escape
/// and transfer-byte fixes required by the hard size cap.
const String kArchiveExtractNeedsUpdate =
    'Extracting needs rclone ${RcloneEngine.secureRcloneVersion} or newer: '
    'older versions lack security fixes or stop valid extracts at the safety '
    'limit. Update '
    'the engine in Settings, then try again.';

/// True when [cmd] is an `archive extract`.
bool isArchiveExtract(ArchiveCommand cmd) =>
    cmd.args.length > 1 &&
    cmd.args[0] == 'archive' &&
    cmd.args[1] == ArchiveOp.extract.name;

/// The files that an extract has written, from the lines the engine logs.
///
/// It writes the members of an archive one after the other, and one that has the
/// name of an earlier one goes over it without a word.
class ExtractedNames {
  static final _line = RegExp(r'DEBUG : Extract (.+)$');
  static final _start = RegExp(r', format \S+ to ');

  final _seen = <String>{};
  final _folded = <String>{};

  /// Names that came more than once, and those that did but for their case.
  final twice = <String>{};
  final alike = <String>{};

  /// The one it was busy with last.
  String? last;

  void read(String line) {
    final name = _line.firstMatch(line)?.group(1);
    if (name == null || _start.hasMatch(name)) return;
    last = name;
    final again = !_seen.add(name);
    if (!_folded.add(name.toLowerCase())) (again ? twice : alike).add(name);
  }

  /// What to say about it, or null. [ignoresCase]: whether `A.txt` and `a.txt`
  /// were one file where they went.
  String? outcome({required bool ignoresCase}) {
    final lost = {...twice, if (ignoresCase) ...alike};
    if (lost.isEmpty) return null;
    final more = lost.length > 3 ? ' and ${lost.length - 3} more' : '';
    return 'Extracted, but the archive has several files that get the same name '
        'here, and only the last of each was kept: '
        '${lost.take(3).join(', ')}$more. The archive still has them all.';
  }
}

/// Runs `rclone archive create/extract/list` as a real subprocess (rclone exposes
/// no RC method for archives; verified against v1.74 `rc/list`). create/extract are
/// tracked as [JobType.archive] jobs — live percentage from `--stats`, and Stop
/// kills the child via the jobs cancel hook. Reads the SAME config the engine runs
/// against (`--config` override + `RCLONE_CONFIG_PASS`), so cross-remote src/dst
/// work. Desktop + Android (needs the binary); the browser wires it desktop-first.
class ArchiveService {
  ArchiveService(this._ref);
  final Ref _ref;

  /// Jobs whose own program is at work. It goes on when the engine is restarted;
  /// only before and after it, these jobs need the engine.
  final onTheirOwn = <int>{};

  RcloneClient? get _client => _ref.read(engineControllerProvider).client;

  /// Which config [client] reads, by its own account.
  Future<String?> _configOf(RcloneClient? client) async {
    if (client == null) return null;
    try {
      final path = (await RcApi(client).config.paths())['config'];
      return path is String && path.isNotEmpty ? path : null;
    } catch (_) {
      return null;
    }
  }

  Future<String?> _rclone() =>
      _ref.read(engineControllerProvider.notifier).program();

  /// The `--config` override the engine spawns with (empty on the desktop default,
  /// where the fresh rclone finds its own config exactly as the engine does).
  List<String> _configArgs() {
    final override = _ref.read(settingsControllerProvider).configPathOverride;
    return (override != null && override.isNotEmpty)
        ? <String>['--config', override]
        : const <String>[];
  }

  /// The config-encryption password, passed via the environment only (never argv).
  Map<String, String>? _env() {
    final pass = _ref.read(cachePassphraseProvider);
    return (pass != null && pass.isNotEmpty)
        ? <String, String>{'RCLONE_CONFIG_PASS': pass}
        : null;
  }

  /// Dispatches a create/extract [cmd] as a tracked subprocess job and returns the
  /// local job id. Never throws — a failure lands on the job. Stop (jobs panel)
  /// kills the child through the registered cancel hook.
  ///
  /// Only with [replaces] may it write over what is there already. The archive
  /// commands take no notice of `--ignore-existing` and `--immutable`, so this
  /// looks right before it starts them.
  ///
  /// An archive that is extracted over a folder goes into a new folder in it
  /// first, and is put in place when it is complete. Without that, a Stop or a
  /// full disk would leave a file cut off where a whole one was. Only where the
  /// remote can neither move nor copy by itself, everything would be sent twice,
  /// and it is written over directly.
  Future<int> runJob(
    ArchiveCommand cmd, {
    bool replaces = false,
    ReplacementCheck? approval,
  }) async {
    // Belt-and-braces with archiveEnabledProvider, which hides the menu items: a
    // store build must not be able to reach a spawn even if a future caller
    // forgets the UI gate. rclone has no RC method for archives, so there is
    // nothing to degrade to - refusing is the honest outcome.
    if (!subprocessAllowedHere) {
      throw const ArchiveError('Archives are not available in this build.');
    }
    final jobs = _ref.read(jobsControllerProvider.notifier);
    final job = jobs.add(
      type: JobType.archive,
      source: cmd.sourceLabel,
      dest: cmd.destLabel,
      status: JobStatus.running,
    );
    // For what is on its way to a folder; without a method it is no call.
    jobs.update(
      job.id,
      rcParams: {'srcFs': cmd.sourceLabel, 'dstFs': cmd.destLabel},
    );
    final extracts = isArchiveExtract(cmd);
    final first = _client;
    var stopped = false;
    jobs.registerCancel(job.id, () async {
      stopped = true;
      jobs.markDone(job.id, JobStatus.canceled);
    });
    final rclone = await _rclone();
    if (rclone == null) {
      jobs.markDone(
        job.id,
        JobStatus.failed,
        error: 'The rclone engine binary was not found.',
      );
      return job.id;
    }
    // rclone before 1.75.1 lets a crafted archive write outside the chosen
    // destination (GHSA-66hp-wgxq-6f5q) - a zip in a shared folder could drop
    // a file into a startup folder. Asked of the binary about to run, not of
    // the engine state, because this spawns its own process.
    if (isArchiveExtract(cmd) &&
        !RcloneEngine.meetsSecureRclone(
          await RcloneEngine.binaryVersion(rclone),
        )) {
      jobs.markDone(
        job.id,
        JobStatus.failed,
        error: kArchiveExtractNeedsUpdate,
      );
      return job.id;
    }
    int? extractBytes;
    if (extracts) {
      final checked = await _checkExtractNames(
        cmd,
        rclone,
        first,
        replaces: replaces,
      );
      final why = checked.problem;
      extractBytes = checked.bytes;
      if (why != null || stopped) {
        jobs.markDone(
          job.id,
          stopped ? JobStatus.canceled : JobStatus.failed,
          error: why,
        );
        return job.id;
      }
    }
    final config = replaces ? await _configOf(first) : null;
    // The archive program goes on when the engine is changed meanwhile. This is
    // the engine of now, or null when that is not known to read the same config:
    // the same name can be another place in another one.
    Future<RcloneClient?> engine() async {
      final now = _client;
      if (identical(now, first)) return now;
      return config != null && await _configOf(now) == config ? now : null;
    }

    SetAside? old;
    _Unpacking? unpacking;
    final tag = SetAside.tagFor(job.id);
    if (extracts && replaces) {
      unpacking = await _unpackingIn(cmd.destLabel, tag);
      if (unpacking case final u?) {
        await _notes.begin(
          tag,
          kind: LeftoverKind.extract,
          fs: u.into.fs,
          path: '',
          old: u.aside,
          unpacked: u.name,
        );
      }
    }
    // The same for what was extracted. Another engine has to see it as well: the
    // config can have been replaced in its place.
    var unseen = false;
    Future<RcloneClient?> engineFor(_Unpacking u) async {
      final now = await engine();
      if (now != null && identical(now, first)) return now;
      try {
        if (now != null &&
            await RcApi(now).operations.stat(u.into.fs, u.name) != null) {
          return now;
        }
      } catch (_) {
        // Not to be reached.
      }
      unseen = true;
      return null;
    }

    // What was written down is struck out when nothing of it is there any more.
    Future<void> tidied() async {
      if (unseen) return;
      await _tidied(await engine(), tag, [
        if (old case final o?) (fs: o.fs, path: o.aside),
        if (unpacking case final u?)
          for (final name in [u.name, ?u.aside]) (fs: u.into.fs, path: name),
      ]);
    }

    // Another engine takes over only when it sees the old file. The one that set
    // it aside is gone then, so with that one it is only said what it is called.
    Future<SetAside?> kept() async {
      final o = old;
      if (o == null) return null;
      final now = await engine();
      if (now == null || identical(now, first)) return o;
      try {
        if (await RcApi(now).operations.stat(o.fs, o.aside) != null) {
          return SetAside.at(now, o.fs, o.path, o.aside);
        }
      } catch (_) {
        // Not to be reached.
      }
      return o;
    }

    // Returns what is wrong, or null. What is left stays written down.
    Future<String?> settle(Future<String?> Function(SetAside) how) async {
      final o = await kept();
      final left = o == null ? null : await how(o);
      if (left == null) await tidied();
      return left;
    }

    Future<String> discard(_Unpacking u) async =>
        await engineFor(u) == null ? _notDeleted(u) : _discard(u);
    if (approval != null && !await approval.stillApproved(_client)) {
      jobs.markDone(job.id, JobStatus.failed, error: replacementChanged);
      return job.id;
    }
    // An archive is made by its own process, past the engine that would ask.
    if (!extracts) {
      try {
        if (_client case final client?) {
          if (engineBehind(client) case final HttpRcloneClient http) {
            await runZoned(
              () async => http.before?.call(kArchiveCreate, {
                'arg': cmd.args.sublist(1),
              }),
              zoneValues: {
                kLookStopped: () => !jobs.isUnderWay(job.id, job.attempts),
              },
            );
          }
        }
      } on RcloneException catch (e) {
        jobs.markDone(job.id, JobStatus.failed, error: e.message);
        return job.id;
      }
    }
    if (!replaces) {
      final why = await _inTheWay(cmd.destLabel, isFolder: extracts);
      if (why != null) {
        jobs.markDone(job.id, JobStatus.failed, error: why);
        return job.id;
      }
    } else if (!extracts) {
      try {
        old = await _setAside(cmd.destLabel, tag);
      } catch (e) {
        jobs.markDone(
          job.id,
          JobStatus.failed,
          error: e is RcloneException ? e.message : '$e',
        );
        return job.id;
      }
    }
    // With another engine this would write to a place that was not looked at.
    if (stopped || !identical(_client, first)) {
      final left = await settle((o) => o.putBack());
      jobs.markDone(
        job.id,
        JobStatus.failed,
        error: [
          'The engine was changed, so nothing was written. Try again.',
          ?left,
        ].join(' '),
      );
      return job.id;
    }
    // --stats-one-line gives a periodic single line we scrape a percentage from.
    final args = <String>[
      for (final (i, arg) in cmd.args.indexed)
        i == 3 && unpacking != null ? unpacking.fs : arg,
      '--stats',
      '2s',
      '--stats-one-line',
      '--stats-log-level',
      'NOTICE',
      // Enforce the checked byte count on the stream, not just the listing.
      if (extractBytes case final bytes?) ...[
        '--max-transfer',
        '${bytes == 0 ? 1 : bytes}B',
        '--cutoff-mode',
        'hard',
      ],
      // Names every file it writes (see [ExtractedNames]).
      if (extracts) '-vv',
      ..._configArgs(),
    ];
    final Process proc;
    try {
      // Right before the start, with nothing waited for in between.
      if (!await BetaEngines.mayStart(rclone)) {
        throw const ArchiveError(kEngineChanged);
      }
      proc = await Process.start(
        rclone,
        args,
        runInShell: false,
        environment: _env(),
      );
    } catch (e) {
      final left = await settle((o) => o.putBack());
      jobs.markDone(job.id, JobStatus.failed, error: ['$e', ?left].join(' '));
      return job.id;
    }
    // Windows: no rclone child may outlive us and keep rclone.exe open in the
    // install dir (clean-uninstall requirement) — see WindowsChildJob.
    WindowsChildJob.adopt(proc.pid);
    onTheirOwn.add(job.id);
    var terminal = stopped;
    var ended = false;
    final names = extracts ? ExtractedNames() : null;
    // Stop routes here (kill the child); markDone guards against a later exit flip.
    Future<void> stop() async {
      // It would take the new file away while the old one is being deleted.
      if (ended) return;
      terminal = true;
      onTheirOwn.remove(job.id);
      proc.kill();
      if (unpacking case final u?) {
        await proc.exitCode;
        final why = 'Stopped. ${await discard(u)}';
        await tidied();
        jobs.markDone(job.id, JobStatus.canceled, error: why);
        return;
      }
      String? left;
      if (old != null) {
        await proc.exitCode;
        left = await settle((o) => o.putBack(discard: true));
      }
      jobs.markDone(
        job.id,
        left == null ? JobStatus.canceled : JobStatus.failed,
        error: left != null
            ? 'Stopped. $left'
            : extracts
            ? 'Stopped. ${_cutOff(names, replaces: replaces)}'
            // Some remotes keep an old one until the new one is whole.
            : replaces
            ? null
            : 'Stopped. If there is an archive now, it is not complete.',
      );
    }

    if (stopped) {
      await stop();
      return job.id;
    }
    jobs.registerCancel(job.id, stop);

    final errTail = <String>[];
    // ONLY the real `--stats-one-line` summary ("NOTICE: X / Y, NN%, …") is a
    // progress line — scrape the percent from THAT shape, never from an arbitrary
    // "NN%" (a filename legitimately contains one). Every other line goes to
    // errTail, so an error that embeds a percent-containing path is never swallowed.
    final statsRe = RegExp(
      r'(?:Transferred|NOTICE):\s+[\d.]+ \S+ / [\d.]+ \S+, (\d{1,3})%',
    );
    final stderrDone = proc.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .forEach((line) {
          if (line.trim().isEmpty) return;
          names?.read(line);
          if (_chatter.hasMatch(line)) return;
          final m = statsRe.firstMatch(line);
          if (m != null) {
            if (!terminal) {
              final pct = int.parse(m.group(1)!).clamp(0, 100);
              jobs.update(job.id, total: 100, bytes: pct);
            }
          } else {
            errTail.add(line);
            if (errTail.length > 30) errTail.removeAt(0);
          }
        });
    unawaited(proc.stdout.drain<void>());
    unawaited(() async {
      final code = await proc.exitCode;
      onTheirOwn.remove(job.id);
      // Wait for stderr to fully drain so a failure reports rclone's ACTUAL final
      // line, not a stale earlier one (exitCode can complete before the tail does).
      try {
        await stderrDone;
      } catch (_) {}
      if (terminal) return; // Stop already marked it canceled.
      ended = true;
      String? error;
      if (code == 0) {
        final u = unpacking;
        if (u != null &&
            !await _putInPlace(u, job.id, () => engineFor(u), approval)) {
          return await tidied();
        }
        error =
            await settle((o) => o.drop()) ?? await _lost(names, cmd.destLabel);
      } else {
        error = [
          if (extracts) 'Unpacking stopped.',
          if (errTail.isNotEmpty)
            displayName(errTail.last)
          else
            'rclone exited with code $code',
          if (unpacking case final u?)
            await discard(u)
          else if (extracts)
            _cutOff(names, replaces: replaces),
          ?await settle((o) => o.putBack(discard: true)),
        ].join(' ');
      }
      jobs.markDone(
        job.id,
        error == null ? JobStatus.success : JobStatus.failed,
        error: error,
      );
    }());
    return job.id;
  }

  LeftoverStore get _notes => _ref.read(leftoverStoreProvider);

  Future<void> _tidied(
    RcloneClient? client,
    String tag,
    List<Place> places,
  ) async {
    if (client == null || places.isEmpty) return;
    try {
      for (final p in places) {
        if (await RcApi(client).operations.stat(p.fs, p.path) != null) return;
      }
      await _notes.end(tag);
    } catch (_) {
      // Looked at again at the next start.
    }
  }

  /// What to say when extracting right into place was cut short.
  String _cutOff(ExtractedNames? names, {required bool replaces}) {
    final last = names?.last;
    final file = last == null ? 'the last file' : '"${displayName(last)}"';
    return 'What was extracted is still there. '
        '${file[0].toUpperCase()}${file.substring(1)} may be cut off'
        '${replaces ? ', and an old file of that name is gone' : ''}.';
  }

  /// Where to extract to before anything in [dest] is replaced, or null when
  /// that would send everything twice.
  Future<_Unpacking?> _unpackingIn(String dest, String tag) async {
    final client = _ref.read(engineControllerProvider).client;
    if (client == null) return null;
    try {
      final about = await RcApi(client).operations.fsInfo(dest);
      final features = about['Features'];
      if (features is! Map) return null;
      final moves = features['Move'] == true;
      if (!moves && features['Copy'] != true) return null;
      return _Unpacking(
        Remote(name: dest, type: '', fs: dest),
        '$unpackMark$tag',
        moves ? SetAside.folderFor('', tag) : null,
      );
    } catch (_) {
      return null;
    }
  }

  /// Removes what was extracted and not put in place yet.
  Future<String> _discard(_Unpacking u) async {
    try {
      await _ref.read(fileOpsProvider).removeFolder(u.into, u.name);
      return 'No file in the folder was changed.';
    } catch (_) {
      return _notDeleted(u);
    }
  }

  String _notDeleted(_Unpacking u) =>
      'No file in the folder was changed, but what was extracted could '
      'not be deleted. It is in "${u.name}" there.';

  /// Moves what was extracted over what is there. False when that did not work;
  /// the job is over then, and says so. [engine] gives null when the one of now
  /// may know the folder by another name.
  Future<bool> _putInPlace(
    _Unpacking u,
    int jobId,
    Future<RcloneClient?> Function() engine,
    ReplacementCheck? approval,
  ) async {
    final jobs = _ref.read(jobsControllerProvider.notifier);
    final ops = _ref.read(fileOpsProvider);
    final moving = CompareJob();
    jobs.registerCancel(jobId, moving.cancel);
    try {
      if (moving.cancelled) throw const ArchiveError('Stopped.');
      if (await engine() == null) {
        throw const ArchiveError('The engine was changed meanwhile.');
      }
      if (approval != null &&
          !await approval.stillApproved(_client, ignoring: u.name)) {
        throw const ArchiveError(replacementChanged);
      }
      await ops.moveUp(u.into, u.name, aside: u.aside, stop: moving);
      return true;
    } catch (e) {
      final why = moving.cancelled
          ? 'Stopped.'
          : switch (e) {
              RcloneException(:final message) ||
              ArchiveError(:final message) => message,
              _ => '$e',
            };
      String? left = 'The rest is in "${u.name}" there.';
      try {
        if (await engine() != null) {
          await ops.removeFolder(u.into, u.name);
          left = null;
        }
      } catch (_) {
        // It is said where it is.
      }
      jobs.markDone(
        jobId,
        moving.cancelled ? JobStatus.canceled : JobStatus.failed,
        error: [
          why,
          'The archive was extracted, but not every file was put in place. Each '
              'is either the new one or the old one, and complete. The archive '
              'still has them all.',
          ?left,
        ].join(' '),
      );
      return false;
    }
  }

  static final _chatter = RegExp(r'^\S+ \S+ (DEBUG|INFO) +: ');

  /// Why [dest] may not be written, or null when nothing is there. An empty
  /// folder is nothing to an archive that is extracted there ([isFolder]).
  Future<String?> _inTheWay(String dest, {required bool isFolder}) async {
    final client = _ref.read(engineControllerProvider).client;
    if (client == null) return 'Engine not ready';
    final ops = RcApi(client).operations;
    final (:folder, :name) = splitPlace(dest);
    try {
      if (name.isNotEmpty) {
        final there = await ops.stat(folder, name);
        if (there == null) {
          final place = (fs: folder, path: name);
          return await DiskLinks(client).isAt(place) ? _thereByNow : null;
        }
        if (!isFolder || !there.isDir) return _thereByNow;
      }
      final inside = await ops.listOrNull(folder, name, opt: Remote.namesOpt);
      if (inside != null) return inside.isEmpty ? null : _thereByNow;
    } on RcloneException catch (e) {
      if (e.message.contains('directory not found')) return null;
    } catch (_) {
      // Said below.
    }
    return "Couldn't check the destination, so nothing was written.";
  }

  static const _thereByNow =
      'There is something with this name there by now. It was not replaced. Do '
      'it again to choose what to do.';

  /// Keeps the old archive at [dest] until the new one is complete, where the
  /// engine would write into it.
  Future<SetAside?> _setAside(String dest, String tag) async {
    final client = _ref.read(engineControllerProvider).client;
    if (client == null) {
      throw RcloneException('operations/movefile', 'Engine not ready');
    }
    final (:folder, :name) = splitPlace(dest);
    if (!await SetAside.neededOn(client, folder)) return null;
    final old = SetAside(client, folder, name, tag);
    await _notes.begin(
      tag,
      kind: LeftoverKind.archive,
      fs: folder,
      path: name,
      old: old.aside,
    );
    if (await old.take()) return old;
    await _notes.end(tag);
    return null;
  }

  Future<String?> _lost(ExtractedNames? names, String dest) async {
    if (names == null) return null;
    final ignoresCase =
        names.alike.isNotEmpty &&
        await _ref
            .read(fileOpsProvider)
            .ignoresCase(Remote(name: dest, type: '', fs: dest));
    return names.outcome(ignoresCase: ignoresCase);
  }

  /// Whether listing [source] first costs little: a zip has its index at the
  /// end, and another archive on a disk here is read fast when it is not too
  /// big. A tar has no index, so for a cloud one a list is the whole download.
  Future<bool> _cheapToList(String source, int maxBytes) async {
    if (source.toLowerCase().endsWith('.zip')) return true;
    try {
      final file = await FileStat.stat(source);
      return file.type == FileSystemEntityType.file && file.size <= maxBytes;
    } on FileSystemException {
      return false;
    }
  }

  /// What is wrong with what would be unpacked, and how many bytes that is.
  /// It refuses only for what it saw: what cannot be looked at in time is
  /// unpacked without this check, and rclone itself keeps names inside the
  /// folder.
  Future<({String? problem, int? bytes})> _checkExtractNames(
    ArchiveCommand cmd,
    String binary,
    RcloneClient? client, {
    required bool replaces,
  }) async {
    const unchecked = (problem: null, bytes: null);
    final limits = _ref.read(archiveCheckLimitsProvider);
    if (!await _cheapToList(cmd.sourceLabel, limits.listedBytes)) {
      return unchecked;
    }
    final inventory = ArchiveInventory(
      freeBytes: await _spaceFor(client, cmd.destLabel, limits.time),
      appends: ArchiveInventory.isTar(cmd.sourceLabel),
    );
    try {
      await _readList(
        buildArchiveCommand(op: ArchiveOp.list, source: cmd.sourceLabel),
        inventory.read,
        binary: binary,
        stopWhen: () => inventory.over,
        limit: limits.time,
      );
    } on ArchiveError {
      // Extracting says what is wrong with an archive that cannot be read.
      if (inventory.problem == null) return unchecked;
    }
    if (inventory.problem case final problem?) {
      return (problem: problem, bytes: null);
    }
    if (inventory.unreadable) return unchecked;
    var existing = const <RcloneFile>[];
    var ignoresCase = false;
    try {
      if (replaces && client != null) {
        existing =
            await RcApi(client).operations
                .listOrNull(
                  cmd.destLabel,
                  '',
                  opt: const {
                    'recurse': true,
                    'noModTime': true,
                    'noMimeType': true,
                  },
                )
                .timeout(limits.time) ??
            const [];
      }
      final remote = Remote(name: '', type: '', fs: cmd.destLabel);
      ignoresCase = await _ref
          .read(fileOpsProvider)
          .ignoresCase(remote)
          .timeout(limits.time);
    } on RcloneException {
      // The names in the archive are still checked among themselves.
    } on TimeoutException {
      // The same.
    }
    return (
      problem: inventory.checkNames(
        existing: existing.map((entry) => entry.path),
        ignoreCase: ignoresCase,
      ),
      bytes: inventory.bytes,
    );
  }

  Future<int?> _spaceFor(
    RcloneClient? client,
    String dest,
    Duration limit,
  ) async {
    if (client == null) return null;
    final ops = RcApi(client).operations;
    final parent = splitPlace(dest).folder;
    for (final fs in {dest, if (parent.isNotEmpty) parent}) {
      try {
        final free = (await ops.about(fs).timeout(limit))['free'];
        if (free is int && free >= 0) return free;
      } on RcloneException {
        // Some backends do not report free space, and the destination may be new.
      } on TimeoutException {
        return null;
      }
    }
    return null;
  }

  /// Largest number of `archive list` lines kept in memory / rendered — a
  /// pathological archive (millions of entries) would otherwise buffer hundreds of
  /// MB and freeze the text layout. Beyond this we stop accumulating and note it.
  static const int _listCap = 5000;

  /// One-shot `archive list` — returns the archive's contents listing (capped).
  /// Uses [Process.start] (not [Process.run]) so a timeout can actually KILL the
  /// child rather than orphan it holding the config + connections. Throws
  /// [ArchiveError] on a missing binary, timeout, or non-zero exit.
  Future<String> listContents(ArchiveCommand cmd) async {
    final lines = <String>[];
    var truncated = false;
    await _readList(cmd, (line) {
      if (lines.length < _listCap) {
        lines.add(line);
      } else {
        truncated = true;
      }
    });
    final out = lines.join('\n');
    return truncated ? '$out\n… (truncated at $_listCap entries)' : out;
  }

  Future<void> _readList(
    ArchiveCommand cmd,
    void Function(String) onLine, {
    String? binary,
    bool Function()? stopWhen,
    Duration limit = const Duration(seconds: 60),
  }) async {
    if (!subprocessAllowedHere) {
      throw const ArchiveError('Archives are not available in this build.');
    }
    final rclone = binary ?? await _rclone();
    if (rclone == null) {
      throw const ArchiveError('The rclone engine binary was not found.');
    }
    final args = <String>[...cmd.args, ..._configArgs()];
    final Process proc;
    try {
      // Right before the start, with nothing waited for in between.
      if (!await BetaEngines.mayStart(rclone)) {
        throw const ArchiveError(kEngineChanged);
      }
      proc = await Process.start(
        rclone,
        args,
        runInShell: false,
        environment: _env(),
      );
    } catch (e) {
      throw ArchiveError('$e');
    }
    WindowsChildJob.adopt(proc.pid);
    final err = StringBuffer();
    final outDone = proc.stdout
        .transform(const Utf8Decoder(allowMalformed: true))
        .transform(const LineSplitter())
        .forEach((line) {
          onLine(line);
          if (stopWhen?.call() ?? false) proc.kill();
        });
    final errDone = proc.stderr
        .transform(const Utf8Decoder(allowMalformed: true))
        .forEach(err.write);
    final int code;
    try {
      code = await proc.exitCode.timeout(limit);
    } on TimeoutException {
      proc.kill();
      throw const ArchiveError('Listing the archive timed out.');
    }
    await outDone.catchError((_) {});
    await errDone.catchError((_) {});
    if (code != 0 && !(stopWhen?.call() ?? false)) {
      final e = err.toString().trim();
      throw ArchiveError(
        e.isEmpty ? 'rclone exited with code $code' : e.split('\n').last,
      );
    }
  }
}

/// A new folder [name] in the folder [into], for what is extracted.
class _Unpacking {
  const _Unpacking(this.into, this.name, this.aside);
  final Remote into;
  final String name;

  /// Where what is replaced goes meanwhile. Null where the engine writes over
  /// it instead of deleting it first.
  final String? aside;

  String get fs => folderFs(into, name);
}

/// How far the check before unpacking goes: the largest archive other than a
/// zip that is listed, and how long one look may take. A list of 1 GiB takes a
/// second or two from a fast disk and about ten from one that reads 100 MB a
/// second.
typedef ArchiveCheckLimits = ({int listedBytes, Duration time});

final archiveCheckLimitsProvider = Provider<ArchiveCheckLimits>(
  (_) => (listedBytes: 1 << 30, time: const Duration(seconds: 20)),
);

final archiveServiceProvider = Provider<ArchiveService>(
  (ref) => ArchiveService(ref),
);

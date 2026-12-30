/// Lists folders for the column view: a few at a time, the one just clicked
/// first, and stopped for real when nobody wants the answer any more.
library;

import 'dart:async';

import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../rclone/models/remote.dart';
import 'browse_listing.dart';
import 'closed_folder.dart';
import 'engine_controller.dart';
import 'folder_preview.dart';
import 'hidden_files.dart';
import 'startup_browsing.dart';
import 'undecryptable_names.dart';
import 'windows_disks.dart';

/// The stats group of every column listing. rclone makes a group for each
/// background job without one and keeps only the newest thousand, so browsing
/// through a thousand folders would drop the numbers of a running transfer.
const String kColumnListingGroup = 'airclone-columns';

/// How long a stopped listing may keep its place before the next one starts
/// anyway. Some providers finish a request they were asked to give up.
const Duration kStopGrace = Duration(milliseconds: 500);

/// How long to go on asking whether a stopped listing has ended.
const Duration _kStopWatch = Duration(minutes: 1);

/// Why a folder is being listed; the first one goes first.
enum ListRank {
  /// The user just opened it.
  clicked,

  /// A folder above the open one that came into view.
  parent,

  /// Its rows are on screen and only being checked.
  refresh,

  /// Its tab is not in front.
  background,
}

/// One folder somebody wants listed. Exactly one of the two callbacks runs, or
/// neither when it is cancelled first.
class ListTicket {
  ListTicket._(
    this.remote,
    this.folder,
    this._wanted,
    this._background,
    this._number,
    this._onDone,
    this._onFailed,
  );

  final Remote remote;
  final String folder;
  final int _number;
  final void Function(List<RcloneFile> files, int hidden) _onDone;
  final void Function(String message) _onFailed;

  ListRank _wanted;
  bool _background;
  _Run? _run;
  bool _readingDevice = false;

  /// The names Windows hides in the folder, once it is listed. Null when there
  /// was nothing to ask.
  Set<String>? flagged;

  ListRank get rank => _background ? ListRank.background : _wanted;

  /// Whether the engine is working on it. What it answers may be older than
  /// anything that happened since.
  bool get running => _run != null || _readingDevice;

  bool get _crypt => remote.type == 'crypt';
}

/// One attempt at a ticket. It outlives the ticket's interest in it until the
/// engine has let go of the job.
class _Run {
  _Run(this.ticket, this.client);

  final ListTicket ticket;
  final RcloneClient client;
  int? job;
  bool stopped = false;
  bool abandoned = false;
  bool lost = false;
  Timer? grace;

  Timer? _nap;
  Completer<void>? _asleep;

  Future<void> nap(Duration time) {
    final asleep = _asleep = Completer<void>();
    _nap = Timer(time, wake);
    return asleep.future;
  }

  void wake() {
    _nap?.cancel();
    final asleep = _asleep;
    _asleep = null;
    asleep?.complete();
  }
}

/// Somebody who keeps listings in memory; see [ColumnLister.trim].
abstract interface class ListingKeeper {
  /// Every folder kept, with its number of rows. [spare] when it is not on
  /// screen, and [used] is the [ColumnLister.tick] of when it last was.
  Iterable<({String folder, int rows, bool spare, int used})> get kept;

  void forget(String folder);
}

/// The listings of one window. All its panes and tabs share it, so the limits
/// hold for the window and not for each of them.
class ColumnLister {
  ColumnLister({
    required this._client,
    this.places = 2,
    this.maxRows = 50000,
    this.onListed,
    this.flagsOf,
    this.closed = const ClosedFolderCheck(on: false),
    this.failure,
    this.listDevice,
  });

  final RcloneClient? Function() _client;

  /// The engine a column can ask for a background date job.
  RcloneClient? get currentClient => _client();
  final Future<List<RcloneFile>>? Function(Remote, String)? listDevice;

  /// How many listings run at once.
  final int places;

  /// How many rows stay in memory before the oldest folders go. Folders on
  /// screen always stay.
  final int maxRows;

  /// Told about every listing that arrived.
  final void Function(Remote remote, String folder, List<RcloneFile> files)?
  onListed;

  /// Asks which names Windows hides in a folder, along with its listing. Null
  /// when there is nothing to ask.
  final Future<Set<String>?>? Function(Remote remote, String folder)? flagsOf;

  /// Tells a folder that macOS keeps closed from an empty one.
  final ClosedFolderCheck closed;

  /// What to say of a listing that failed. Without it, what the engine said.
  final String Function(Remote remote, Object error)? failure;

  final _waiting = <ListTicket>[];

  /// The runs that hold a place, stopped ones included.
  final _runs = <_Run>[];
  int _deviceReads = 0;

  /// Stopped crypt listings the engine may still be working on. Their notices
  /// about unreadable names would be counted for another folder.
  final _strays = <_Run>{};

  final _keepers = <ListingKeeper>{};
  int _numbers = 0;
  int _ticks = 0;
  bool _pumpQueued = false;
  bool _disposed = false;

  ListTicket ask(
    Remote remote,
    String folder, {
    required ListRank rank,
    bool background = false,
    required void Function(List<RcloneFile> files, int hidden) onDone,
    required void Function(String message) onFailed,
  }) {
    final ticket = ListTicket._(
      remote,
      folder,
      rank,
      background,
      _numbers++,
      onDone,
      onFailed,
    );
    _waiting.add(ticket);
    _queuePump();
    return ticket;
  }

  void change(ListTicket ticket, {ListRank? rank, bool? background}) {
    ticket
      .._wanted = rank ?? ticket._wanted
      .._background = background ?? ticket._background;
    _queuePump();
  }

  /// Nobody wants [ticket] any more: it leaves the queue, or its job is stopped.
  void cancel(ListTicket ticket) {
    _waiting.remove(ticket);
    ticket._readingDevice = false;
    final run = ticket._run;
    ticket._run = null;
    if (run != null) _stop(run);
    _queuePump();
  }

  /// Decided a moment later, so that a click which drops one listing and asks
  /// for another is looked at as a whole.
  void _queuePump() {
    if (_pumpQueued || _disposed) return;
    _pumpQueued = true;
    scheduleMicrotask(() {
      _pumpQueued = false;
      if (!_disposed) _pump();
    });
  }

  static int _order(ListTicket a, ListTicket b) {
    final byRank = a.rank.index.compareTo(b.rank.index);
    if (byRank != 0) return byRank;
    // Deepest first, then in the order they were asked for.
    final byDepth = _depth(b.folder).compareTo(_depth(a.folder));
    return byDepth != 0 ? byDepth : a._number.compareTo(b._number);
  }

  static int _depth(String folder) =>
      folder.isEmpty ? 0 : '/'.allMatches(folder).length + 1;

  void _pump() {
    // Places that a stopped run is about to give back.
    var coming = _runs.where((r) => r.stopped).length;
    for (final ticket in [..._waiting]..sort(_order)) {
      if (!_waiting.contains(ticket)) continue;
      // rclone reports unreadable names without saying in which folder, so
      // only one crypt listing runs at a time.
      final inTheWay = ticket._crypt
          ? _runs.where((r) => r.ticket._crypt).firstOrNull
          : null;
      if (inTheWay != null) {
        if (!inTheWay.stopped && _mayReplace(ticket, inTheWay)) {
          _putBack(inTheWay);
        }
        continue;
      }
      if (_runs.length + _deviceReads < places) {
        _waiting.remove(ticket);
        unawaited(_start(ticket));
        continue;
      }
      if (coming > 0) {
        coming--;
        continue;
      }
      _Run? victim;
      for (final run in _runs) {
        if (run.stopped || !_mayReplace(ticket, run)) continue;
        if (victim == null || _order(run.ticket, victim.ticket) > 0) {
          victim = run;
        }
      }
      if (victim != null) _putBack(victim);
    }
  }

  /// Only a click stops something else that is still wanted.
  bool _mayReplace(ListTicket ticket, _Run run) =>
      ticket.rank == ListRank.clicked &&
      run.ticket.rank.index > ticket.rank.index;

  void _putBack(_Run run) {
    run.ticket._run = null;
    _waiting.add(run.ticket);
    _stop(run);
  }

  Future<void> _start(ListTicket ticket) async {
    final client = _client();
    if (client == null) {
      final listing = listDevice?.call(ticket.remote, ticket.folder);
      if (listing == null) {
        ticket._onFailed('Engine not ready');
      } else {
        await _startDeviceRead(ticket, listing);
      }
      return;
    }
    final run = ticket._run = _Run(ticket, client);
    _runs.add(run);
    final countable = _strays.isEmpty;
    final before = undecryptableNameCount;
    List<RcloneFile>? files;
    // An answer without a list is not an empty folder.
    var error = 'The answer held no list of files.';
    final flags = flagsOf?.call(ticket.remote, ticket.folder);
    try {
      files = await _list(run);
      // Both, or a hidden file is on screen for a moment and can be selected.
      if (files != null) ticket.flagged = await flags;
    } catch (e) {
      error = failure?.call(ticket.remote, e) ?? '$e';
      if (!run.stopped) unawaited(_stopJob(run));
    }
    run.grace?.cancel();
    _runs.remove(run);
    if (!run.lost) _strays.remove(run);
    if (_disposed) return;
    _queuePump();
    if (run.stopped) return;
    ticket._run = null;
    if (files == null) {
      ticket._onFailed(error);
      return;
    }
    final hidden = countable
        ? hiddenForBackend(ticket.remote.type, before, undecryptableNameCount)
        : 0;
    onListed?.call(ticket.remote, ticket.folder, files);
    ticket._onDone(files, hidden);
  }

  Future<void> _startDeviceRead(
    ListTicket ticket,
    Future<List<RcloneFile>> listing,
  ) async {
    _deviceReads++;
    ticket._readingDevice = true;
    try {
      final flags = flagsOf?.call(ticket.remote, ticket.folder);
      final files = await listing;
      final flagged = await flags;
      if (_disposed || !ticket._readingDevice) return;
      ticket
        .._readingDevice = false
        ..flagged = flagged;
      ticket._onDone(files, 0);
    } catch (error) {
      if (_disposed || !ticket._readingDevice) return;
      ticket._readingDevice = false;
      ticket._onFailed(failure?.call(ticket.remote, error) ?? '$error');
    } finally {
      _deviceReads--;
      _queuePump();
    }
  }

  Future<List<RcloneFile>?> _list(_Run run) async {
    final ListTicket(:remote, :folder) = run.ticket;
    final api = RcApi(run.client);
    // Quick, and the Web UI adds its online-only marks to this form only.
    if (remote.isLocal || remote.type == 'local') {
      return closed.check(
        remote.fs,
        folder,
        api.operations.listOrNull(remote.listFs, folder, opt: browseListOpt()),
        (files) => files != null && files.isEmpty,
      );
    }
    final started = await api.operations.listAsync(
      browseListFs(remote),
      folder,
      opt: browseListOpt(),
      extra: const {'_group': kColumnListingGroup},
    );
    final job = (started['jobid'] as num?)?.toInt();
    if (job == null) return RcOperations.parseList(started);
    run.job = job;
    // Stopped before there was a job to stop.
    if (run.stopped) unawaited(_stopJob(run));

    const first = Duration(milliseconds: 50);
    var wait = first;
    var slowest = const Duration(milliseconds: 400);
    var sinceStop = Duration.zero;
    var knewStopped = false;
    while (true) {
      await run.nap(wait);
      if (run.abandoned) return null;
      final status = await api.job.status(job);
      if (status['finished'] == true) {
        run.job = null;
        if (status['success'] != true) {
          final error = '${status['error'] ?? ''}';
          throw RcloneException(
            'operations/list',
            error.isEmpty ? 'failed' : error,
          );
        }
        final output = status['output'];
        return output is Map
            ? RcOperations.parseList(output.cast<String, dynamic>())
            : null;
      }
      if (run.stopped) {
        if (!knewStopped) {
          knewStopped = true;
          wait = first;
          slowest = const Duration(seconds: 2);
          continue;
        }
        sinceStop += wait;
        if (sinceStop > _kStopWatch) {
          run.lost = true;
          return null;
        }
      }
      wait = wait * 2 > slowest ? slowest : wait * 2;
    }
  }

  void _stop(_Run run) {
    if (run.stopped) return;
    run.stopped = true;
    unawaited(_stopJob(run));
    run.grace = Timer(kStopGrace, () {
      _runs.remove(run);
      if (run.ticket._crypt) _strays.add(run);
      _queuePump();
    });
    run.wake();
  }

  static Future<void> _stopJob(_Run run) async {
    final job = run.job;
    if (job == null) return;
    try {
      await RcApi(run.client).job.stop(job);
    } catch (_) {
      // It ended by itself, or its engine is gone.
    }
  }

  // ── memory ─────────────────────────────────────────────────────────────────

  void addKeeper(ListingKeeper keeper) => _keepers.add(keeper);
  void removeKeeper(ListingKeeper keeper) => _keepers.remove(keeper);

  /// A number that grows, to tell which folder was looked at last.
  int tick() => ++_ticks;

  /// Forget the folders looked at longest ago until [maxRows] is kept to.
  void trim() {
    var rows = 0;
    final spare = <(ListingKeeper, String, int, int)>[];
    for (final keeper in _keepers) {
      for (final k in keeper.kept) {
        rows += k.rows;
        if (k.spare) spare.add((keeper, k.folder, k.rows, k.used));
      }
    }
    if (rows <= maxRows) return;
    spare.sort((a, b) => a.$4.compareTo(b.$4));
    for (final (keeper, folder, count, _) in spare) {
      if (rows <= maxRows) return;
      keeper.forget(folder);
      rows -= count;
    }
  }

  void dispose() {
    _disposed = true;
    _waiting.clear();
    for (final run in {..._runs, ..._strays}) {
      run.grace?.cancel();
      if (!run.stopped) {
        run.stopped = true;
        unawaited(_stopJob(run));
      }
      run
        ..abandoned = true
        ..wake();
    }
  }
}

/// The lister of this window.
final columnListerProvider = Provider<ColumnLister>((ref) {
  final lister = ColumnLister(
    client: () => ref.read(engineControllerProvider).client,
    listDevice: listBeforeEngine,
    onListed: (remote, folder, files) => ref
        .read(folderPreviewServiceProvider)
        .folderListed(remote, folder, files),
    flagsOf: (remote, folder) =>
        ref.read(hiddenModeProvider) == HiddenMode.ignore
        ? null
        : readHiddenFlags(ref.read(hiddenFlagsProvider), remote, [
            folder,
          ])?.then((found) => found[folder]),
    closed: ref.read(closedFolderCheckProvider),
    failure: (remote, error) => listingFailure(ref, remote, error),
  );
  ref.onDispose(lister.dispose);
  return lister;
});

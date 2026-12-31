import 'dart:async';

import '../../state/display_name.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/models/job.dart';
import '../../rclone/models/remote.dart';
import '../../state/browser_controller.dart';
import '../../state/engine_controller.dart';
import '../../state/explorer_places.dart';
import '../../state/hidden_files.dart';
import '../../state/jobs_controller.dart';
import '../../state/listing_error.dart';
import '../../state/name_order.dart';
import '../../state/remotes_provider.dart';
import '../../state/side_bar_order.dart';
import '../../state/side_tree_memory.dart';
import '../../state/windows_disks.dart';
import '../layout_kit/cloud_tree.dart';
import '../layout_kit/places.dart';
import '../layout_kit/side_list.dart';

/// What is unfolded in the navigation pane, and the folders known so far.
@immutable
class ExplorerNavTree {
  const ExplorerNavTree({
    this.open = const {pinsHead, explorerHead, pcHead, cloudHead},
    this.folders = const {},
    this.hidden = const {},
    this.leavesOut = false,
    this.loading = const {},
    this.failed = const {},
  });

  static const pinsHead = 'head:pins';
  static const explorerHead = 'head:explorer';
  static const pcHead = 'head:pc';
  static const cloudHead = 'head:cloud';

  /// What is open when Airclone is new. The other two can be long, and their
  /// folders are on the start page or in the file manager as well.
  static const openAtFirst = {pinsHead, cloudHead};

  static bool isHead(String id) => id.startsWith('head:');

  /// Ids of unfolded rows. The same folder can be on two rows (a pin, and the
  /// disk it is on), which fold separately.
  final Set<String> open;

  /// The names of the folders in a folder, by [placeKey].
  final Map<String, List<String>> folders;

  /// Those of [folders] that are hidden items.
  final Map<String, Set<String>> hidden;

  /// Hidden items are not listed.
  final bool leavesOut;

  /// The folders in the one at [address] that have a row, or null when they are
  /// not known.
  List<String>? shownIn(String address) {
    final names = folders[address];
    final not = hidden[address] ?? const {};
    if (names == null || !leavesOut || not.isEmpty) return names;
    return [
      for (final n in names)
        if (!not.contains(n)) n,
    ];
  }

  /// Being listed, or waiting for its turn.
  final Set<String> loading;

  /// Could not be listed, and why.
  final Map<String, String> failed;

  ExplorerNavTree copyWith({
    Set<String>? open,
    Map<String, List<String>>? folders,
    Map<String, Set<String>>? hidden,
    bool? leavesOut,
    Set<String>? loading,
    Map<String, String>? failed,
  }) => ExplorerNavTree(
    open: open ?? this.open,
    folders: folders ?? this.folders,
    hidden: hidden ?? this.hidden,
    leavesOut: leavesOut ?? this.leavesOut,
    loading: loading ?? this.loading,
    failed: failed ?? this.failed,
  );
}

/// Lists folders for the navigation pane, and only those somebody unfolds.
///
/// A remote is asked for one folder at a time. Folding a row again takes it out
/// of the queue; the engine has no way to stop a listing it has started, so
/// that answer is kept for next time instead. What is known stays until the
/// folder is seen to have changed, by a pane that lists it or by [folderChanged].
class ExplorerNavTreeController extends Notifier<ExplorerNavTree> {
  /// A listing that never answers must not block its remote for good.
  static const patience = Duration(seconds: 60);

  /// The same for a folder that nobody asked for, which holds up the others.
  static const quietPatience = Duration(seconds: 20);

  final _queues = <String, List<_Ask>>{};
  final _busy = <String, _Ask>{};

  /// Folders that running transfers write to.
  final _coming = <(Remote, String)>{};

  /// Folders that were listed by a layout that does not ask Windows what is
  /// hidden in them.
  final _unasked = <String, (Remote, String)>{};

  @override
  ExplorerNavTree build() {
    ref.onDispose(() {
      _queues.clear();
      _busy.clear();
    });
    ref.listen(hiddenModeProvider, (_, mode) {
      state = state.copyWith(leavesOut: mode == HiddenMode.leaveOut);
      if (mode == HiddenMode.ignore) return;
      final again = _unasked.values.toList();
      _unasked.clear();
      for (final (remote, path) in again) {
        folderChanged(remote, path);
      }
    });
    ref.listen(browserAProvider, _paneChanged);
    ref.listen(browserBProvider, _paneChanged);
    ref.listen(jobsControllerProvider, _jobsChanged);
    ref.listen(windowsDisksProvider, (was, now) {
      _disksGone(disksLost(was ?? '', now));
    });
    ref.listen(
      engineControllerProvider.select((e) => e.client),
      (_, _) => _engineChanged(),
    );
    ref.listen(remotesProvider, (was, next) {
      if (!next.hasValue || next.isLoading) return;
      _remotesChanged(next.requireValue);
      _forgetRemoved(was?.valueOrNull, next.requireValue);
    });
    // Only when it is read after the tree was built.
    ref.listen(sideTreeMemoryProvider, (was, now) {
      if (_remembering || was == null) return;
      state = state.copyWith(
        open: {..._asLeft(now), ...state.open.difference(_asLeft(was))},
      );
    });
    return ExplorerNavTree(
      open: _asLeft(ref.read(sideTreeMemoryProvider)),
      leavesOut: ref.read(hiddenModeProvider) == HiddenMode.leaveOut,
    );
  }

  /// This class is the one that writes to the memory now.
  bool _remembering = false;

  static Set<String> _asLeft(SideTreeMemory memory) => {
    for (final id in const ExplorerNavTree().open)
      if (memory.groups[id] ?? ExplorerNavTree.openAtFirst.contains(id)) id,
    ...memory.rows,
  };

  // ── folding ────────────────────────────────────────────────────────────────

  /// Unfold row [id]. A row for a folder ([place]) is listed when it has to be.
  void expand(String id, [KitPlace? place]) {
    state = state.copyWith(open: {...state.open, id});
    _remember(id, true, place);
    if (place != null && !state.folders.containsKey(place.address)) {
      _ask(place.remote, place.path);
    }
  }

  /// Unfold row [id] because the app wants to show something in it: a folder
  /// that was open last time, or the one that is open now. Nobody asked for
  /// that, so it is not remembered, and a folder that cannot be listed folds
  /// again without a word.
  void unfoldQuietly(String id, [KitPlace? place]) {
    if (!state.open.contains(id)) {
      state = state.copyWith(open: {...state.open, id});
    }
    if (place != null && !state.folders.containsKey(place.address)) {
      _ask(place.remote, place.path, quietly: true);
    }
  }

  /// Something is being listed that nobody waits for. There is only one at a
  /// time, so a start with many open folders does not flood the clouds.
  bool get busyQuietly =>
      _busy.values.any((a) => a.quiet) ||
      _queues.values.any((q) => q.any((a) => a.quiet));

  void collapse(String id, [KitPlace? place]) {
    state = state.copyWith(open: {...state.open}..remove(id));
    _remember(id, false, place);
    if (place == null) return;
    final address = place.address;
    // Another row may still be waiting for the same folder.
    if (state.open.any((o) => o.endsWith('|$address'))) return;
    _drop((a) => a.address == address);
  }

  void _remember(String id, bool open, KitPlace? place) {
    // A server of Quick Connect leaves no trace.
    if (place?.remote.temporary ?? false) return;
    _remembering = true;
    final memory = ref.read(sideTreeMemoryProvider.notifier);
    ExplorerNavTree.isHead(id) ? memory.group(id, open) : memory.row(id, open);
    _remembering = false;
  }

  /// Try a folder again that could not be listed.
  void retry(KitPlace place) => _ask(place.remote, place.path);

  /// Stop asking for anything that has not been asked for yet, and fold those
  /// rows. For when the pane is hidden.
  void cancelWaiting() {
    final waiting = {
      for (final q in _queues.values)
        for (final a in q) a.address,
    };
    if (waiting.isEmpty) return;
    _drop((_) => true);
    state = state.copyWith(
      open: {
        for (final id in state.open)
          if (!waiting.any((a) => id.endsWith('|$a'))) id,
      },
    );
  }

  // ── changes ────────────────────────────────────────────────────────────────

  /// Something was added, renamed or removed in [path]. A folder that is on
  /// screen is listed again; the old names stay until the answer is there.
  void folderChanged(Remote remote, String path) {
    final address = placeKey(remote, path);
    if (!state.folders.containsKey(address)) return;
    if (state.open.any((o) => o.endsWith('|$address'))) {
      _ask(remote, path);
    } else {
      state = state.copyWith(folders: {...state.folders}..remove(address));
    }
  }

  /// Transfers into [path] have started: look again when they are done.
  void changesComing(Remote remote, String path) => _coming.add((remote, path));

  void _jobsChanged(List<Job>? before, List<Job> now) {
    if (_coming.isEmpty) return;
    final was = {for (final j in before ?? const <Job>[]) j.id: j.status};
    bool going(JobStatus? s) => s == JobStatus.running || s == JobStatus.queued;
    if (!now.any((j) => !going(j.status) && going(was[j.id]))) return;
    final places = _coming.toList();
    if (!now.any((j) => going(j.status))) _coming.clear();
    for (final (remote, path) in places) {
      folderChanged(remote, path);
    }
  }

  /// A pane that lists a folder answers for this one too.
  void _paneChanged(BrowserState? before, BrowserState now) {
    final remote = now.remote;
    if (remote == null || now.loading) return;
    final error = now.error;
    if (error != null) {
      if (before?.error != error && looksLikeMissingFolder(error)) {
        _gone(placeKey(remote, now.path));
      }
      return;
    }
    final flags = now.hidden.flagged[now.path];
    if (identical(before?.entries, now.entries) &&
        identical(before?.hidden.flagged[now.path], flags)) {
      return;
    }
    // A tab that has not been listed yet looks empty too.
    final here = before?.remote == remote && before?.path == now.path;
    if (now.entries.isEmpty &&
        !(here && (before!.loading || before.entries.isNotEmpty))) {
      return;
    }
    if (now.isBigFolderIncomplete) return;
    _keep(remote, now.path, now.entries, flags);
  }

  /// Another disk can get the letter, so nothing known of the last one stays and
  /// its rows are folded.
  void _disksGone(Set<String> letters) {
    if (letters.isEmpty) return;
    final roots = {for (final l in letters) '${l.toLowerCase()}:'};
    bool on(String address) => roots.any((r) => placeIsWithin(address, r));
    _drop((a) => on(a.address));
    state = state.copyWith(
      open: {
        for (final id in state.open)
          if (!on(id.split('|').last)) id,
      },
      folders: {
        for (final MapEntry(:key, :value) in state.folders.entries)
          if (!on(key)) key: value,
      },
      failed: {
        for (final MapEntry(:key, :value) in state.failed.entries)
          if (!on(key)) key: value,
      },
    );
  }

  void _engineChanged() {
    _queues.clear();
    _busy.clear();
    state = state.copyWith(loading: const {}, failed: const {});
  }

  void _remotesChanged(List<Remote> remotes) {
    final roots = {for (final r in remotes) placeKey(r, '')};
    bool keep(String address) =>
        !address.startsWith('@') || roots.any((r) => placeIsWithin(address, r));
    state = state.copyWith(
      folders: {
        for (final MapEntry(:key, :value) in state.folders.entries)
          if (keep(key)) key: value,
      },
      // It may have been signed in to again.
      failed: {
        for (final MapEntry(:key, :value) in state.failed.entries)
          if (!key.startsWith('@')) key: value,
      },
    );
  }

  /// Clouds that were there and are not any more. Of an empty list nothing is
  /// forgotten: that is also how another or a broken config looks.
  void _forgetRemoved(List<Remote>? was, List<Remote> now) {
    if (was == null || now.isEmpty) return;
    final there = {for (final r in now) placeKey(r, '')};
    final gone = {
      for (final r in was)
        if (!r.isLocal && !there.contains(placeKey(r, ''))) placeKey(r, ''),
    };
    if (gone.isEmpty) return;
    bool of(String id) =>
        gone.any((root) => placeIsWithin(id.split('|').last, root));
    state = state.copyWith(
      open: {
        for (final id in state.open)
          if (!of(id)) id,
      },
    );
    _remembering = true;
    ref.read(sideTreeMemoryProvider.notifier).forget(of);
    _remembering = false;
  }

  void _gone(String address) {
    if (!state.folders.keys.any((k) => placeIsWithin(k, address))) return;
    state = state.copyWith(
      folders: {
        for (final MapEntry(:key, :value) in state.folders.entries)
          if (!placeIsWithin(key, address)) key: value,
      },
    );
  }

  // ── listing ────────────────────────────────────────────────────────────────

  void _ask(Remote remote, String path, {bool quietly = false}) {
    final ask = _Ask(remote, path, quiet: quietly);
    if (state.loading.contains(ask.address)) {
      // Now somebody does wait for it.
      if (!quietly) {
        for (final a in [
          ..._busy.values,
          for (final q in _queues.values) ...q,
        ]) {
          if (a.address == ask.address) a.quiet = false;
        }
      }
      return;
    }
    state = state.copyWith(
      loading: {...state.loading, ask.address},
      failed: {...state.failed}..remove(ask.address),
    );
    (_queues[remote.fs] ??= []).add(ask);
    _next(remote.fs);
  }

  void _drop(bool Function(_Ask) which) {
    final gone = <String>{};
    for (final q in _queues.values) {
      q.removeWhere((a) {
        if (!which(a)) return false;
        gone.add(a.address);
        return true;
      });
    }
    if (gone.isEmpty) return;
    state = state.copyWith(loading: state.loading.difference(gone));
  }

  Future<void> _next(String fs) async {
    final queue = _queues[fs];
    if (_busy.containsKey(fs) || queue == null || queue.isEmpty) return;
    final ask = _busy[fs] = queue.removeAt(0);
    List<RcloneFile>? found;
    Set<String>? flags;
    var problem = 'Engine not ready';
    try {
      final client = ref.read(engineControllerProvider).client;
      if (client != null) {
        final hidden = ref.read(hiddenModeProvider) == HiddenMode.ignore
            ? null
            : readHiddenFlags(ref.read(hiddenFlagsProvider), ask.remote, [
                ask.path,
              ]);
        found = await RcApi(client).operations
            .list(
              ask.remote.listFs,
              ask.path,
              opt: const {
                'dirsOnly': true,
                'noModTime': true,
                'noMimeType': true,
              },
            )
            .timeout(ask.quiet ? quietPatience : patience);
        flags = (await hidden?.timeout(
          patience,
          onTimeout: () => const {},
        ))?[ask.path];
      }
    } catch (e) {
      problem = '$e';
    }
    // The engine was replaced meanwhile, or the app is closing.
    if (!identical(_busy[fs], ask)) return;
    _busy.remove(fs);
    final folds = found == null && ask.quiet;
    state = state.copyWith(
      loading: {...state.loading}..remove(ask.address),
      failed: found != null || folds
          ? null
          : {...state.failed, ask.address: problem},
      open: !folds
          ? null
          : {
              for (final id in state.open)
                if (!id.endsWith('|${ask.address}')) id,
            },
    );
    if (found != null) _keep(ask.remote, ask.path, found, flags);
    unawaited(_next(fs));
  }

  /// [flags]: what Windows hides in there, when it was asked.
  void _keep(
    Remote remote,
    String path,
    List<RcloneFile> entries,
    Set<String>? flags,
  ) {
    final address = placeKey(remote, path);
    final names = sortedByName([
      for (final e in entries)
        if (e.isDir) e.name,
    ], (n) => n);
    final unasked = flags == null && isWindowsDisk(remote);
    unasked ? _unasked[address] = (remote, path) : _unasked.remove(address);
    final known = HiddenItems(mode: HiddenMode.show, flagged: {path: ?flags});
    final before = state.hidden[address] ?? const <String>{};
    final hidden = {
      for (final n in names)
        if (known.holds(remote, path, n) || unasked && before.contains(n)) n,
    };
    if (listEquals(names, state.folders[address]) &&
        setEquals(hidden, before) &&
        !state.failed.containsKey(address)) {
      return;
    }
    state = state.copyWith(
      folders: {...state.folders, address: names},
      hidden: {...state.hidden, address: hidden},
      failed: {...state.failed}..remove(address),
    );
  }
}

class _Ask {
  _Ask(this.remote, this.path, {this.quiet = false})
    : address = placeKey(remote, path);
  final Remote remote;
  final String path;
  final String address;

  /// Nobody asked for it, see [ExplorerNavTreeController.unfoldQuietly].
  bool quiet;
}

/// Lives as long as the app, so hiding the pane folds nothing.
final explorerNavTreeProvider =
    NotifierProvider<ExplorerNavTreeController, ExplorerNavTree>(
      ExplorerNavTreeController.new,
    );

// ── rows ─────────────────────────────────────────────────────────────────────

enum ExplorerNavKind {
  pins,
  explorer,
  thisPc,
  cloud,
  place,

  /// A folder of clouds.
  folder,
  problem,
  addRemote,
  quickConnect,
  hint,
  divider,
}

/// One line of the navigation pane. The tree is a flat list; [depth] is data.
@immutable
class ExplorerNavItem {
  const ExplorerNavItem({
    required this.kind,
    required this.id,
    this.label = '',
    this.depth = 0,
    this.place,
    this.detail,
    this.canExpand = false,
    this.expanded = false,
    this.unlisted = false,
    this.loading = false,
    this.whole = false,
    this.group,
    this.above,
    this.below,
    this.between,
    this.folder,
  });

  final ExplorerNavKind kind;
  final String id;
  final String label;
  final int depth;

  /// The folder a click opens; for a problem, the one that failed. Null for a
  /// heading, and for a problem with the list of remotes itself.
  final KitPlace? place;

  /// The whole error, for a tooltip.
  final String? detail;
  final bool canExpand;
  final bool expanded;

  /// Open, and its folders are not known yet: it was open last time.
  final bool unlisted;
  final bool loading;

  /// The name goes on below instead of losing its middle: a remote, a disk or a
  /// pin, and not the folders in them.
  final bool whole;

  /// The group it belongs to; null for a line between two.
  final SideBarGroup? group;

  /// The gaps at its edges, and the one that all of it stands for; see
  /// [KitSideRow].
  final KitGap? above;
  final KitGap? below;
  final KitGap? between;

  /// Of a row for a folder of clouds.
  final CloudRow? folder;

  bool get isDivider => kind == ExplorerNavKind.divider;

  bool get isHeading =>
      kind == ExplorerNavKind.pins ||
      kind == ExplorerNavKind.explorer ||
      kind == ExplorerNavKind.thisPc ||
      kind == ExplorerNavKind.cloud;

  /// The keyboard goes past the others.
  bool get isStop => !isDivider && kind != ExplorerNavKind.hint;

  ExplorerNavItem _over(KitGap? below) => ExplorerNavItem(
    kind: kind,
    id: id,
    label: label,
    depth: depth,
    place: place,
    detail: detail,
    canExpand: canExpand,
    expanded: expanded,
    unlisted: unlisted,
    loading: loading,
    whole: whole,
    group: group,
    above: above,
    below: below,
    folder: folder,
  );
}

/// The rows on screen, top to bottom. [clouds] are the [remotes] in their folders. [home] is what the start page is called.
List<ExplorerNavItem> explorerNavItems({
  required ExplorerNavTree tree,
  required List<KitPlace> pins,
  required List<KitPlace> drives,
  required AsyncValue<List<KitPlace>> remotes,
  required String home,
  List<CloudRow>? clouds,
  bool quick = false,
  List<KitPlace> explorer = const [],
  List<SideBarGroup> groups = SideBarGroup.values,
  String hint = '',
  String? cloudsNote,
}) {
  final rows = <ExplorerNavItem>[];
  late SideBarGroup group;

  void add(
    String under,
    KitPlace place,
    int depth, {
    bool whole = true,
    KitGap? above,
  }) {
    final address = place.address;
    final id = '$under|$address';
    final names = tree.shownIn(address);
    final failed = tree.failed[address];
    final waiting = tree.loading.contains(address);
    // Until it is listed a folder may have others in it.
    final canExpand = names == null || names.isNotEmpty;
    final open = canExpand && tree.open.contains(id);
    final expanded = open && (names != null || (failed != null && !waiting));
    rows.add(
      ExplorerNavItem(
        kind: ExplorerNavKind.place,
        id: id,
        label: place.label,
        depth: depth,
        place: place,
        canExpand: canExpand,
        expanded: expanded,
        // Known names stay on screen while they are checked again.
        loading: open && waiting && names == null,
        unlisted: open && !waiting && names == null && failed == null,
        whole: whole,
        group: group,
        above: above,
      ),
    );
    if (!expanded) return;
    if (names == null) {
      rows.add(
        ExplorerNavItem(
          kind: ExplorerNavKind.problem,
          id: '$id|!',
          label: 'Could not load',
          detail: failed,
          depth: depth + 1,
          place: place,
          group: group,
        ),
      );
      return;
    }
    for (final name in names) {
      add(under, place.child(name), depth + 1, whole: false);
    }
  }

  /// The rows of a list with an order, and the gaps between them.
  void addAll(List<CloudRow> all, String Function(KitPlace) under) {
    for (final row in all) {
      if (row.place case final place?) {
        add(under(place), place, 1 + row.depth, above: row.above);
      } else {
        rows.add(
          ExplorerNavItem(
            kind: ExplorerNavKind.folder,
            id: 'cloud:${row.key}',
            label: displayName(row.name),
            depth: 1 + row.depth,
            canExpand: !row.empty,
            expanded: row.open && !row.empty,
            whole: true,
            group: group,
            above: row.above,
            folder: row,
          ),
        );
      }
      // What is unfolded below it ends where the next one begins.
      rows.add(rows.removeLast()._over(row.below));
    }
  }

  final firstPin = kitGapAt(SideBarList.pins, pins, 0);
  const lastPin = (list: SideBarList.pins, before: null, into: '');
  final shown = pins.isNotEmpty && tree.open.contains(ExplorerNavTree.pinsHead);

  void addPins() {
    rows.add(
      ExplorerNavItem(
        kind: ExplorerNavKind.pins,
        id: ExplorerNavTree.pinsHead,
        label: 'Quick access',
        canExpand: pins.isNotEmpty,
        expanded: shown,
        group: group,
        between: shown ? firstPin : lastPin,
        below: shown || pins.isEmpty ? null : lastPin,
      ),
    );
    if (shown) {
      addAll(placeRowsOf(SideBarList.pins, pins), (p) => 'pin:${p.address}');
    }
    if (pins.isEmpty) {
      rows.add(
        ExplorerNavItem(
          kind: ExplorerNavKind.hint,
          id: 'pins|hint',
          label: hint,
          depth: 1,
          group: group,
          between: lastPin,
          below: lastPin,
        ),
      );
    }
  }

  void addExplorer() {
    final open = tree.open.contains(ExplorerNavTree.explorerHead);
    rows.add(
      ExplorerNavItem(
        kind: ExplorerNavKind.explorer,
        id: ExplorerNavTree.explorerHead,
        label: explorerPlacesName,
        canExpand: true,
        expanded: open,
        group: group,
      ),
    );
    if (!open) return;
    final seen = <String>{};
    for (final p in explorer) {
      // A folder can be there twice: pinned, and kept by a program.
      add(seen.add(p.address) ? 'explorer' : 'explorer2', p, 1);
    }
  }

  void addComputer() {
    final pcOpen = tree.open.contains(ExplorerNavTree.pcHead);
    rows.add(
      ExplorerNavItem(
        kind: ExplorerNavKind.thisPc,
        id: ExplorerNavTree.pcHead,
        label: home,
        canExpand: drives.isNotEmpty,
        expanded: pcOpen && drives.isNotEmpty,
        group: group,
      ),
    );
    if (pcOpen) {
      for (final d in drives) {
        add('pc', d, 1);
      }
    }
  }

  void addClouds() {
    final cloudOpen = tree.open.contains(ExplorerNavTree.cloudHead);
    final known = remotes.valueOrNull;
    rows.add(
      ExplorerNavItem(
        kind: ExplorerNavKind.cloud,
        id: ExplorerNavTree.cloudHead,
        label: 'Cloud',
        canExpand: true,
        expanded: cloudOpen,
        loading: known == null && remotes.isLoading,
        group: group,
      ),
    );
    if (!cloudOpen) return;
    if (cloudsNote != null) {
      rows.add(
        ExplorerNavItem(
          kind: ExplorerNavKind.hint,
          id: 'cloud|hint',
          label: cloudsNote,
          depth: 1,
          group: group,
        ),
      );
    } else if (remotes.hasError && !remotes.isLoading) {
      rows.add(
        ExplorerNavItem(
          kind: ExplorerNavKind.problem,
          id: 'cloud|!',
          label: 'Could not load',
          detail: '${remotes.error}',
          depth: 1,
          group: group,
        ),
      );
    }
    addAll(
      clouds ?? placeRowsOf(SideBarList.clouds, known ?? const []),
      (_) => 'cloud',
    );
    rows.add(
      ExplorerNavItem(
        kind: ExplorerNavKind.addRemote,
        id: 'cloud|+',
        label: 'Add a remote',
        depth: 1,
        group: group,
      ),
    );
    if (quick) {
      rows.add(
        ExplorerNavItem(
          kind: ExplorerNavKind.quickConnect,
          id: 'cloud|quick',
          label: 'Quick Connect',
          depth: 1,
          group: group,
        ),
      );
    }
  }

  groups = [
    for (final g in groups)
      if (g != SideBarGroup.explorer || explorer.isNotEmpty) g,
  ];
  for (final (i, g) in groups.indexed) {
    if (i > 0) {
      rows.add(
        ExplorerNavItem(
          kind: ExplorerNavKind.divider,
          id: 'divider:${g.name}',
          // Next to the pins it is also for them.
          between: groups[i - 1] == SideBarGroup.pins
              ? lastPin
              : g != SideBarGroup.pins
              ? null
              : shown
              ? firstPin
              : lastPin,
        ),
      );
    }
    group = g;
    switch (g) {
      case SideBarGroup.pins:
        addPins();
      case SideBarGroup.explorer:
        addExplorer();
      case SideBarGroup.computer:
        addComputer();
      case SideBarGroup.clouds:
        addClouds();
    }
  }
  return rows;
}

/// The row for [path] on [remote] (This PC when null), or the closest folder
/// above it that is on screen. A folder on two rows is current on the one it was
/// opened from: the row [from], if it is one of them.
int explorerNavCurrent(
  List<ExplorerNavItem> items,
  Remote? remote,
  String path, {
  String? from,
}) {
  int row(String id) => items.indexWhere((e) => e.id == id);
  if (remote == null) return row(ExplorerNavTree.pcHead);
  final at = placeKey(remote, path);
  var best = -1;
  var length = -1;
  for (var i = 0; i < items.length; i++) {
    final place = items[i].place;
    if (place == null || items[i].kind != ExplorerNavKind.place) continue;
    final address = place.address;
    if (address.length < length || !placeIsWithin(at, address)) continue;
    final better =
        address.length > length ||
        items[i].id == from ||
        items[best].id != from &&
            place.remote == remote &&
            items[best].place!.remote != remote;
    if (!better) continue;
    best = i;
    length = address.length;
  }
  if (best >= 0) return best;
  // In a folder that is folded.
  best = items.indexWhere((e) => e.folder?.hides(at) ?? false);
  if (best >= 0) return best;
  return row(
    remote.isLocal ? ExplorerNavTree.pcHead : ExplorerNavTree.cloudHead,
  );
}

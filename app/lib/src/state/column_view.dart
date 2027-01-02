/// The column view: a folder in every column, each one the open row of the
/// column before it. State and behavior only, no widgets.
///
/// **Two folders matter at once, and mixing them up deletes the wrong files.**
/// With the folder `Photos/2026` selected, the *selection* is `2026`, which
/// lives in `Photos`; the *open folder* is `Photos/2026`, whose files the last
/// column shows. Delete, Rename, Copy and Info act on the selection
/// ([ColumnState.selectedRows]), and every row says which folder it lives in.
/// New Folder, Paste and Upload go to [ColumnState.openFolder]. Nothing may put
/// the open folder and a selected name together.
///
/// All folders, here and in the listings, are full paths from the remote's top.
library;

import 'dart:async';

import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/foundation.dart';

import '../rclone/models/remote.dart';
import '../ui/column_header.dart' show SortKey;
import 'file_order.dart';
import '../ui/pane_drag.dart' show joinPath;
import 'browse_listing.dart';
import 'browser_controller.dart' show kListingStopped;
import 'column_lister.dart';
import 'entry_selection.dart';
import 'list_navigation.dart';
import 'listing_error.dart';
import 'tree_state.dart';

/// How long the keyboard has to rest on a folder before it is listed, so that
/// holding Down does not ask the remote for every folder on the way.
const Duration kKeyboardListWait = Duration(milliseconds: 200);

/// The folders the columns show, from [first] to [open], which is the last one.
/// From the remote's top when [open] is not in [first].
List<String> columnFolders(String open, [String first = '']) {
  if (open == first) return [open];
  final from = isUnder(open, first) ? first : '';
  final out = [from];
  final start = from.isEmpty ? 0 : from.length + 1;
  for (var i = open.indexOf('/', start); i >= 0; i = open.indexOf('/', i + 1)) {
    out.add(open.substring(0, i));
  }
  out.add(open);
  return out;
}

/// Whether a failed listing says that this account may not look into the
/// folder. Trying again does not help then.
bool looksLikeNoAccess(String message) {
  final m = message.toLowerCase();
  return const [
    'permission denied',
    'access denied',
    'accessdenied',
    'access is denied',
    'forbidden',
    'insufficient permission',
    'insufficientfilepermissions',
  ].any(m.contains);
}

/// What is known about one folder.
@immutable
class ColumnListing {
  ColumnListing({
    required this.folder,
    this.files,
    List<RcloneFile>? rows,
    this.error,
    this.hiddenNames = 0,
    this.current = false,
  }) : rows = rows ?? files;

  final String folder;

  /// Everything in the folder, sorted. Null when it was never listed.
  final List<RcloneFile>? files;

  /// Those of [files] the column shows.
  final List<RcloneFile>? rows;

  /// Why the last listing failed. With [rows], those are from an earlier one.
  final String? error;

  /// Names a crypt remote could not read, and therefore left out.
  final int hiddenNames;

  /// False for rows from before this column was opened, and after something in
  /// the folder was changed: files may be there that are not listed here.
  final bool current;

  bool get isStale => error != null && files != null;

  /// The full path of each of [rows].
  late final List<String> paths = [
    for (final f in rows ?? const <RcloneFile>[]) joinPath(folder, f.name),
  ];

  /// Where each path is in [rows], the first time it occurs.
  late final Map<String, int> _at = () {
    final at = <String, int>{};
    for (var i = 0; i < paths.length; i++) {
      at.putIfAbsent(paths[i], () => i);
    }
    return at;
  }();

  /// The row of [path], or null when the column does not show it.
  int? rowOf(String path) => _at[path];

  /// Whether the folder [path] is in here, shown or not.
  bool hasFolder(String path) {
    // The usual case, without looking through all of a large folder.
    if (_at[path] case final i? when rows![i].isDir) return true;
    return files?.any((f) => f.isDir && joinPath(folder, f.name) == path) ??
        false;
  }

  ColumnListing _with({
    List<RcloneFile>? files,
    List<RcloneFile>? rows,
    bool? current,
  }) => ColumnListing(
    folder: folder,
    files: files ?? this.files,
    rows: rows ?? this.rows,
    error: error,
    hiddenNames: hiddenNames,
    current: current ?? this.current,
  );
}

/// One moment of a column view. Immutable.
@immutable
class ColumnState {
  ColumnState({
    String first = '',
    this.openFolder = '',
    EntrySelection? selection,
    this.listings = const {},
    this.loading = const {},
    this.entering,
  }) : selection = selection ?? EntrySelection.empty,
       folders = List.unmodifiable(columnFolders(openFolder, first));

  /// The columns, left to right.
  final List<String> folders;

  /// The folder of the first column: where the user started, which need not be
  /// the top of the remote.
  String get first => folders.first;

  /// The folder of the last column: where New Folder, Paste and Upload go.
  final String openFolder;

  /// The selected rows by full path, all in one column, and the keyboard.
  final EntrySelection selection;

  /// What is known, by folder. Also of folders that are not on screen.
  final Map<String, ColumnListing> listings;

  /// Folders whose listing is on its way.
  final Set<String> loading;

  /// The folder that Right was pressed on while it was still loading: its
  /// first row gets selected once it is there.
  final String? entering;

  /// The column the selection is in and the arrow keys work in.
  String get activeFolder =>
      selection.isEmpty ? openFolder : parentOf(selection.selected.first);

  /// The row of the column [folder] that is open in the next one, or null for
  /// the last column.
  String? openIn(String folder) {
    final i = folders.indexOf(folder);
    return i < 0 || i + 1 >= folders.length ? null : folders[i + 1];
  }

  List<RcloneFile>? rowsIn(String folder) => listings[folder]?.rows;

  bool isSelected(String path) => selection.contains(path);

  /// The selected rows, each with the folder it was listed from. Rows that are
  /// not on screen are never in here.
  List<TreeRow> get selectedRows {
    if (selection.isEmpty) return const [];
    final folder = activeFolder;
    final listing = listings[folder];
    final files = listing?.rows;
    if (listing == null || files == null) return const [];
    final depth = folders.indexOf(folder);
    return [
      for (var i = 0; i < files.length; i++)
        if (selection.contains(listing.paths[i]))
          TreeRow.entry(entry: files[i], parentPath: folder, depth: depth),
    ];
  }

  /// The names in [folder], for a check on which are taken, or null when that
  /// has to be asked of the remote: not listed, not [ColumnListing.current].
  Iterable<String>? knownNamesIn(String folder) {
    final listing = listings[folder];
    if (listing == null || !listing.current || listing.error != null) {
      return null;
    }
    return folders.contains(folder) ? listing.files?.map((f) => f.name) : null;
  }

  ColumnState _with({
    String? first,
    String? openFolder,
    EntrySelection? selection,
    Map<String, ColumnListing>? listings,
    Set<String>? loading,
    String? Function()? entering,
  }) => ColumnState(
    first: first ?? this.first,
    openFolder: openFolder ?? this.openFolder,
    selection: selection ?? this.selection,
    listings: listings ?? this.listings,
    loading: loading ?? this.loading,
    entering: entering == null ? this.entering : entering(),
  );
}

/// Puts the files of a folder in order. It leaves the list it is given alone.
typedef FileSorter = List<RcloneFile> Function(List<RcloneFile> files);

/// The folders-first name order every other view starts with.
List<RcloneFile> _byName(List<RcloneFile> files) =>
    fileOrder(files, key: SortKey.name, ascending: true);

/// The column view of one tab, on one remote.
class ColumnView implements ListingKeeper {
  /// Starts at [first] on [remote]; call [openAt] or [start] to begin. [known]
  /// are listings the caller has already.
  ColumnView(
    this._lister, {
    required this.remote,
    String first = '',
    Iterable<ColumnListing> known = const [],
    this.onChanged,
    FileSorter? order,
    bool Function(String folder, RcloneFile file)? shows,
    this.onFlagged,
    this._inFront = true,
  }) : _order = order ?? _byName,
       _shows = shows ?? _showAll,
       _state = ColumnState(
         first: first,
         openFolder: first,
         listings: {for (final l in known) l.folder: l},
       ) {
    if (shows != null) {
      _state = _state._with(
        listings: {
          for (final l in _state.listings.values)
            l.folder: l.files == null
                ? l
                : l._with(rows: _rowsOf(l.folder, l.files!)),
        },
      );
    }
    _lister.addKeeper(this);
  }

  /// Told which names Windows hides in a folder, before its rows are made.
  final void Function(String folder, Set<String> names)? onFlagged;

  final ColumnLister _lister;
  final Remote remote;

  /// Called after every change of [state].
  final void Function(ColumnState state)? onChanged;

  FileSorter _order;
  bool Function(String folder, RcloneFile file) _shows;
  bool _inFront;

  static bool _showAll(String folder, RcloneFile file) => true;

  ColumnState _state;
  ColumnState get state => _state;

  final _tickets = <String, ListTicket>{};
  final _dateJobs = <String, RealDatesJob>{};

  /// Changed while they were being listed, so to be listed once more.
  final _again = <String>{};
  Set<String> _inView = const {};

  /// The open folder while the keyboard has not rested on it long enough.
  String? _settling;
  Timer? _settle;

  /// Rows of one folder to select once it is listed. See [selectAllWhenListed].
  Set<String> _reveal = const {};

  final _used = <String, int>{};
  final _keys = ListNavigator();

  /// Where in its column the keyboard is. Some remotes hold two files with one
  /// name, and a path alone would never get past them.
  int _row = 0;
  bool _disposed = false;

  void _set(ColumnState next) {
    _state = next;
    if (!_disposed) onChanged?.call(next);
  }

  // ── selecting ──────────────────────────────────────────────────────────────

  /// A click on the row [path]. [toggle] is Ctrl or Command, [extend] is Shift;
  /// both stay within the column the selection is in. [keyboard] when keys led
  /// here, such as typing the first letters of a name. Without [relist], a folder
  /// whose rows are remembered is not asked for again.
  void click(
    String path, {
    bool toggle = false,
    bool extend = false,
    bool keyboard = false,
    bool relist = true,
  }) {
    final folder = parentOf(path);
    final listing = _state.listings[folder];
    if (listing?.rowOf(path) == null) return;
    selectIn(
      folder,
      _selectionIn(
        folder,
      ).click(listing!.paths, path, toggle: toggle, extend: extend),
      keyboard: keyboard,
      relist: relist,
    );
  }

  /// A click on the empty part of a column: nothing is selected, and that
  /// column's folder is the open one.
  void clickEmpty(String folder) {
    if (_state.folders.contains(folder)) _go(EntrySelection.empty, folder);
  }

  /// Make [selection] the selection, all of it rows of the column [folder]. One
  /// folder opens a column; several rows, or a file, open none.
  void selectIn(
    String folder,
    EntrySelection selection, {
    bool keyboard = false,
    bool relist = true,
  }) {
    final listing = _state.listings[folder];
    if (listing == null || !_state.folders.contains(folder)) return;
    bool there(String? path) => path == null || listing.rowOf(path) != null;
    final next =
        selection.selected.every(there) &&
            there(selection.focus) &&
            there(selection.anchor)
        ? selection
        : selection.retain(listing.paths);
    final focus = next.focus;
    if (focus != null) _row = _rowOf(focus, listing.paths);
    final only = next.length == 1 ? next.selected.first : null;
    var open = folder;
    // An object store may have a file and a folder with one name.
    if (only != null && listing.hasFolder(only)) open = only;
    _go(next, open, keyboard: keyboard, relist: relist);
  }

  void selectAll() {
    final folder = _state.activeFolder;
    final order = _state.listings[folder]?.paths ?? const <String>[];
    selectIn(folder, _selectionIn(folder).selectAll(order));
  }

  /// Select what was not selected, in the same column, and let the rest go.
  void invertSelection() {
    final folder = _state.activeFolder;
    final was = _state.selection;
    selectIn(
      folder,
      EntrySelection(
        selected: [
          for (final path in _state.listings[folder]?.paths ?? const <String>[])
            if (!was.contains(path)) path,
        ],
        focus: was.focus,
      ),
    );
  }

  /// Nothing is selected any more, and all columns stay.
  void deselect() => _go(EntrySelection.empty, _state.openFolder);

  /// An arrow, Home, End or Page key. [rightToLeft] swaps Left and Right.
  void move(
    ListMove move, {
    bool extend = false,
    int pageRows = 1,
    bool rightToLeft = false,
  }) {
    if (move == ListMove.left || move == ListMove.right) {
      return (move == ListMove.right) != rightToLeft ? enter() : leave();
    }
    final folder = _state.activeFolder;
    final order = _state.listings[folder]?.paths ?? const <String>[];
    final selection = _selectionIn(folder);
    final focus = selection.focus;
    final to = _keys.move(
      move,
      current: focus == null ? null : _rowOf(focus, order),
      count: order.length,
      pageRows: pageRows,
    );
    if (to == null) return;
    _row = to;
    selectIn(
      folder,
      selection.moveTo(order, order[to], extend: extend),
      keyboard: true,
    );
  }

  /// Right: into the column of the selected folder. While that is still loading
  /// it is remembered; any other action forgets it again.
  void enter() {
    if (_state.selection.length > 1) return;
    final only = _state.selection.selected.firstOrNull;
    if (only != null && only != _state.openFolder) {
      if (!(_state.listings[parentOf(only)]?.hasFolder(only) ?? false)) return;
      // It became the only one because the others went away.
      _go(_state.selection, only, keyboard: true);
    }
    final folder = _state.openFolder;
    final order = _state.listings[folder]?.paths;
    if (_state.rowsIn(folder) != null && order != null) {
      if (order.isEmpty) return;
      _row = 0;
      selectIn(folder, EntrySelection.only(order.first), keyboard: true);
    } else if (_state.loading.contains(folder)) {
      _listSettling();
      _set(_state._with(entering: () => folder));
    }
  }

  /// Left: back to the folder this column belongs to, or no longer into the one
  /// that is loading.
  void leave() {
    if (cancelEntering()) return;
    final folder = _state.activeFolder;
    if (folder == _state.first) return;
    final parent = parentOf(folder);
    final siblings = _state.listings[parent];
    // The column before may not have a row for it: a folder reached by its
    // address, in a parent that is not listed in full.
    if (siblings?.rows != null && !siblings!.paths.contains(folder)) {
      return _go(EntrySelection.empty, parent);
    }
    _go(EntrySelection.only(folder), folder);
    if (siblings == null) {
      _ask(parent, ListRank.parent);
      _publish();
    }
  }

  /// To the folder around the active column, as [leave] does. From the first
  /// column its parent is put in front.
  void up() {
    cancelEntering();
    final folder = _state.activeFolder;
    if (folder.isEmpty) return;
    if (folder == _state.first) _state = _state._with(first: parentOf(folder));
    leave();
  }

  /// Forget a remembered Right. False when there was none.
  bool cancelEntering() {
    if (_state.entering == null) return false;
    _set(_state._with(entering: () => null));
    return true;
  }

  int _rowOf(String path, List<String> order) =>
      _row < order.length && order[_row] == path ? _row : order.indexOf(path);

  EntrySelection _selectionIn(String folder) =>
      folder == _state.activeFolder ? _state.selection : EntrySelection.empty;

  /// The row the keyboard is on in the column [folder], or null.
  int? focusedRow(String folder) {
    final focus = _state.selection.focus;
    if (focus == null || parentOf(focus) != folder) return null;
    final order = _state.listings[folder]?.paths ?? const <String>[];
    final row = _rowOf(focus, order);
    return row < 0 ? null : row;
  }

  // ── going somewhere ────────────────────────────────────────────────────────

  /// Show [folder] with all the columns that lead to it from [first] (as it is
  /// when null), and list it. Nothing is selected, so that Delete cannot take the
  /// folder just gone to; [select] is the full path of a row in it to select, now
  /// or when it is listed.
  void openAt(String folder, {String? first, String? select}) {
    _go(EntrySelection.empty, folder, first: first);
    _ask(folder, ListRank.clicked);
    _publish();
    if (select != null) selectWhenListed(select);
  }

  /// Begin with [selection] in the column [folder], from what is known.
  void start(String folder, EntrySelection selection) {
    _go(EntrySelection.empty, folder);
    if (selection.isNotEmpty) selectIn(folder, selection);
  }

  /// Make [folder] the last column. What is selected stays so only in a column
  /// before it. Rows that are remembered are not asked for again.
  void showColumn(String folder) => _go(
    _state.selection.isNotEmpty && isUnder(folder, _state.activeFolder)
        ? _state.selection
        : EntrySelection.empty,
    folder,
    relist: false,
  );

  /// Select the row [path], such as a folder just made, as soon as it is in a
  /// listing. Not if the user does anything else first.
  void selectWhenListed(String path) => selectAllWhenListed([path]);

  /// As [selectWhenListed] for the rows [paths] of one folder, which may come in
  /// one after the other.
  void selectAllWhenListed(Iterable<String> paths) {
    final wanted = paths.toSet();
    if (wanted.isEmpty) return;
    final folder = parentOf(wanted.first);
    if (!_state.folders.contains(folder)) return;
    final order = _state.listings[folder]?.paths ?? const <String>[];
    final there = [
      for (final path in order)
        if (wanted.contains(path)) path,
    ];
    if (there.isNotEmpty) {
      selectIn(
        folder,
        EntrySelection(
          selected: there,
          anchor: there.first,
          focus: there.first,
        ),
      );
    }
    // Those that are in already stay selected beside the others.
    if (there.length < wanted.length) _reveal = wanted;
  }

  /// The one way to another selection or open folder: both change together.
  void _go(
    EntrySelection selection,
    String open, {
    String? first,
    bool keyboard = false,
    bool relist = true,
  }) {
    _reveal = const {};
    final isNew = relist && !_state.folders.contains(open);
    _state = _state._with(
      first: first,
      selection: selection,
      openFolder: open,
      entering: () => null,
    );
    _dropOthers();
    if (isNew && keyboard) {
      _settling = open;
      _settle = Timer(kKeyboardListWait, _listSettling);
    } else if (isNew) {
      _ask(open, ListRank.clicked);
    } else if (!keyboard) {
      _listSettling();
    }
    if (_state.listings[open] == null) _ask(open, ListRank.clicked);
    _askParents();
    _publish();
  }

  /// List the folder the keyboard stopped on.
  void _listSettling() {
    final folder = _settling;
    _settle?.cancel();
    _settling = null;
    if (folder == null) return;
    _ask(folder, ListRank.clicked);
    _publish();
  }

  /// Stop and forget what belongs to columns that are no longer there.
  void _dropOthers() {
    final folders = _state.folders.toSet();
    if (_settling != null && _settling != _state.openFolder) {
      _settle?.cancel();
      _settling = null;
    }
    for (final folder in [..._tickets.keys]) {
      if (!folders.contains(folder)) _cancel(folder);
    }
    for (final folder in folders) {
      _used[folder] = _lister.tick();
    }
    final listings = {..._state.listings};
    for (final MapEntry(key: folder, value: listing)
        in _state.listings.entries) {
      if (folders.contains(folder)) continue;
      if (listing.files == null) {
        listings.remove(folder);
      } else if (listing.current) {
        listings[folder] = listing._with(current: false);
      }
    }
    _state = _state._with(listings: listings);
  }

  void _publish() {
    final shown = _state.folders.toSet();
    for (final folder in [..._dateJobs.keys]) {
      if (!shown.contains(folder)) _stopDates(folder);
    }
    _set(_state._with(loading: {..._tickets.keys, ?_settling}));
  }

  // ── listing ────────────────────────────────────────────────────────────────

  /// The columns that are at least partly in view. The folders above the open
  /// one are listed only then.
  void setInView(Set<String> folders) {
    if (setEquals(folders, _inView)) return;
    _inView = {...folders};
    for (final MapEntry(key: folder, value: ticket) in [..._tickets.entries]) {
      if (!_inView.contains(folder) &&
          !ticket.running &&
          ticket.rank == ListRank.parent &&
          folder != _state.openFolder) {
        _cancel(folder);
      }
    }
    _askParents();
    _publish();
  }

  void _askParents() {
    for (final folder in _state.folders) {
      if (folder == _state.openFolder || !_inView.contains(folder)) continue;
      final listing = _state.listings[folder];
      if (listing == null || !listing.current && listing.error == null) {
        _ask(folder, ListRank.parent);
      }
    }
  }

  void _ask(String folder, ListRank rank) {
    if (_disposed || folder == _settling) return;
    if (rank == ListRank.clicked) {
      // The click before this one is not the newest any more.
      for (final MapEntry(key: other, value: ticket) in _tickets.entries) {
        if (other != folder && ticket.rank == ListRank.clicked) {
          _lister.change(ticket, rank: ListRank.parent);
        }
      }
    }
    final asked = _tickets[folder];
    if (asked != null) {
      if (rank.index < asked.rank.index) _lister.change(asked, rank: rank);
      return;
    }
    _tickets[folder] = _lister.ask(
      remote,
      folder,
      rank: rank,
      background: !_inFront,
      onDone: (files, hidden) {
        final flagged = _tickets[folder]?.flagged;
        if (flagged != null) onFlagged?.call(folder, flagged);
        _landed(folder, files, hidden);
      },
      onFailed: (message) => _failed(folder, message),
    );
  }

  void _cancel(String folder) {
    _again.remove(folder);
    _stopDates(folder);
    final ticket = _tickets.remove(folder);
    if (ticket != null) _lister.cancel(ticket);
  }

  void _stopDates(String folder) {
    _dateJobs.remove(folder)?.stop();
  }

  /// Server-date listings show real values as soon as the background job has
  /// them (folders up to 1000 rows); bigger folders stay with the upload date.
  void _startDates(String folder, List<RcloneFile> files) {
    _dateJobs.remove(folder)?.stop();
    if (_disposed ||
        !usesServerDates(remote) ||
        files.isEmpty ||
        files.length > kRealDateFolderLimit) {
      return;
    }
    final client = _lister.currentClient;
    if (client == null) return;
    final job = RealDatesJob(client: client, remote: remote, folder: folder);
    _dateJobs[folder] = job;
    unawaited(
      job.run().then(
        (real) {
          if (_disposed || !identical(_dateJobs[folder], job)) return;
          _dateJobs.remove(folder);
          final listing = _state.listings[folder];
          if (listing == null || listing.files == null) return;
          final updated = applyRealDates(listing.files!, real);
          final sorted = _order(updated);
          final next = ColumnListing(
            folder: folder,
            files: sorted,
            rows: _rowsOf(folder, sorted),
            error: listing.error,
            hiddenNames: listing.hiddenNames,
            current: listing.current,
          );
          _state = _state._with(listings: {..._state.listings, folder: next});
          _publish();
        },
        onError: (_) {
          if (identical(_dateJobs[folder], job)) _dateJobs.remove(folder);
        },
      ),
    );
  }

  List<RcloneFile> _rowsOf(String folder, List<RcloneFile> files) =>
      identical(_shows, _showAll)
      ? files
      : [
          for (final f in files)
            if (_shows(folder, f)) f,
        ];

  void _landed(String folder, List<RcloneFile> files, int hidden) {
    _tickets.remove(folder);
    final again = _again.remove(folder);
    final sorted = _order(files);
    final before = _state.listings[folder];
    final now = ColumnListing(
      folder: folder,
      files: sorted,
      rows: _rowsOf(folder, sorted),
      hiddenNames: hidden,
      current: !again,
    );

    // The next column goes when its folder was in here and is not any more. One
    // that never was stays: the account may see only part of this folder.
    final child = _state.openIn(folder);
    final gone =
        child != null &&
        before != null &&
        before.hasFolder(child) &&
        !now.hasFolder(child);
    final open = gone ? folder : _state.openFolder;

    final here = {
      for (final f in sorted)
        if (f.isDir) joinPath(folder, f.name),
    };
    _state = _state._with(
      openFolder: open,
      listings: {
        for (final MapEntry(:key, :value) in _state.listings.entries)
          if (!isUnder(key, folder) ||
              key == open ||
              isUnder(open, key) ||
              here.contains(_childOn(folder, key)))
            key: value,
        folder: now,
      },
    );
    _prune(folder, before);
    _dropOthers();
    if (again) _ask(folder, ListRank.refresh);
    _askParents();
    _lister.trim();
    _publish();

    if (_state.entering == folder) {
      _set(_state._with(entering: () => null));
      enter();
    }
    final reveal = _reveal;
    if (reveal.isNotEmpty && parentOf(reveal.first) == folder) {
      final had = _state.selection.length;
      selectAllWhenListed(reveal);
      // A transfer brings them one by one, and each time the folder is listed.
      // Without any news after the first it is over. Before that it has only not
      // begun: a paste lists the folder at once.
      if (!again && had > 0 && _state.selection.length == had) {
        _reveal = const {};
      }
    }

    _startDates(folder, files);
  }

  /// The row of [folder] that [path], somewhere below it, is in.
  static String _childOn(String folder, String path) {
    final start = folder.isEmpty ? 0 : folder.length + 1;
    final end = path.indexOf('/', start);
    return end < 0 ? path : path.substring(0, end);
  }

  /// Take out of the selection what the column [folder] no longer shows, and
  /// all of it when its column is gone.
  void _prune(String folder, ColumnListing? before) {
    final selection = _state.selection;
    final at = selection.isEmpty && selection.focus != null
        ? parentOf(selection.focus!)
        : _state.activeFolder;
    if (!_state.folders.contains(at)) {
      _state = _state._with(selection: EntrySelection.empty);
    } else if (at == folder) {
      _state = _state._with(
        selection: selection.retain(
          _state.listings[folder]?.paths ?? const [],
          previous: before?.paths,
        ),
      );
    }
  }

  void _failed(String folder, String message) {
    _tickets.remove(folder);
    final before = _state.listings[folder];
    // Rows of a folder that is gone are wrong; after any other failure they are
    // only old.
    final missing = looksLikeMissingFolder(message);
    final wasThere = before?.files != null;
    if (missing && wasThere && folder != _state.first) {
      // Its column closes: nothing may be put into it or deleted from it.
      final parent = parentOf(folder);
      final selection = _state.selection;
      _state = _state._with(
        listings: {
          for (final MapEntry(:key, :value) in _state.listings.entries)
            if (key != folder && !isUnder(key, folder)) key: value,
        },
      );
      final kept =
          selection.isNotEmpty &&
          _state.activeFolder != folder &&
          !isUnder(_state.activeFolder, folder) &&
          !selection.contains(folder);
      _go(kept ? selection : EntrySelection.empty, parent);
      _ask(parent, ListRank.refresh);
      return _publish();
    }
    _state = _state._with(
      openFolder: missing && wasThere ? folder : null,
      entering: _state.entering == folder ? () => null : null,
      listings: {
        for (final MapEntry(:key, :value) in _state.listings.entries)
          if (!(missing && wasThere && isUnder(key, folder))) key: value,
        folder: ColumnListing(
          folder: folder,
          files: missing ? null : before?.files,
          rows: missing ? null : before?.rows,
          hiddenNames: missing ? 0 : before?.hiddenNames ?? 0,
          error: message,
        ),
      },
    );
    if (missing) _prune(folder, before);
    _dropOthers();
    if (_again.remove(folder)) _ask(folder, ListRank.refresh);
    _publish();
  }

  /// Something in [folders] was changed. Columns on screen are listed again;
  /// what is only remembered is forgotten.
  void reload(Iterable<String> folders) {
    final listings = {..._state.listings};
    for (final folder in folders.toSet()) {
      if (!_state.folders.contains(folder)) {
        listings.remove(folder);
        continue;
      }
      final listing = listings[folder];
      if (listing != null) listings[folder] = listing._with(current: false);
      final ticket = _tickets[folder];
      if (ticket != null) {
        // Its answer may be from before the change. Not started afresh: with
        // changes coming faster than the remote answers, none would ever land.
        if (ticket.running) _again.add(folder);
      } else if (listing != null || folder == _state.openFolder) {
        _ask(folder, ListRank.refresh);
      }
    }
    _state = _state._with(listings: listings);
    _publish();
  }

  /// List everything on screen again and forget the rest.
  void refresh() => reload({..._state.listings.keys, _state.openFolder});

  /// Try again in a column that could not be listed.
  void retry(String folder) {
    if (!_state.folders.contains(folder)) return;
    final listing = _state.listings[folder];
    if (listing != null && listing.files == null) {
      _state = _state._with(listings: {..._state.listings}..remove(folder));
    }
    _ask(folder, ListRank.clicked);
    _publish();
  }

  /// [from] is called [to] now. The columns below it stay open.
  void renamed(String from, String to) {
    String moved(String path) => path == from
        ? to
        : isUnder(path, from)
        ? '$to${path.substring(from.length)}'
        : path;
    final parent = parentOf(from);
    for (final folder in [..._tickets.keys]) {
      if (folder == from || folder == parent || isUnder(folder, from)) {
        _cancel(folder);
      }
    }
    final wasOpen = moved(_state.openFolder) != _state.openFolder;
    final listings = {
      for (final MapEntry(:key, :value) in _state.listings.entries)
        if (key != from && !isUnder(key, from)) key: value,
    };
    final siblings = listings[parent];
    final files = siblings?.files;
    if (siblings != null && files != null && parentOf(to) == parent) {
      final next = _order([
        for (final f in files)
          joinPath(parent, f.name) == from ? _called(f, leafOf(to), to) : f,
      ]);
      listings[parent] = siblings._with(
        files: next,
        rows: _rowsOf(parent, next),
        current: false,
      );
    }
    var EntrySelection(:selected, :anchor, :focus) = _state.selection;
    // With its new name it may not be shown any more, and is then not selected.
    if (listings[parent] case final now?
        when _state.selection.contains(from) && now.rowOf(to) == null) {
      selected = {...selected}..remove(from);
      if (anchor == from) anchor = null;
      if (focus == from) focus = null;
    }
    if (_settling != null) _settling = moved(_settling!);
    _reveal = {for (final path in _reveal) moved(path)};
    _inView = {for (final f in _inView) moved(f)};
    _state = _state._with(
      first: moved(_state.first),
      openFolder: moved(_state.openFolder),
      listings: listings,
      selection: EntrySelection(
        selected: selected.map(moved),
        anchor: anchor == null ? null : moved(anchor),
        focus: focus == null ? null : moved(focus),
      ),
      entering: () => _state.entering == null ? null : moved(_state.entering!),
    );
    _dropOthers();
    if (wasOpen) _ask(_state.openFolder, ListRank.clicked);
    if (_state.folders.contains(parent)) _ask(parent, ListRank.refresh);
    _askParents();
    _publish();
  }

  static RcloneFile _called(RcloneFile f, String name, String path) =>
      RcloneFile(
        name: name,
        path: path,
        isDir: f.isDir,
        size: f.size,
        mimeType: f.mimeType,
        modTime: f.modTime,
        onlineOnly: f.onlineOnly,
      );

  /// Give up on everything being listed. A column without rows says so, as an
  /// error, and can be tried again.
  void stop() {
    if (_state.loading.isEmpty) return;
    final stopped = _state.loading;
    _settle?.cancel();
    _settling = null;
    for (final folder in stopped) {
      _cancel(folder);
    }
    _state = _state._with(
      entering: () => null,
      listings: {
        ..._state.listings,
        for (final folder in stopped)
          if (_state.rowsIn(folder) == null)
            folder: ColumnListing(folder: folder, error: kListingStopped),
      },
    );
    _publish();
  }

  /// The engine was started again: what the old one was asked never comes, and
  /// what failed because it was down can work now.
  void engineChanged({bool refreshDevice = false}) {
    final open = [
      for (final folder in _state.folders)
        if (refreshDevice ||
            _tickets.containsKey(folder) ||
            _state.listings[folder]?.error != null)
          folder,
    ];
    for (final folder in open) {
      _cancel(folder);
      _ask(
        folder,
        folder == _state.openFolder ? ListRank.clicked : ListRank.parent,
      );
    }
    _publish();
  }

  // ── how it looks ───────────────────────────────────────────────────────────

  /// Sort every column with [order].
  void setOrder(FileSorter order) {
    _order = order;
    _rebuild((l) => order(l.files!));
  }

  /// Show only the files [shows] accepts, which is asked per folder: a filter
  /// text is for one column, hidden items for all. What is not shown is not
  /// selected either.
  void setShown(bool Function(String folder, RcloneFile file) shows) {
    _shows = shows;
    _rebuild((l) => l.files!);
  }

  void _rebuild(List<RcloneFile> Function(ColumnListing listing) filesOf) {
    final folder = _state.activeFolder;
    final before = _state.listings[folder];
    _state = _state._with(
      listings: {
        for (final MapEntry(:key, :value) in _state.listings.entries)
          key: value.files == null
              ? value
              : () {
                  final files = filesOf(value);
                  return value._with(files: files, rows: _rowsOf(key, files));
                }(),
      },
    );
    if (before?.files != null) _prune(folder, before);
    _publish();
  }

  /// Whether this tab is the one in front. Listings of the others wait until
  /// nothing on screen needs the remote.
  set inFront(bool value) {
    if (value == _inFront) return;
    _inFront = value;
    for (final ticket in _tickets.values) {
      _lister.change(ticket, background: !value);
    }
  }

  // ── memory ─────────────────────────────────────────────────────────────────

  @override
  Iterable<({String folder, int rows, bool spare, int used})> get kept sync* {
    final folders = _state.folders.toSet();
    for (final MapEntry(key: folder, value: listing)
        in _state.listings.entries) {
      yield (
        folder: folder,
        rows: listing.files?.length ?? 0,
        spare: !folders.contains(folder),
        used: _used[folder] ?? 0,
      );
    }
  }

  @override
  void forget(String folder) {
    _used.remove(folder);
    _stopDates(folder);
    // Not on screen, so nobody has to be told.
    _state = _state._with(listings: {..._state.listings}..remove(folder));
  }

  /// The tab was closed or shows another remote now.
  void dispose() {
    _disposed = true;
    _settle?.cancel();
    _settling = null;
    for (final folder in [..._tickets.keys]) {
      _cancel(folder);
    }
    for (final job in _dateJobs.values) {
      job.stop();
    }
    _dateJobs.clear();
    _lister.removeKeeper(this);
  }
}

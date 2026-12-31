import 'dart:async' show Completer, Timer, unawaited;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:airclone_rc/airclone_rc.dart';
import '../rclone/models/job.dart';
import '../rclone/models/remote.dart';
import '../ui/column_header.dart' show SortKey, compareRcloneFiles;
import '../ui/file_icon.dart' show isGalleryMedia;
import '../ui/pane_drag.dart' show joinPath;
import '../ui/touch.dart' show isTouchPrimary;
import 'android_native.dart' show androidIsTelevision;
import 'arranged_layout.dart';
import 'big_folder_paging.dart';
import 'browse_listing.dart';
import 'engine_flags.dart';
import 'closed_folder.dart';
import 'column_lister.dart';
import 'column_view.dart';
import 'console/console_controller.dart';
import 'engine_controller.dart';
import 'entry_selection.dart';
import 'file_order.dart';
import 'folder_preview.dart';
import 'hidden_files.dart';
import 'jobs_controller.dart';
import 'linux_options.dart';
import 'listing_error.dart';
import 'listing_order.dart';
import 's3_pager.dart';
import 'folder_sizes.dart';
import 'pane_search.dart';
import 'remote_about.dart';
import 'startup_browsing.dart';
import 'tree_state.dart';
import 'undecryptable_names.dart';
import 'view_memory.dart';
import 'windows_disks.dart';

export 'hidden_files.dart' show HiddenItems, HiddenMode;
export 'pane_search.dart';
export 'tree_state.dart';

part 'pane_columns.dart';
part 'pane_history.dart';
part 'pane_tabs.dart';

/// Finishing transfers re-list a folder at most this often.
const Duration kJobRefreshGap = Duration(seconds: 1);

/// How a pane renders its directory: classic detail list, icon/thumbnail grid,
/// a date-grouped media gallery (images + video only), or an expandable tree
/// rooted at the pane's folder ([BrowserState.tree]; desktop only — the touch
/// shell keeps its own navigation, so [BrowserController.setViewMode] never
/// enters it there).
///
/// [columns] shows the pane's folder and each folder opened in it side by side.
/// A [ColumnView] keeps them, and [BrowserState] has a copy in the form of the
/// tree: a selection of full paths, and rows that carry the folder they came
/// from. The open columns are [BrowserState.columnPaths].
///
/// [gallery] is one folder with one entry shown large and all of them in a strip:
/// every kind of file, unlike [media]. Its selection is that of the [grid].
///
/// Stored by [name], so renaming a value loses the choices saved under it.
enum ViewMode {
  list,
  grid,
  media,
  tree,
  columns,
  gallery;

  /// Whether many folders are on screen at once. The selection is then
  /// [TreeState.selected], and nothing may build a path from the pane's folder
  /// and a name.
  bool get byPath => this == tree || this == columns;
}

/// Default grid tile target width (px). Tunable live via the density slider.
const double kDefaultGridSize = 112;

/// What a pane's tab shows: the file browser, or the rclone command console.
enum PaneKind { browser, console }

/// Lightweight descriptor of one open tab, for rendering the tab strip.
@immutable
class TabInfo {
  const TabInfo({
    required this.label,
    this.kind = PaneKind.browser,
    this.consoleId = '',
    this.panelId = '',
    this.panelOpen = false,
  });
  final String label;

  /// Whether this tab is a browser or a console. A console tab renders a
  /// [ConsolePane] instead of the file view (see BrowserPane).
  final PaneKind kind;

  /// The stable console id (for `consoleControllerProvider`) — empty for browser
  /// tabs.
  final String consoleId;

  /// The console below the files of a browser tab: its id, which is empty until
  /// it was first opened, and whether it is in sight. A closed one keeps its
  /// output, and a command goes on running in it.
  final String panelId;
  final bool panelOpen;
}

@immutable
class BrowserState {
  const BrowserState({
    this.remote,
    this.path = '',
    this.entries = const [],
    this.loading = false,
    this.error,
    this.selected = const {},
    this.filter = '',
    this.listingCount,
    this.bigFolder,
    this.sortKey = SortKey.name,
    this.ascending = true,
    this.viewMode = ViewMode.list,
    this.gridSize = kDefaultGridSize,
    this.listSize = kDefaultListSize,
    this.tabs = const [],
    this.activeTab = 0,
    this.hiddenUndecryptable = 0,
    this.tree = TreeState.empty,
    this.columns,
    this.search = const PaneSearch(),
    this.hidden = const HiddenItems(),
    this.order = const ListingOrder.classic(),
    this.orderedFolderSizes = const {},
  });

  final Remote? remote;

  /// The pane's folder. In [ViewMode.tree] this is the folder the tree is
  /// ROOTED at — the address bar, breadcrumb and tab label all describe it —
  /// and NOT the folder any given row lives in. In [ViewMode.columns] it is the
  /// first column, which need not be the remote's top. A row's folder is its own
  /// [TreeRow.parentPath]; nothing may build a deep row's path from here.
  final String path;

  /// The listing of [path]. In the tree it is the top level; deeper levels
  /// live in [tree].
  final List<RcloneFile> entries;

  /// The tree view's forest: cached listings, expansion, and its own
  /// selection. Survives switching view modes within the tab and survives
  /// navigation (keys are full paths, so they stay valid); cleared when the
  /// remote changes.
  final TreeState tree;

  /// All there is to know of the column view, for its widgets. Null in every
  /// other view, and in a tab that has not been in front yet.
  final ColumnState? columns;
  final bool loading;

  /// Why the last listing of [path] failed, or null. With [entries] on screen
  /// it was a refresh that failed; see [isStale].
  final String? error;

  /// How many names the running listing has counted so far, or null when no
  /// listing is running. The final count comes from the answer, never from
  /// rclone's doubled DirSorted `listed` counter.
  final int? listingCount;

  /// Present while this folder is shown from direct S3 paging (way c), or
  /// while a "Name starts with" filter from it is active.
  final BigFolderState? bigFolder;

  /// Whether this listing is a part of the folder, not the whole folder.
  bool get isBigFolderIncomplete => bigFolder?.incomplete == true;

  final SortKey sortKey;
  final bool ascending;

  /// Per-pane view mode (list vs grid).
  final ViewMode viewMode;

  /// Per-pane grid tile target width in px.
  final double gridSize;

  /// The size of the icons in the list, in a layout that has several.
  final double listSize;

  /// Names (within the current folder) that are multi-selected.
  final Set<String> selected;

  /// The pane search box's text (Ctrl+F). In [SearchScope.folder] it filters
  /// the listing on screen; in [SearchScope.subfolders] it is the query over
  /// the recursive scan in [search].
  final String filter;

  /// Scope, scan state and results of the pane's search box.
  final PaneSearch search;

  /// Open tabs in this pane (overlaid by the controller); the active one's
  /// location is reflected by the fields above.
  final List<TabInfo> tabs;

  /// Index of the active tab within [tabs].
  final int activeTab;

  /// How many entries rclone withheld from the last listing because it could not
  /// decrypt their names — see [undecryptableNameCount]. Zero for every listing
  /// that was complete, which is nearly all of them.
  ///
  /// A crypt remote holding the wrong password or salt returns HTTP 200 and a
  /// SHORT list, so without this the pane cannot tell "this folder is empty"
  /// from "rclone hid everything in it", and renders the same confident "Empty
  /// folder" over both.
  final int hiddenUndecryptable;

  /// Which items are hidden here, and whether they are listed; see [shownIn].
  final HiddenItems hidden;

  /// How the layout in use orders [entries] and the listings in [tree].
  final ListingOrder order;

  /// Captured only when the user sorts. Amounts arriving while scrolling do
  /// not move the rows. Sorting again picks up newly calculated amounts.
  final Map<String, int> orderedFolderSizes;

  int? folderBytesAt(String parent, RcloneFile file) =>
      orderedFolderSizes[parent.isEmpty ? file.name : '$parent/${file.name}'];

  /// [files] of [folder] in the order of this pane.
  List<RcloneFile> ordered(String folder, List<RcloneFile> files) {
    final bf = bigFolder;
    if (folder == path && bf != null && bf.incomplete) {
      // While partial, the default order is by name as S3 gives it (UTF-8 key
      // order); every other order says it sorts only the loaded rows.
      if (sortKey == SortKey.name && ascending) {
        return [...files]..sort(compareS3FileOrder);
      }
    }
    return order.of(
      files,
      key: sortKey,
      ascending: ascending,
      isHidden: (f) => isHidden(folder, f),
      folderBytes: (f) => folderBytesAt(folder, f),
    );
  }

  List<String> get segments => path.isEmpty
      ? const []
      : path.split('/').where((s) => s.isNotEmpty).toList();

  /// True when the active tab is a console session. A console's browser state is
  /// empty (`remote == null`), so callers that gate "is this pane showing
  /// content?" on `remote != null` must also accept a console tab — otherwise the
  /// phone shell bounces a console back to the locations list.
  bool get activeIsConsole =>
      activeTab >= 0 &&
      activeTab < tabs.length &&
      tabs[activeTab].kind == PaneKind.console;

  /// The id of the console that is open below the files, or null.
  String? get consolePanel {
    final tab = tabs.elementAtOrNull(activeTab);
    return tab != null && tab.panelOpen ? tab.panelId : null;
  }

  /// The id of that console whether it is in sight or not, or null when there
  /// never was one.
  String? get anyConsolePanel {
    final id = tabs.elementAtOrNull(activeTab)?.panelId ?? '';
    return id.isEmpty ? null : id;
  }

  /// True when [entries] are from an earlier listing because the last refresh
  /// failed. They still work, but they may be out of date.
  bool get isStale => error != null && entries.isNotEmpty;

  /// Whether any listing on screen is still on its way; see [PaneHistory.stop].
  bool get isListing => loading || tree.loading.isNotEmpty;

  /// The names in [path]; see [knownNamesIn].
  Iterable<String>? get knownNames => knownNamesIn(path);

  /// The names in [folder], for a transfer to check for collisions without
  /// listing the folder again. Null when the listing cannot be trusted for
  /// that, so the transfer lists the folder itself rather than overwrite a
  /// file this pane does not know about. That includes a tree listing that is
  /// only cached: a refresh keeps nothing current but the open folders.
  Iterable<String>? knownNamesIn(String folder) {
    if (columns case final now?) return now.knownNamesIn(folder);
    final partial = folder == path && (bigFolder?.incomplete ?? false);
    final untrusted = folder == path
        ? error != null || (loading && entries.isEmpty) || partial
        : !viewMode.byPath ||
              !tree.expanded.contains(folder) ||
              tree.errors[folder] != null;
    return untrusted ? null : childrenOf(folder)?.map((e) => e.name);
  }

  bool isSelected(String name) => selected.contains(name);

  /// The flat views' selection, resolved against [entries].
  ///
  /// **Empty in the tree view, always.** Every consumer of this getter builds
  /// a target as `path + entry.name` (Delete, F2, Ctrl+C, the inspector, Quick
  /// Look), which is correct for one flat folder and WRONG for a row three
  /// levels down — the Delete key would purge `root/name` instead of
  /// `A/B/C/name`. A tree selection therefore never surfaces here; it lives in
  /// [tree.selected] as full paths and is reached through [selectedTreeRows],
  /// whose rows carry their own parent. Consumers that only know this getter
  /// see no selection in tree mode, which is the safe failure.
  ///
  /// Empty while Subfolders results are shown, for the same reason: a result
  /// lives in its own folder, not in [path].
  List<RcloneFile> get selectedEntries => viewMode.byPath || search.inSubfolders
      ? const []
      : shownIn(path, entries).where((e) => selected.contains(e.name)).toList();

  /// Whether anything is selected in whichever view is showing.
  bool get hasSelection =>
      viewMode.byPath ? tree.selected.isNotEmpty : selected.isNotEmpty;

  /// How many items are selected in whichever view is showing.
  int get selectionCount =>
      viewMode.byPath ? tree.selected.length : selected.length;

  /// The rows a Select all takes in this view: media entries in Gallery, the
  /// shown entries otherwise, or the tree rows that are not folders around a
  /// filtered match.
  Iterable<String> get selectAllIds {
    if (search.inSubfolders) return const [];
    if (viewMode.byPath) {
      final around = foldersAround;
      return [
        for (final r in treeRows)
          if (r.isEntry && !around.contains(r.path)) r.path,
      ];
    }
    final displayed = viewMode == ViewMode.media
        ? visibleEntries.where(isGalleryMedia)
        : visibleEntries;
    return displayed.map((e) => e.name);
  }

  /// Whether every row Select all would take is selected, and the listing is
  /// only a part of the folder. The notice then has to say so.
  bool get allOnScreenSelected {
    if (!isBigFolderIncomplete || search.inSubfolders) return false;
    final ids = selectAllIds.toSet();
    if (ids.isEmpty) return false;
    if (viewMode.byPath) {
      return tree.selected.length == ids.length &&
          ids.every(tree.selected.contains);
    }
    return selected.length == ids.length && ids.every(selected.contains);
  }

  /// The loaded listing of [folder]: the root's is [entries], any deeper
  /// folder's is its cached tree listing. Null when it has not been listed.
  List<RcloneFile>? childrenOf(String folder) =>
      folder == path ? entries : tree.children[folder];

  /// [files] of [folder] without the hidden ones that are not to be listed.
  /// Everything that draws, counts or selects files goes by this. Only a check
  /// for taken names looks at all of them: [knownNamesIn].
  List<RcloneFile> shownIn(String folder, List<RcloneFile> files) =>
      hidden.shown(remote, folder, files);

  /// How many items of [folder] are not listed because they are hidden.
  int leftOutIn(String folder) {
    final all = childrenOf(folder) ?? const <RcloneFile>[];
    return all.length - shownIn(folder, all).length;
  }

  /// Whether [file] in [folder] is a hidden item, listed or not.
  bool isHidden(String folder, RcloneFile file) =>
      hidden.holds(remote, folder, file.name);

  /// The rows of the tree view, in the order of the listings.
  List<TreeRow> get treeRows => flattenTree(
    rootPath: path,
    rootEntries: shownIn(path, entries),
    tree: hidden.mode != HiddenMode.leaveOut
        ? tree
        : tree.copyWith(
            children: {
              for (final MapEntry(:key, :value) in tree.children.entries)
                key: shownIn(key, value),
            },
          ),
    filter: filter,
  );

  /// The folders that the tree shows only for what the filter found in them. The
  /// rest of what they hold is not on screen, so no selection of several rows may
  /// take them along.
  Set<String> get foldersAround => filter.trim().isEmpty
      ? const {}
      : {
          for (final r in treeRows)
            if (r.isEntry && r.isDir && !matchesName(r.file.name, filter))
              r.path,
        };

  /// The folders of the open columns, left to right; the first is [path]. Only
  /// that one in any other view.
  List<String> get columnPaths =>
      columns?.folders ??
      [
        path,
        if (viewMode.byPath)
          for (String? at = _openIn(path); at != null; at = _openIn(at)) at,
      ];

  String? _openIn(String folder) => tree.expanded
      .where((p) => p.isNotEmpty && parentOf(p) == folder)
      .firstOrNull;

  /// The folder that is open, which New folder, Paste and an upload go to: the
  /// last column, and [path] in every other view. The selection is usually in
  /// another one: see [selectedTreeRows].
  String get openFolder =>
      columns?.openFolder ??
      (viewMode == ViewMode.columns ? columnPaths.last : path);

  /// What is known of [openFolder]: its rows, whether it is being listed, and
  /// why it could not be.
  List<RcloneFile> get openEntries => childrenOf(openFolder) ?? const [];
  bool get openLoading =>
      openFolder == path ? loading : tree.loading.contains(openFolder);
  String? get openError => openFolder == path ? error : tree.errors[openFolder];

  /// The column the selection is in, or [openFolder] without one.
  String get selectionFolder =>
      viewMode == ViewMode.columns && tree.selected.isNotEmpty
      ? parentOf(tree.selected.first)
      : openFolder;

  bool isTreeSelected(String fullPath) => tree.selected.contains(fullPath);

  /// The tree selection as rows, each carrying the folder it was listed from.
  /// A selected path whose folder is no longer loaded is dropped rather than
  /// guessed at — an operation must never run on an entry it cannot see.
  List<TreeRow> get selectedTreeRows {
    if (!viewMode.byPath) return const [];
    if (columns case final now?) return now.selectedRows;
    final rootDepth = segments.length;
    final out = <TreeRow>[];
    for (final p in tree.selected) {
      final parent = parentOf(p);
      final name = leafOf(p);
      final siblings = childrenOf(parent);
      if (siblings == null) continue;
      for (final f in shownIn(parent, siblings)) {
        if (f.name == name) {
          final depth = p.split('/').length - rootDepth - 1;
          // No early stop: object stores allow a file and a folder with one
          // name. Both rows show as selected, so both count.
          out.add(TreeRow.entry(entry: f, parentPath: parent, depth: depth));
        }
      }
    }
    return out;
  }

  /// Entries after applying [filter] (what the list actually shows): every
  /// word of it must appear in the name - the same rule a Subfolders search
  /// applies to names, so the two scopes never disagree about one file. Hidden
  /// items that are not to be listed are not among them.
  List<RcloneFile> get visibleEntries {
    final shown = shownIn(path, entries);
    if (filter.trim().isEmpty) return shown;
    return shown.where((e) => matchesName(e.name, filter)).toList();
  }

  /// What [file] of the open folder stands among on screen, in that order: Next
  /// and Previous in a preview go by it. A file that the media gallery does not
  /// show has its place in the folder's list.
  List<RcloneFile> beside(RcloneFile file) =>
      viewMode == ViewMode.media && isGalleryMedia(file)
      ? galleryOrder(visibleEntries)
      : visibleEntries;

  /// Keeps [error] unless a new one is given or [clearError] is set. Losing it
  /// has to be deliberate: a failed listing without its error looks exactly
  /// like an empty folder.
  BrowserState copyWith({
    Remote? remote,
    String? path,
    List<RcloneFile>? entries,
    bool? loading,
    String? error,
    bool clearError = false,
    int? listingCount,
    bool clearListingCount = false,
    BigFolderState? bigFolder,
    bool clearBigFolder = false,
    Set<String>? selected,
    String? filter,
    SortKey? sortKey,
    bool? ascending,
    ViewMode? viewMode,
    double? gridSize,
    double? listSize,
    List<TabInfo>? tabs,
    int? activeTab,
    int? hiddenUndecryptable,
    TreeState? tree,
    ColumnState? columns,
    PaneSearch? search,
    HiddenItems? hidden,
    ListingOrder? order,
    Map<String, int>? orderedFolderSizes,
  }) => BrowserState(
    remote: remote ?? this.remote,
    path: path ?? this.path,
    entries: entries ?? this.entries,
    loading: loading ?? this.loading,
    error: clearError ? null : error ?? this.error,
    listingCount: clearListingCount
        ? null
        : (listingCount ?? this.listingCount),
    bigFolder: clearBigFolder ? null : (bigFolder ?? this.bigFolder),
    selected: selected ?? this.selected,
    filter: filter ?? this.filter,
    sortKey: sortKey ?? this.sortKey,
    ascending: ascending ?? this.ascending,
    viewMode: viewMode ?? this.viewMode,
    gridSize: gridSize ?? this.gridSize,
    listSize: listSize ?? this.listSize,
    tabs: tabs ?? this.tabs,
    activeTab: activeTab ?? this.activeTab,
    hiddenUndecryptable: hiddenUndecryptable ?? this.hiddenUndecryptable,
    tree: tree ?? this.tree,
    columns: (viewMode ?? this.viewMode) == ViewMode.columns
        ? columns ?? this.columns
        : null,
    search: search ?? this.search,
    hidden: hidden ?? this.hidden,
    order: order ?? this.order,
    orderedFolderSizes:
        orderedFolderSizes ??
        (remote == null || remote == this.remote
            ? this.orderedFolderSizes
            : const {}),
  );
}

/// One tab's full state + its own back/forward history. A [PaneKind.console]
/// session carries a stable [consoleId] and an empty browser state (its content
/// lives in `consoleControllerProvider(consoleId)`, not here).
class _Session {
  _Session([BrowserState? initial]) : state = initial ?? const BrowserState();
  BrowserState state;
  List<PanePlace> history = [PanePlace.home()];
  int idx = 0;

  /// Go to [to] as the next step, forgetting the steps that were ahead.
  void addStep(PanePlace to) {
    history = [...history.sublist(0, idx + 1), to];
    idx = history.length - 1;
  }

  PaneKind kind = PaneKind.browser;
  String consoleId = '';

  /// See [TabInfo.panelId].
  String panelId = '';
  bool panelOpen = false;

  /// The pane that holds this tab, once it was handed to one ([PaneTabs]).
  /// Null while it is still in the pane that made it.
  BrowserController? pane;

  /// Opened in the background and not listed yet; see [PaneTabs].
  bool waiting = false;

  /// How the tab looked in the layouts that are not in use now, by
  /// [viewScopeOf].
  final Map<String, ViewPref> views = {};

  /// The engine of the column view, while that is the view and once this tab was
  /// in front. It has the say: see [PaneColumns].
  ColumnView? columns;

  /// The column the filter text is for.
  String? filterIn;

  /// What [_changesProvider] said when the columns were asked for.
  int? askedAt;

  /// Who waits for a folder of the columns, or for all of them when null.
  final List<(String?, Completer<void>)> waits = [];

  bool isWaitingFor(String? folder) {
    final loading = columns?.state.loading ?? const <String>{};
    return folder == null ? loading.isNotEmpty : loading.contains(folder);
  }

  void finishWaits() {
    for (final wait in [...waits]) {
      if (isWaitingFor(wait.$1)) continue;
      waits.remove(wait);
      wait.$2.complete();
    }
  }

  void dropColumns() {
    final view = columns;
    columns = null;
    filterIn = null;
    view?.dispose();
    finishWaits();
  }

  /// Order guard for the folder listing: each load takes the next number.
  int loadGen = 0;

  /// The newest load already answered or given up on. A reply commits only when
  /// its number is higher, so an older one never replaces a newer one.
  int loadShown = 0;

  /// Refresh startup rows in place once the normal listing backend is ready.
  bool listedBeforeEngine = false;

  /// The newest listing job of the open folder, and every one still running
  /// (a refresh does not stop an earlier one before a newer answer lands).
  FolderListJob? listingJob;
  final Set<FolderListJob> listingJobs = {};
  RealDatesJob? datesJob;
  BigFolderPagingSession? paging;
  final Map<String, FolderListJob> treeListingJobs = {};
  final Map<String, RealDatesJob> treeDatesJobs = {};
  int datesGen = 0;

  /// Stop every listing and date job this tab still has running.
  void stopListingJobs() {
    paging?.pager.dispose();
    paging = null;
    for (final j in listingJobs) {
      j.stop();
    }
    listingJobs.clear();
    listingJob?.stop();
    listingJob = null;
    datesJob?.stop();
    datesJob = null;
    datesGen++;
    for (final j in treeListingJobs.values) {
      j.stop();
    }
    treeListingJobs.clear();
    for (final j in treeDatesJobs.values) {
      j.stop();
    }
    treeDatesJobs.clear();
  }

  /// Forget every listing still in flight: this tab went somewhere else, or
  /// the engine that was asked is gone.
  void dropLoads() {
    stopListingJobs();
    loadShown = loadGen;
    moves++;
    jobAgain = false;
  }

  /// Forget everything that describes the remote being left. Tree keys are
  /// paths on ONE remote, and forgetting their generations strands any listing
  /// still in flight for it.
  void leaveRemote() {
    listedBeforeEngine = false;
    dropColumns();
    treeGen.clear();
    dropLoads();
    cancelScan();
    dropSearchCache();
  }

  /// Runs for [kJobRefreshGap] after a listing made because a job finished.
  Timer? jobTimer;

  /// More jobs finished meanwhile: list once more when [jobTimer] is done.
  bool jobAgain = false;

  /// What [_changesProvider] said when the rows on screen were asked for. Null
  /// until there are some.
  int? listedAt;

  /// How often [dropLoads] ran, so slow work can tell whether the tab is still
  /// where it was when the work began.
  int moves = 0;

  /// Per-node superseded guard for tree listings. Every one takes the next
  /// [treeSeq] and records it under its folder; a response whose number is no
  /// longer the one on record was overtaken — by a reload, a refresh, or the
  /// remote changing — and commits nothing. One counter for the whole session
  /// (not per folder) so a cleared map can never hand an old response a
  /// number that matches again.
  int treeSeq = 0;
  final Map<String, int> treeGen = {};

  /// The last finished recursive scan, kept while the query is refined and
  /// briefly after (see [kSearchCacheTtl]), keyed by `fs|folder`.
  List<SearchHit>? searchCache;
  String? searchCacheKey;
  DateTime? searchCacheAt;

  /// Superseded guard for scans, as [treeSeq] is for tree listings.
  int searchGen = 0;
  SearchJob? searchJob;

  /// Stop this session's scan, if one is running, and forget it.
  void cancelScan() {
    searchJob?.cancel();
    searchJob = null;
    searchGen++;
  }

  void dropSearchCache() {
    searchCache = null;
    searchCacheKey = null;
    searchCacheAt = null;
  }
}

/// The last engine the panes have listed with.
final _engineProvider = StateProvider<RcloneClient?>(
  (ref) => ref.read(engineControllerProvider).client,
);

/// How often something in either pane was listed again because it was, or may
/// have been, changed. Tabs that were listed before that may be out of date.
final _changesProvider = StateProvider<int>((_) => 0);

/// Drives ONE browser pane with **tabs**: each tab is an independent session
/// (remote/path/selection/view + its own back/forward history). The public
/// [state] mirrors the active tab, with [BrowserState.tabs]/`activeTab` overlaid
/// so call sites and the tab strip see a single coherent snapshot.
class BrowserController extends Notifier<BrowserState> {
  final List<_Session> _sessions = [_Session()];
  int _active = 0;
  static int _listGroupSeq = 0;

  _Session get _s => _sessions[_active];

  bool get canBack => _s.idx > 0;
  bool get canForward => _s.idx < _s.history.length - 1;

  @override
  BrowserState build() {
    // A folder opened or left waiting while the engine was down has nobody
    // else to load it once the engine is up.
    ref.listen(
      engineControllerProvider.select((e) => e.isReady ? e.client : null),
      (_, client) {
        if (client == null) return;
        // The one before may have ended in the middle of a transfer, and the
        // folders on screen are from before that.
        // Once for all panes: each would find the others' listings out of date.
        final last = ref.read(_engineProvider.notifier);
        if (last.state != null && last.state != client) {
          ref.read(_changesProvider.notifier).state++;
        }
        last.state = client;
        _retryUnfinished();
        unawaited(catchUp());
      },
    );

    ref.read(_engineProvider); // Remembers the one there is now.
    ref.listen(hiddenModeProvider, (_, _) {
      for (final ses in _sessions) {
        _fitHidden(ses);
        unawaited(_askHidden(ses));
      }
      _publish();
    });
    ref.listen(listingOrderProvider, (_, _) {
      for (final ses in _sessions) {
        // Whichever of the two is heard first.
        _fitHidden(ses);
        _fitOrder(ses);
      }
      _publish();
    });
    ref.listen(linuxOptionsProvider.select((o) => o.foldersOpen), (_, _) {
      for (final ses in _sessions) {
        final mode = _allowedHere(ses.state.viewMode);
        if (mode != ses.state.viewMode) _putMode(ses, mode);
      }
      _publish();
    });
    ref.listen(windowsDisksProvider, (was, now) {
      final before = was ?? '';
      _disksChanged(
        gone: disksLost(before, now),
        there: disksLost(now, before),
      );
    });
    ref.onDispose(() {
      for (final ses in _sessions) {
        ses.jobTimer?.cancel();
        ses.jobTimer = null;
        ses.dropColumns();
      }
    });
    return _emit();
  }

  /// List again, once each, the tabs that are showing an error or still
  /// waiting.
  void _retryUnfinished() {
    for (final ses in [..._sessions]) {
      if (ses.state.remote == startupCloudFolder) continue;
      if (ses.columns case final view?) {
        view.engineChanged(refreshDevice: ses.state.remote?.isLocal == true);
        continue;
      }
      final s = ses.state;
      final fromDevice = ses.listedBeforeEngine;
      ses.listedBeforeEngine = false;
      final treeUnfinished =
          s.viewMode.byPath &&
          (s.tree.loading.isNotEmpty || s.tree.errors.isNotEmpty);
      if (!fromDevice && !s.loading && s.error == null && !treeUnfinished) {
        continue;
      }
      // Whatever the old engine still answers is about the old engine.
      ses.dropLoads();
      unawaited(refresh(tab: ses));
    }
  }

  /// List again the tabs on a disk that is [gone], and those on one that is
  /// [there] now and could not be shown before. The rows of a disk that was
  /// pulled out must not stay: another one can get its letter, and Delete goes by
  /// the names on screen.
  void _disksChanged({required Set<String> gone, required Set<String> there}) {
    for (final ses in [..._sessions]) {
      if (ses.waiting) continue;
      final s = ses.state;
      final letter = diskLetterOf(s.remote);
      final failed = s.error != null || s.tree.errors.isNotEmpty;
      if (gone.contains(letter)) {
        _forgetRows(ses);
      } else if (!failed || !there.contains(letter)) {
        continue;
      }
      unawaited(_relist(ses));
    }
  }

  /// Nothing [ses] shows is there any more, nor is what it was still asked for.
  /// It stays in its folder, with the same folders open.
  void _forgetRows(_Session ses) {
    ses.leaveRemote();
    final s = ses.state;
    ses.state = s.copyWith(
      entries: const [],
      selected: const {},
      tree: TreeState(expanded: s.tree.expanded),
    );
  }

  /// Public snapshot: the active session's state + the tab metadata. Whatever
  /// made the tab, it goes by the layout's order and by its choice for hidden
  /// items from here on.
  BrowserState _emit() {
    _fitHidden(_s);
    _fitOrder(_s);
    for (final ses in _sessions) {
      ses.columns?.inFront = identical(ses, _s);
    }
    return _s.state.copyWith(
      tabs: [for (final ses in _sessions) _tabInfo(ses)],
      activeTab: _active,
    );
  }

  // ── hidden items ───────────────────────────────────────────────────────────

  /// Lists hidden items in [ses], or not, as the layout in use does. What goes
  /// from the screen goes from the selection.
  void _fitHidden(_Session ses) {
    final mode = ref.read(hiddenModeProvider);
    final s = ses.state;
    if (s.hidden.mode == mode) return;
    final next = _selectVisible(s.copyWith(hidden: s.hidden.withMode(mode)));
    ses.state = next.copyWith(search: _matches(ses, next));
    _hiddenChanged(ses);
  }

  /// Puts the files of [ses] in the order of the layout in use. That can depend
  /// on what is hidden, so [_fitHidden] comes first.
  void _fitOrder(_Session ses) {
    final order = ref.read(listingOrderProvider);
    if (ses.state.order == order) return;
    ses.state = _sortedAgain(ses.state.copyWith(order: order));
  }

  /// The search of [s] with the matches of its text in what [ses] has scanned.
  PaneSearch _matches(_Session ses, BrowserState s) {
    final cache = ses.searchCache;
    final search = s.search;
    if (!search.inSubfolders ||
        cache == null ||
        ses.searchCacheKey != _scanKey(s.remote!, s.openFolder)) {
      return search;
    }
    final all = matchHits(cache, s.filter);
    final hits = orderHits([
      for (final h in all)
        if (!s.hidden.leavesOutHit(s.remote, s.openFolder, h)) h,
    ], search.order);
    return search.copyWith(
      hits: hits,
      leftOut: all.length - hits.length,
      clearSelected:
          search.selectedPath != null && !hits.any(search.isSelected),
    );
  }

  /// What Windows hides in [folders], or null when there is nothing to ask. Ask
  /// along with the listing, and wait for both: rows that vanish again would be
  /// on screen, and could be selected, in between.
  Future<Map<String, Set<String>>>? _hiddenFlags(
    Remote remote,
    Iterable<String> folders,
  ) => ref.read(hiddenModeProvider) == HiddenMode.ignore
      ? null
      : readHiddenFlags(ref.read(hiddenFlagsProvider), remote, folders);

  /// The state of [ses] with what Windows just said is hidden, to order a new
  /// listing by.
  static BrowserState _knowing(
    _Session ses,
    Map<String, Set<String>>? flagged,
  ) => flagged == null
      ? ses.state
      : ses.state.copyWith(hidden: ses.state.hidden.withFlags(flagged));

  /// Catches up on what is on screen in [ses] and was listed by a layout that
  /// did not ask.
  Future<void> _askHidden(_Session ses) async {
    final remote = ses.state.remote;
    if (remote == null) return;
    final known = ses.state.hidden.flagged;
    final flags = _hiddenFlags(remote, [
      for (final f in {ses.state.path, ...ses.state.tree.children.keys})
        if (!known.containsKey(f)) f,
    ]);
    if (flags != null) {
      final found = await flags;
      if (!_isOpen(ses) || ses.state.remote != remote) return;
      final s = ses.state;
      _commit(
        ses,
        _selectVisible(
          _sortedAgain(s.copyWith(hidden: s.hidden.withFlags(found))),
        ),
      );
      _hiddenChanged(ses);
    }
    // A scan asks only while hidden items are left out.
    if (ses.state.search.inSubfolders &&
        ses.state.hidden.mode == HiddenMode.leaveOut &&
        isWindowsDisk(remote)) {
      ses.dropSearchCache();
      unawaited(_startScan(ses));
    }
  }

  static TabInfo _tabInfo(_Session ses) => ses.kind == PaneKind.console
      ? TabInfo(
          label: 'Console',
          kind: PaneKind.console,
          consoleId: ses.consoleId,
        )
      : TabInfo(
          label: _labelFor(ses.state),
          panelId: ses.panelId,
          panelOpen: ses.panelOpen,
        );

  static String _labelFor(BrowserState s) {
    final r = s.remote;
    if (r == null) return 'New tab';
    return s.openFolder.isEmpty ? r.name : s.openFolder.split('/').last;
  }

  /// Commit a new active-session state and re-emit with tab metadata.
  void _set(BrowserState s) => _commit(_s, s);

  /// Commit [s] to [ses], which may no longer be the active tab by the time
  /// slow work lands, so the emit is conditional.
  void _commit(_Session ses, BrowserState s) {
    ses.state = s;
    _changed(ses);
  }

  void _publish() => state = _emit();

  /// [ses] has new content: emit it from the pane that holds it now, which is
  /// another one than this when the tab moved while its folder was loading.
  void _changed(_Session ses) {
    final pane = ses.pane ?? this;
    if (identical(ses, pane._s)) {
      pane._publish();
    } else {
      pane.onBackgroundTab?.call();
    }
  }

  /// Called when a tab that is not in front changed, which emits nothing.
  /// Null unless window tabs are in use.
  void Function()? onBackgroundTab;

  /// The active tab, for work that outlives it being in front: take it before
  /// a slow operation and hand it to [refresh] or [reloadFolders] after, so the
  /// tab that was changed is the one re-listed.
  Object get currentTab => _s;

  /// [s] with its selection cut down to the rows its view shows. Delete acts on
  /// the selection, so a row hidden by a filter, by the gallery, or gone from
  /// the listing must not stay in it.
  static BrowserState _selectVisible(BrowserState s) {
    // Columns see to it themselves.
    if (s.columns != null) return s;
    if (s.viewMode.byPath) {
      if (s.tree.selected.isEmpty) return s;
      final shown = {
        for (final r in s.treeRows)
          if (r.isEntry) r.path,
      };
      return s.copyWith(
        tree: s.tree.copyWith(selected: s.tree.selected.intersection(shown)),
      );
    }
    if (s.selected.isEmpty) return s;
    return s.copyWith(
      selected: s.selected.intersection({
        for (final e in s.visibleEntries)
          if (s.viewMode != ViewMode.media || isGalleryMedia(e)) e.name,
      }),
    );
  }

  // ── tabs ───────────────────────────────────────────────────────────────────
  void newTab() {
    _sessions.add(
      _Session(
        BrowserState(viewMode: state.viewMode, gridSize: state.gridSize),
      ),
    );
    _active = _sessions.length - 1;
    state = _emit();
  }

  /// Process-wide counter for stable, globally-unique console ids (the console
  /// controller family is global, so ids must be unique across both panes).
  static int _consoleSeq = 0;

  /// Open a new console tab (the rclone command console) and make it active.
  void newConsoleTab() {
    final ses = _Session()
      ..kind = PaneKind.console
      ..consoleId = 'console-${_consoleSeq++}';
    _sessions.add(ses);
    _active = _sessions.length - 1;
    state = _emit();
  }

  /// Opens the console below the files of the tab in front, or puts it away. It
  /// belongs to the tab and goes with it. Nothing in a console tab.
  void toggleConsole() {
    final ses = _s;
    if (ses.kind == PaneKind.console) return;
    if (ses.panelId.isEmpty) ses.panelId = 'console-${_consoleSeq++}';
    ses.panelOpen = !ses.panelOpen;
    state = _emit();
  }

  /// Gives the console below the files a tab of its own, with its output and
  /// whatever it is running.
  void consoleToTab() {
    final ses = _s;
    if (ses.kind == PaneKind.console || ses.panelId.isEmpty) return;
    _sessions.add(
      _Session()
        ..kind = PaneKind.console
        ..consoleId = ses.panelId,
    );
    ses
      ..panelId = ''
      ..panelOpen = false;
    _active = _sessions.length - 1;
    state = _emit();
  }

  void switchTab(int i) {
    if (i < 0 || i >= _sessions.length || i == _active) return;
    _active = i;
    _listWaiting();
    state = _emit();
  }

  void closeTab(int i) {
    if (_sessions.length <= 1 || i < 0 || i >= _sessions.length) return;
    _release(_sessions[i]);
    _sessions.removeAt(i);
    if (_active >= _sessions.length) {
      _active = _sessions.length - 1;
    } else if (_active > i) {
      _active--;
    }
    _listWaiting();
    state = _emit();
  }

  /// Stop what [closing] still has running. Closing a tab with a console also
  /// FREES its controller: consoleControllerProvider is a non-autoDispose family
  /// keyed by a monotonic id, so without this the subscription (and its
  /// ~2000-line scrollback) would leak for the app's lifetime and orphan a
  /// running command.
  void _release(_Session closing) {
    closing.cancelScan();
    closing.stopListingJobs();
    closing.dropColumns();
    closing.jobTimer?.cancel();
    closing.jobTimer = null;
    for (final id in [closing.consoleId, closing.panelId]) {
      if (id.isEmpty) continue;
      final p = consoleControllerProvider(id);
      ref.read(p.notifier).stop();
      ref.invalidate(p);
    }
  }

  /// List the tab in front if it was opened in the background.
  void _listWaiting() {
    if (!_s.waiting) return;
    _s.waiting = false;
    unawaited(refresh());
  }

  /// Whether [ses] is still open, here or in the pane it was moved to.
  bool _isOpen(_Session ses) => (ses.pane ?? this)._sessions.contains(ses);

  // ── navigation ─────────────────────────────────────────────────────────────
  void clear() {
    _s
      ..history = [PanePlace.home()]
      ..idx = 0
      ..leaveRemote();
    _set(BrowserState(viewMode: state.viewMode, gridSize: state.gridSize));
  }

  /// Open [remote] in the active tab, at [path] when given (Back then leads to
  /// its top level). Use [path] rather than a [navigateTo] after this returns:
  /// by then another tab may be the active one.
  Future<void> open(Remote remote, {String path = ''}) async {
    final at = _cleanPath(path);
    _s.history = [
      PanePlace(remote, ''),
      if (at.isNotEmpty) PanePlace(remote, at),
    ];
    _s.idx = _s.history.length - 1;
    await _openAt(remote, at);
  }

  /// Show [at] on [remote], which is another remote than the one shown now or
  /// starts afresh. The history is the caller's. [first] is where columns start,
  /// if not there.
  Future<void> _openAt(Remote remote, String at, {String? first}) async {
    _s.leaveRemote();
    // Restore how this remote was last viewed; otherwise keep the pane's
    // current view preference (list/grid + density + sort) across remotes.
    final saved = ref.read(viewMemoryProvider)[_viewKey(remote)];
    _set(
      BrowserState(
        remote: remote,
        path: at,
        loading: true,
        viewMode: _allowedHere(
          saved != null ? _viewModeFrom(saved.viewMode) : state.viewMode,
        ),
        gridSize: saved?.gridSize ?? state.gridSize,
        listSize: saved?.listSize ?? state.listSize,
        sortKey: saved != null ? _sortKeyFrom(saved.sortKey) : state.sortKey,
        ascending: saved?.ascending ?? state.ascending,
      ),
    );
    if (_inColumns(_s)) {
      _s.state = _s.state.copyWith(path: first ?? at);
      _startColumns(_s, at: at);
      return _settled(_s, at);
    }
    await _load();
  }

  static ViewMode _viewModeFrom(String name) => ViewMode.values.firstWhere(
    (v) => v.name == name,
    orElse: () => ViewMode.list,
  );

  /// Every view mode is available on every platform.
  ///
  /// The tree used to be forced to a list on touch, on the reasoning that a
  /// phone had no room for indentation plus three columns. That was true of
  /// the row as it was built, not of the tree: `tree_view.dart` now drops the
  /// Size and Modified columns below [kTreeDetailsMinWidth] and gives the
  /// space back to indentation, so the tree reads on a phone. Kept as a named
  /// seam rather than deleted because "which modes may run here" is a real
  /// question a future platform may answer differently — the Web UI already
  /// made one such assumption wrong.
  ///
  /// What does differ is what a list is: see [listFoldsIn].
  ViewMode _allowedHere(ViewMode mode, [String? scope]) {
    final here = scope ?? _viewScope;
    return switch (mode) {
      ViewMode.list || ViewMode.tree when _foldsIn(here) != null =>
        _foldsIn(here)! && !isTouchPrimary && !androidIsTelevision
            ? ViewMode.tree
            : ViewMode.list,
      ViewMode.tree ||
      ViewMode.columns ||
      ViewMode.gallery when isNarrowScope(here) => ViewMode.list,
      _ => mode,
    };
  }

  bool? _foldsIn(String scope) =>
      listFoldsIn(scope, ref.read(linuxOptionsProvider));

  String get _viewScope {
    final layout = ref.read(arrangedLayoutProvider);
    return ref.read(narrowViewsProvider)
        ? narrowScopeOf(layout)
        : viewScopeOf(layout);
  }

  static SortKey _sortKeyFrom(String name) => SortKey.values.firstWhere(
    (v) => v.name == name,
    orElse: () => SortKey.name,
  );

  /// Persist the active remote's current view settings (mode/sort/density).
  void _rememberView() {
    final r = state.remote;
    if (r == null) return;
    ref.read(viewMemoryProvider.notifier).remember(_viewKey(r), _viewOf(state));
  }

  /// Under which name the layout in use remembers views of [r].
  String _viewKey(Remote r) => viewKey(_viewScope, r.name);

  Future<void> enterDir(RcloneFile dir) async {
    if (!dir.isDir) return;
    await _navigate(
      state.path.isEmpty ? dir.name : '${state.path}/${dir.name}',
    );
  }

  Future<void> goToSegment(int index) async {
    final segs = state.segments;
    await _navigate((index < 0) ? '' : segs.take(index + 1).join('/'));
  }

  Future<void> up() async {
    if (_inColumns(_s)) {
      _upInColumns();
      return _settled(_s, _s.state.openFolder);
    }
    if (state.segments.isEmpty) return;
    await goToSegment(state.segments.length - 2);
  }

  /// Navigate to a typed/pasted path within the current remote (Explorer-style).
  Future<void> navigateTo(String path) async {
    await _navigate(_cleanPath(path));
  }

  static String _cleanPath(String path) => path
      .trim()
      .replaceAll('\\', '/')
      .split('/')
      .where((s) => s.isNotEmpty)
      .join('/');

  Future<void> back() => goToPlace(_s.idx - 1);

  Future<void> forward() => goToPlace(_s.idx + 1);

  /// Go to [folder] and select [name] there. Returns its row among the visible
  /// entries, or -1 when it was not selected: it is not there, or the user has
  /// moved on while the folder loaded - to another tab or folder, a search, or a
  /// selection of their own. Selecting then would put a file they did not pick
  /// under the Delete key.
  Future<int> showEntry(String folder, String name) async {
    if (_inColumns(_s)) return _showInColumns(folder, name);
    final ses = _s;
    final going = navigateTo(folder);
    final moves = ses.moves;
    await going;
    if (!identical(ses, _s) ||
        ses.moves != moves ||
        state.search.inSubfolders ||
        state.hasSelection) {
      return -1;
    }
    final row = state.visibleEntries.indexWhere((e) => e.name == name);
    if (row >= 0) selectOnly(name);
    return row;
  }

  /// Core navigation: optionally records history, resets selection + filter, loads.
  /// [first] is where columns start; see [PaneColumns].
  Future<void> _navigate(
    String path, {
    bool record = true,
    String? first,
  }) async {
    // A tab on Home has no folders to go to (its remote was closed meanwhile).
    if (state.remote == null) return;
    if (_inColumns(_s)) return _goInColumns(path, record: record, first: first);
    if (record && path != state.path) {
      // Going up lands on the folder that was left.
      final below = path.isEmpty ? '' : '$path/';
      _s.addStep(
        PanePlace(
          state.remote,
          path,
          focused: state.path.startsWith(below)
              ? state.path.substring(below.length).split('/').first
              : null,
        ),
      );
    }
    // Clear the OLD folder's entries as we start loading the new path, so the
    // pane shows a loading spinner (initialLoad = loading && no entries) instead
    // of the previous folder's list until the new listing lands. refresh() below
    // deliberately does NOT clear — a same-folder reload keeps its list on screen.
    // The tree's cached listings and expansion are keyed by full path, so
    // they stay valid across navigation and are kept; its selection referred
    // to rows under the old root and goes the same way the flat one does.
    // The search goes back to This folder on every navigation (plan 4.A): a
    // scan describes the folder it started from, not the one arrived at.
    _s
      ..dropLoads()
      ..cancelScan();
    _set(
      state.copyWith(
        path: path,
        entries: const [],
        loading: true,
        clearError: true,
        clearListingCount: true,
        clearBigFolder: true,
        selected: const {},
        filter: '',
        tree: state.tree.copyWith(selected: const {}, clearCursor: true),
        search: const PaneSearch(),
      ),
    );
    if (state.viewMode.byPath) _listOpened(_s);
    await _load();
  }

  /// List the folders of [ses] that are open in place and whose listing a
  /// refresh somewhere else has dropped. Nothing else would: they are open.
  void _listOpened(_Session ses) {
    final tree = ses.state.tree;
    for (final p in visibleExpandedFolders(ses.state.path, tree)) {
      if (tree.children[p] == null && !tree.loading.contains(p)) {
        unawaited(_loadTreeFolder(p, ses));
      }
    }
  }

  /// Re-list the pane. In the tree view that is the root plus every expanded
  /// folder the user can see — bounded by what they opened, never the whole
  /// forest — while listings of folders that are NOT on screen are dropped so
  /// their next expand re-lists them fresh. Each visible folder keeps its old
  /// rows until its new listing lands, as the root does.
  ///
  /// [tab] (a [currentTab] taken earlier) re-lists that tab instead of the
  /// active one; nothing happens when it has been closed.
  ///
  /// The window calls this without [tab] each time a transfer finishes. Those
  /// calls are held to one listing per [kJobRefreshGap], or many small files
  /// would list the folder many times a second.
  Future<void> refresh({Object? tab}) async {
    final ses = tab is _Session ? tab : _s;
    if (!_isOpen(ses) || ses.state.remote == null) return;
    if (tab == null && _jobsFinished()) return _refreshForJobs(ses);
    _storageChanged(ses);
    await _refreshNow(ses);
  }

  Future<void> _refreshNow(_Session ses) async {
    // The first listing of a tab, such as the new side of a split, says nothing
    // about the others.
    if (ses.listedAt != null) ref.read(_changesProvider.notifier).state++;
    await _relist(ses);
  }

  /// Files may have come or gone where [ses] is, or the user wants to know how it
  /// is now. Jobs say for themselves where they were.
  void _storageChanged(_Session ses) {
    if (ses.state.remote case final remote?
        when ref.exists(folderSizesProvider)) {
      ref
          .read(folderSizesProvider.notifier)
          .invalidate(remote.fs, ses.state.openFolder);
      if (ses.state.orderedFolderSizes.isNotEmpty) {
        ses.state = ses.state.copyWith(orderedFolderSizes: const {});
      }
    }
    // Without anybody who shows how full it is there is nothing to tell.
    if (ref.exists(storageBookProvider)) {
      ref.read(storageBookProvider.notifier).changed(ses.state.remote);
    }
  }

  /// List the tab in front again if a delete, a rename, a transfer or a refresh
  /// somewhere else came after its listing. With [always], do so in any case.
  Future<void> catchUp({bool always = false}) async {
    final ses = _s;
    final s = ses.state;
    final at = ses.listedAt;
    if (at == null || s.remote == null || s.loading || s.error != null) return;
    if (!always && at >= ref.read(_changesProvider)) return;
    await _relist(ses);
  }

  Future<void> _relist(_Session ses) async {
    _searchAgain(ses);
    if (_inColumns(ses)) {
      final view = _columnsOf(ses);
      ses.askedAt = ref.read(_changesProvider);
      view.refresh();
      return _settled(ses);
    }
    // Over rows that stay on screen, a failure stays too until the new answer
    // is in: they are no less out of date while it is being asked for.
    _commit(
      ses,
      ses.state.copyWith(loading: true, clearError: ses.state.entries.isEmpty),
    );
    if (ses.state.viewMode.byPath) {
      final tree = ses.state.tree;
      final visible = visibleExpandedFolders(ses.state.path, tree);
      _commit(
        ses,
        ses.state.copyWith(
          tree: tree.copyWith(
            children: {
              for (final p in visible)
                if (tree.children[p] != null) p: tree.children[p]!,
            },
            errors: {
              for (final p in visible)
                if (tree.children[p] != null && tree.errors[p] != null)
                  p: tree.errors[p]!,
            },
          ),
        ),
      );
      for (final p in visible) {
        // Deliberately not awaited: the visible folders list in parallel with
        // the root rather than one after another.
        unawaited(_loadTreeFolder(p, ses));
      }
    }
    await _load(ses);
  }

  /// Whatever made the pane re-list (an operation, a pull, F5) may have changed
  /// the tree a scan describes. Showing results: scan again.
  void _searchAgain(_Session ses) {
    ses.dropSearchCache();
    if (ses.state.search.inSubfolders) unawaited(_startScan(ses));
  }

  /// The ends of jobs that the last [_jobsFinished] saw.
  Set<(int, int, JobStatus)> _doneJobs = const {};

  /// Whether a job has ended since this was last asked, however it did: one that
  /// failed or was stopped has done a part of it.
  bool _jobsFinished() {
    // Reading it would start its polling.
    if (!ref.exists(jobsControllerProvider)) return false;
    final before = _doneJobs;
    _doneJobs = {
      for (final j in ref.read(jobsControllerProvider))
        if (j.isFinished) (j.id, j.attempts, j.status),
    };
    return !before.containsAll(_doneJobs);
  }

  /// List [ses] now and, if more jobs finish within [kJobRefreshGap], once more
  /// after it. So the last job of a burst is always followed by a listing.
  Future<void> _refreshForJobs(_Session ses) async {
    if (ses.jobTimer != null) {
      ses.jobAgain = true;
      return;
    }
    ses.jobTimer = Timer(kJobRefreshGap, () {
      ses.jobTimer = null;
      if (!ses.jobAgain) return;
      ses.jobAgain = false;
      if (_isOpen(ses)) unawaited(_refreshForJobs(ses));
    });
    if (_isOpen(ses) && ses.state.remote != null) await _refreshNow(ses);
  }

  /// Re-list the [folders] an operation touched. The flat views hold one
  /// folder, so that is a refresh; the tree re-lists each folder by itself
  /// rather than the whole forest. [tab] is as for [refresh].
  Future<void> reloadFolders(Iterable<String> folders, {Object? tab}) async {
    final ses = tab is _Session ? tab : _s;
    if (!ses.state.viewMode.byPath) return refresh(tab: ses);
    if (!_isOpen(ses)) return;
    _storageChanged(ses);
    _searchAgain(ses);
    if (_inColumns(ses)) return _reloadColumns(ses, folders);
    // Other tabs may show one of them.
    ref.read(_changesProvider.notifier).state++;
    for (final f in folders.toSet()) {
      await reloadTreeFolder(f, tab: ses);
    }
  }

  void setFilter(String value) {
    var next = _selectVisible(state.copyWith(filter: value));
    // A folder that was selected with all it holds now stands for a part of it.
    if (next.columns == null && next.tree.selected.isNotEmpty) {
      final tree = next.tree;
      next = next.copyWith(
        tree: tree.copyWith(
          selected: tree.selected.difference(next.foldersAround),
        ),
      );
    }
    final found = next.search.inSubfolders && _s.searchCache != null;
    _set(
      next.copyWith(
        search: found ? _matches(_s, next).copyWith(clearSelected: true) : null,
      ),
    );
    _filterColumns(_s);
  }

  // ── search ─────────────────────────────────────────────────────────────────

  /// Show the search box in the phone/TV header.
  void openSearchBox() =>
      _set(state.copyWith(search: state.search.copyWith(open: true)));

  /// Close the search entirely: text, scope, results, the phone box.
  void closeSearch() {
    _s.cancelScan();
    _set(state.copyWith(filter: '', search: const PaneSearch()));
    _filterColumns(_s);
  }

  /// One step out of the search, for Esc and the system Back button: results
  /// go back to This folder first, then the text clears, then the box closes.
  /// Returns false when there was nothing to step out of.
  bool stepOutOfSearch() {
    final search = state.search;
    if (search.inSubfolders) {
      setSearchScope(SearchScope.folder);
    } else if (state.filter.isNotEmpty) {
      setFilter('');
    } else if (search.open) {
      closeSearch();
    } else {
      return false;
    }
    return true;
  }

  /// Switch the box between This folder and Subfolders. Subfolders reuses a
  /// fresh scan of this same folder, otherwise starts one - at once, with or
  /// without text, so a TV remote never needs a separate "now search" press.
  /// Entering it drops the flat and tree selections: every bulk operation
  /// builds its targets from them, and results are not in this folder.
  void setSearchScope(SearchScope scope) {
    final search = state.search;
    if (scope == search.scope) return;
    if (scope == SearchScope.folder) {
      _s.cancelScan();
      _set(state.copyWith(search: PaneSearch(open: search.open)));
      _filterColumns(_s);
      return;
    }
    final remote = state.remote;
    if (remote == null) return;
    _set(
      state.copyWith(
        selected: const {},
        tree: state.tree.copyWith(selected: const {}),
        search: search.copyWith(scope: SearchScope.subfolders),
      ),
    );
    _filterColumns(_s);
    _s.columns?.deselect();
    final cache = _s.searchCache;
    final at = _s.searchCacheAt;
    if (cache != null &&
        at != null &&
        _s.searchCacheKey == _scanKey(remote, state.openFolder) &&
        DateTime.now().difference(at) < kSearchCacheTtl) {
      _set(
        state.copyWith(
          search: _matches(
            _s,
            state,
          ).copyWith(status: SearchScanStatus.done, scanned: cache.length),
        ),
      );
      return;
    }
    unawaited(_startScan());
  }

  /// Stop a running scan; what it had not finished is simply not shown.
  void cancelSearch() {
    if (state.search.status != SearchScanStatus.scanning) return;
    _s.cancelScan();
    _set(
      state.copyWith(
        search: state.search.copyWith(status: SearchScanStatus.cancelled),
      ),
    );
  }

  /// Scan again (after an error or a cancel).
  void retrySearch() {
    if (!state.search.inSubfolders) return;
    _s.dropSearchCache();
    unawaited(_startScan());
  }

  /// Sort the results by a column. The one they are sorted by already turns
  /// round, unless [up] says which way.
  void sortSearch(HitColumn by, {bool? up}) {
    final old = state.search.order;
    final search = state.search.copyWith(
      order: (
        by: by,
        // Another column than before begins at A, or with the largest.
        up: up ?? (old?.by == by ? !old!.up : by != HitColumn.size),
      ),
    );
    _set(state.copyWith(search: _matches(_s, state.copyWith(search: search))));
  }

  /// Highlight one result (full path), or none. Say with [isDir] which one is
  /// meant, or use [selectHit]: a file and a folder can have one path.
  void selectSearchHit(String? fullPath, {bool? isDir}) => _set(
    state.copyWith(
      search: fullPath == null
          ? state.search.copyWith(clearSelected: true)
          : state.search.copyWith(selectedPath: fullPath, selectedIsDir: isDir),
    ),
  );

  void selectHit(SearchHit? hit) =>
      selectSearchHit(hit?.absPath, isDir: hit?.entry.isDir);

  /// The finished scan's entries in [folder] - a result's folder-mates.
  List<RcloneFile> searchSiblingsOf(String folder) {
    final cache = _s.searchCache;
    return cache == null ? const [] : siblingsIn(cache, folder);
  }

  static String _scanKey(Remote remote, String path) => '${remote.fs}|$path';

  /// Commit a search change to [ses] - possibly no longer the active tab by
  /// the time a scan lands.
  void _setSearch(_Session ses, PaneSearch Function(PaneSearch) fn) {
    final s = ses.state;
    ses.state = s.copyWith(search: fn(s.search));
    _changed(ses);
  }

  /// One recursive scan of the pane's folder, committed to the tab that asked
  /// for it, and only if nothing overtook it: a navigation, a scope change, a
  /// newer scan, or the remote changing.
  Future<void> _startScan([_Session? of]) async {
    final ses = of ?? _s;
    final remote = ses.state.remote;
    final base = ses.state.openFolder;
    if (remote == null) return;
    final client = ref.read(engineControllerProvider).client;
    ses.cancelScan();
    final gen = ses.searchGen;
    if (client == null) {
      _setSearch(
        ses,
        (s) => s.copyWith(
          status: SearchScanStatus.error,
          error: 'Engine not ready',
        ),
      );
      return;
    }
    final job = SearchJob();
    ses.searchJob = job;
    _setSearch(
      ses,
      (s) => PaneSearch(
        scope: SearchScope.subfolders,
        open: s.open,
        status: SearchScanStatus.scanning,
        startedAt: DateTime.now(),
      ),
    );
    bool superseded() =>
        ses.searchGen != gen ||
        ses.state.remote != remote ||
        ses.state.openFolder != base ||
        !ses.state.search.inSubfolders;
    // Sampled across the scan, as _load does around a listing: a crypt remote
    // with the wrong key skips names silently and still answers 200.
    final skipsBefore = undecryptableNameCount;
    try {
      // remote.fs, NOT listFs: listFs follows symlinks on a local remote,
      // which is right for one folder and a loop hazard for a whole tree.
      final files = await scanRecursive(client, remote.fs, base, job: job);
      if (files == null || superseded()) return;
      final (hits, truncated) = hitsFromListing(files, base);
      if (ses.state.hidden.mode == HiddenMode.leaveOut) {
        final flags = _hiddenFlags(remote, {
          for (final h in hits) h.parentPath,
        });
        if (flags != null) {
          final found = await flags;
          if (superseded()) return;
          final s = ses.state;
          ses.state = s.copyWith(
            hidden: s.hidden.withFlags({
              for (final MapEntry(:key, :value) in found.entries)
                // Most hide nothing, and are only noted when they used to.
                if (value.isNotEmpty || s.hidden.flagged.containsKey(key))
                  key: value,
            }),
          );
        }
      }
      ses
        ..searchCache = hits
        ..searchCacheKey = _scanKey(remote, base)
        ..searchCacheAt = DateTime.now()
        ..searchJob = null;
      _setSearch(
        ses,
        (_) => _matches(ses, ses.state).copyWith(
          status: SearchScanStatus.done,
          scanned: hits.length,
          truncated: truncated,
          hiddenNames: hiddenForBackend(
            remote.type,
            skipsBefore,
            undecryptableNameCount,
          ),
        ),
      );
    } catch (e) {
      if (superseded()) return;
      ses.searchJob = null;
      _setSearch(
        ses,
        (s) => s.copyWith(status: SearchScanStatus.error, error: '$e'),
      );
    }
  }

  /// Toggle [name] (a root-level entry) in the selection. In the tree view the
  /// root's children are the top-level rows, so this lands in the tree
  /// selection as the full path — the flat set stays empty there.
  void toggleSelect(String name) {
    if (state.viewMode.byPath) {
      toggleTreeSelect(joinPath(state.path, name));
      return;
    }
    final next = Set<String>.from(state.selected);
    next.contains(name) ? next.remove(name) : next.add(name);
    _set(state.copyWith(selected: next));
  }

  void clearSelection() {
    if (_s.columns case final view?) return view.deselect();
    _set(
      state.copyWith(
        selected: const {},
        tree: state.tree.copyWith(selected: const {}),
      ),
    );
  }

  /// Make [names] the selection, less those the view does not show. The tree has
  /// a selection of its own and is left alone.
  void setSelection(Set<String> names) {
    if (state.viewMode.byPath || state.search.inSubfolders) return;
    _set(_selectVisible(state.copyWith(selected: names)));
  }

  /// Make [paths] the selection of the tree, less those that are not on screen.
  /// The keyboard goes to [cursor], or stays. Columns select in one folder only:
  /// that of the first one.
  ///
  /// [toggled] is the one that was clicked to change sides, and [left] are others
  /// that were taken out: the folders they are in go too, see
  /// [withoutFoldersOf]. Of [BrowserState.foldersAround] only one that is picked
  /// by itself is selected.
  void setTreeSelection(
    Set<String> paths, {
    String? cursor,
    String? toggled,
    Iterable<String> left = const [],
  }) {
    if (!state.viewMode.byPath || state.search.inSubfolders) return;
    if (_s.columns case final view?) {
      if (paths.isEmpty) return view.deselect();
      final folder = parentOf(cursor ?? paths.first);
      return view.selectIn(
        folder,
        EntrySelection(
          selected: paths.where((p) => parentOf(p) == folder),
          anchor: cursor ?? paths.first,
          focus: cursor ?? paths.first,
        ),
      );
    }
    var picked = withoutFoldersOf(paths, [
      ...left,
      if (toggled != null && !paths.contains(toggled)) toggled,
    ]);
    if (picked.length > 1) {
      picked = picked.difference(
        state.foldersAround.difference({...state.tree.selected, ?toggled}),
      );
    }
    final tree = state.tree.copyWith(selected: picked, cursor: cursor);
    _set(_selectVisible(state.copyWith(tree: tree)));
  }

  /// Replace the selection with just [name] (used by type-to-navigate and the
  /// search dialog's reveal). Both hand over a root-level name, so in the tree
  /// this selects the top-level row and moves the cursor to it — type-to-jump
  /// follows into the tree rather than quietly stopping there (plan §4.f).
  void selectOnly(String name) {
    if (state.viewMode.byPath) {
      selectTreeOnly(joinPath(state.path, name));
      return;
    }
    _set(_selectVisible(state.copyWith(selected: {name})));
  }

  /// Select everything CURRENTLY DISPLAYED in this pane. In the media Gallery
  /// view that's the images/videos only — never the folders/other files the
  /// gallery hides, since selecting those would let a later bulk Delete
  /// recursively purge items the user can't see. In the tree it is every
  /// entry row on screen (expanded, and passing the filter), for the same
  /// reason: a collapsed folder's contents are not on screen, and neither are
  /// those of [BrowserState.foldersAround].
  void selectAll() {
    // Results are single-selection for now (plan Phase B); select-all must
    // never reach rows that live in other folders.
    if (state.search.inSubfolders) return;
    // One column, and none after it: Delete never takes a second one.
    if (_s.columns case final view?) return view.selectAll();
    if (state.viewMode.byPath) {
      final around = state.foldersAround;
      _set(
        state.copyWith(
          tree: state.tree.copyWith(
            selected: {
              for (final r in state.treeRows)
                if (r.isEntry && !around.contains(r.path)) r.path,
            },
          ),
        ),
      );
      return;
    }
    final displayed = state.viewMode == ViewMode.media
        ? state.visibleEntries.where(isGalleryMedia)
        : state.visibleEntries;
    _set(state.copyWith(selected: displayed.map((e) => e.name).toSet()));
  }

  /// Select what is displayed and not selected, and drop the rest. The same
  /// rows as [selectAll], for the same reasons. What was selected is what the user
  /// keeps out, so nothing in it and no folder around it is selected.
  void invertSelection() {
    if (state.search.inSubfolders) return;
    if (_s.columns case final view?) return view.invertSelection();
    final was = (state.selected, state.tree.selected);
    selectAll();
    _set(
      state.copyWith(
        selected: state.selected.difference(was.$1),
        tree: state.tree.copyWith(
          selected: withoutFoldersOf({
            for (final p in state.tree.selected.difference(was.$2))
              if (!was.$2.any((kept) => isUnder(p, kept))) p,
          }, was.$2),
        ),
      ),
    );
  }

  /// Switch this pane's rendering. Expansion survives a round trip through
  /// another mode (plan §7); the selection is carried across where it can be
  /// — root-level rows exist in both worlds — and dropped where it cannot (a
  /// deep tree selection has no flat equivalent). From the columns, the pane
  /// goes to the folder the selection is in.
  void setViewMode(ViewMode mode) {
    _putMode(_s, _allowedHere(mode));
    _publish();
    _rememberView();
  }

  void _putMode(_Session ses, ViewMode mode) {
    final was = ses.state;
    if (was.viewMode == mode) return;
    if (mode == ViewMode.columns) {
      ses.paging?.pager.dispose();
      ses.paging = null;
      ses.state = was.copyWith(
        viewMode: mode,
        selected: const {},
        clearBigFolder: true,
      );
      return _enterColumns(ses, was);
    }
    final ask = was.viewMode == ViewMode.columns && _leaveColumns(ses);
    final s = ses.state;
    var next = s.copyWith(viewMode: mode);
    if (mode.byPath && !was.viewMode.byPath) {
      next = next.copyWith(
        selected: const {},
        tree: s.tree.copyWith(
          selected: {for (final n in s.selected) joinPath(s.path, n)},
        ),
      );
    } else if (!mode.byPath && was.viewMode.byPath) {
      next = next.copyWith(
        selected: {
          for (final p in s.tree.selected)
            if (parentOf(p) == s.path) leafOf(p),
        },
        tree: s.tree.copyWith(selected: const {}, clearCursor: true),
      );
    }
    ses.state = _selectVisible(next);
    if (ask) unawaited(_load(ses));
  }

  /// Give every tab the view that layouts sharing [to] remember, and note the
  /// one it had for those sharing [from]. See [viewScopeOf].
  void changeViewScope(String from, String to) {
    if (from == to) return;
    final memory = ref.read(viewMemoryProvider);
    for (final ses in _sessions) {
      final s = ses.state;
      ses.views[from] = _viewOf(s);
      final own = memory[viewKey(to, s.remote?.name ?? '')] ?? ses.views[to];
      final view =
          own ??
          // These belong to the layout that is going away.
          (s.viewMode == ViewMode.columns ||
                  s.viewMode == ViewMode.gallery ||
                  s.viewMode == ViewMode.tree && _foldsIn(from) != null
              ? _viewOf(s.copyWith(viewMode: ViewMode.list))
              : _viewOf(s));
      final mode = _allowedHere(_viewModeFrom(view.viewMode), to);
      if (mode != s.viewMode) _putMode(ses, mode);
      final (least, most) = gridSizesIn(to);
      var key = _sortKeyFrom(view.sortKey);
      var up = view.ascending;
      var size = view.gridSize;
      if (own == null) {
        // Not every layout has this order, or tiles that small or large.
        if (key == SortKey.type && !sortsByTypeIn(to)) {
          (key, up) = (SortKey.name, true);
        }
        size = size.clamp(least, most).toDouble();
      }
      ses.state = ses.state.copyWith(gridSize: size, listSize: view.listSize);
      if (key != s.sortKey || up != s.ascending) {
        ses.state = _sorted(ses.state, key, up);
        ses.columns?.setOrder(PaneColumns._orderOf(ses));
      }
    }
    _publish();
  }

  static ViewPref _viewOf(BrowserState s) => ViewPref(
    viewMode: s.viewMode.name,
    sortKey: s.sortKey.name,
    ascending: s.ascending,
    gridSize: s.gridSize,
    listSize: s.listSize,
  );

  /// Set the grid tile target width (density), clamped to what the layout in use
  /// has, or to [most] where its tiles can be larger.
  void setGridSize(double px, {double? most}) {
    final (least, top) = gridSizesIn(
      viewScopeOf(ref.read(arrangedLayoutProvider)),
    );
    _set(state.copyWith(gridSize: px.clamp(least, most ?? top).toDouble()));
    _rememberView();
  }

  /// The same for the icons of the list: [BrowserState.listSize].
  void setListSize(double px) {
    _set(state.copyWith(listSize: px.clamp(16, 64).toDouble()));
    _rememberView();
  }

  /// Sort by [key]; tapping the active column flips direction. The tree's
  /// cached listings are re-sorted too, each within its own parent — a sort
  /// that flattened the hierarchy is the first thing a user would notice.
  ///
  /// With [ascending] the direction is that, whatever it was.
  void setSort(SortKey key, {bool? ascending}) {
    final asc = ascending ?? (key != state.sortKey || !state.ascending);
    final remote = state.remote;
    final sizes =
        key == SortKey.size && remote != null && ref.exists(folderSizesProvider)
        ? ref.read(folderSizesProvider.notifier).known(remote)
        : const <String, int>{};
    _set(_sorted(state.copyWith(orderedFolderSizes: sizes), key, asc));
    _s.columns?.setOrder(PaneColumns._orderOf(_s));
    _rememberView();
  }

  static BrowserState _sorted(BrowserState s, SortKey key, bool asc) {
    final next = s.copyWith(sortKey: key, ascending: asc);
    // The columns put their files in order themselves.
    if (s.columns != null) return next;
    final tree = s.tree;
    return next.copyWith(
      entries: next.ordered(s.path, s.entries),
      tree: tree.children.isEmpty
          ? tree
          : tree.copyWith(
              children: {
                for (final e in tree.children.entries)
                  e.key: next.ordered(e.key, e.value),
              },
            ),
    );
  }

  static BrowserState _sortedAgain(BrowserState s) =>
      _sorted(s, s.sortKey, s.ascending);

  // ── tree view ──────────────────────────────────────────────────────────────

  /// Open [folder] (a full path). Lists it on its FIRST expand only; a folder
  /// whose listing is cached or already in flight costs nothing. In columns it
  /// becomes the last one.
  Future<void> expandNode(String folder) async {
    if (_inColumns(_s)) return openColumn(folder, select: false);
    final tree = state.tree;
    if (!tree.expanded.contains(folder)) {
      _setTree(_s, (t) => t.copyWith(expanded: {...t.expanded, folder}));
    }
    if (tree.children[folder] == null && !tree.loading.contains(folder)) {
      await _loadTreeFolder(folder);
    }
  }

  /// Close [folder]. Its listing stays cached. Selected rows beneath it leave
  /// the selection — they are no longer on screen, and a later bulk Delete
  /// must not purge what the user cannot see; the cursor climbs to the folder.
  void collapseNode(String folder) {
    if (_inColumns(_s)) return closeColumnsAfter(parentOf(folder));
    _setTree(_s, (t) {
      final cursor = t.cursor;
      return t.copyWith(
        expanded: {...t.expanded}..remove(folder),
        selected: {
          for (final p in t.selected)
            if (!isUnder(p, folder)) p,
        },
        cursor: cursor != null && isUnder(cursor, folder) ? folder : cursor,
      );
    });
  }

  Future<void> toggleExpand(String folder) async {
    if (state.tree.expanded.contains(folder)) {
      collapseNode(folder);
    } else {
      await expandNode(folder);
    }
  }

  /// Re-list ONE folder after an operation touched it — the root through the
  /// ordinary load, anything deeper through its own. A collapsed folder just
  /// forgets its listing so the next expand fetches it fresh. [tab] is as for
  /// [refresh].
  Future<void> reloadTreeFolder(String folder, {Object? tab}) async {
    final ses = tab is _Session ? tab : _s;
    if (!_isOpen(ses)) return;
    if (_inColumns(ses)) return _reloadColumns(ses, [folder]);
    if (folder == ses.state.path) {
      await refresh(tab: ses);
      return;
    }
    if (!ses.state.tree.expanded.contains(folder)) {
      _setTree(
        ses,
        (t) => t.copyWith(
          children: {...t.children}..remove(folder),
          errors: {...t.errors}..remove(folder),
        ),
      );
      return;
    }
    await _loadTreeFolder(folder, ses);
  }

  void toggleTreeSelect(String fullPath) {
    if (_s.columns case final view?) return view.click(fullPath, toggle: true);
    _setTree(_s, (t) {
      final next = Set<String>.from(t.selected);
      return t.copyWith(
        selected: next.remove(fullPath)
            ? withoutFoldersOf(next, [fullPath])
            : (next..add(fullPath)),
        cursor: fullPath,
      );
    });
  }

  /// Replace the tree selection with [fullPath] and put the cursor on it.
  void selectTreeOnly(String fullPath) => _inColumns(_s)
      ? _selectInColumns(fullPath)
      : _setTree(_s, (t) => t.copyWith(selected: {fullPath}, cursor: fullPath));

  void setTreeCursor(String? fullPath) {
    // In columns the keyboard is where the selection is.
    if (_inColumns(_s)) return;
    _setTree(
      _s,
      (t) => fullPath == null
          ? t.copyWith(clearCursor: true)
          : t.copyWith(cursor: fullPath),
    );
  }

  /// Commit a tree change to [ses] — which may no longer be the active tab by
  /// the time an async listing lands, so the emit is conditional.
  void _setTree(_Session ses, TreeState Function(TreeState) fn) {
    final s = ses.state;
    ses.state = s.copyWith(tree: fn(s.tree));
    _changed(ses);
  }

  /// One `operations/list` for [folder], committed to the tab that asked for
  /// it — and only if nothing overtook it (see `_Session.treeGen`).
  Future<void> _loadTreeFolder(String folder, [_Session? of]) async {
    final ses = of ?? _s;
    final remote = ses.state.remote;
    final client = ref.read(engineControllerProvider).client;
    if (remote == null || remote == startupCloudFolder) return;
    final local = client == null ? listBeforeEngine(remote, folder) : null;
    if (client == null && local == null) {
      _setTree(
        ses,
        (t) => t.copyWith(errors: {...t.errors, folder: 'Engine not ready'}),
      );
      return;
    }
    if (local != null) ses.listedBeforeEngine = true;
    final gen = ++ses.treeSeq;
    ses.treeGen[folder] = gen;
    // A new listing of this folder supersedes the old one and its date job.
    ses.treeListingJobs.remove(folder)?.stop();
    ses.treeDatesJobs.remove(folder)?.stop();
    FolderListJob? job;
    if (local == null) {
      job = FolderListJob(client: client!, remote: remote, folder: folder);
      ses.treeListingJobs[folder] = job;
    }
    _setTree(
      ses,
      (t) => t.copyWith(
        loading: {...t.loading, folder},
        // Over rows that stay on screen the error stays too, as at the root.
        errors: t.children[folder] != null
            ? null
            : ({...t.errors}..remove(folder)),
      ),
    );
    bool superseded() =>
        ses.state.remote != remote || ses.treeGen[folder] != gen;
    final flags = _hiddenFlags(remote, [folder]);
    try {
      final entries = await ref
          .read(closedFolderCheckProvider)
          .listing(remote, folder, local ?? job!.run());
      final flagged = flags == null ? null : await flags;
      if (superseded()) return;
      if (identical(ses.treeListingJobs[folder], job)) {
        ses.treeListingJobs.remove(folder);
      }
      final list = _knowing(ses, flagged).ordered(folder, entries);
      final t = ses.state.tree;
      _commit(
        ses,
        _selectVisible(
          ses.state.copyWith(
            hidden: flagged == null
                ? null
                : ses.state.hidden.withFlags(flagged),
            tree: withoutGone(t, folder, {for (final f in list) f.name})
                .copyWith(
                  children: {...t.children, folder: list},
                  loading: {...t.loading}..remove(folder),
                  errors: {...t.errors}..remove(folder),
                ),
          ),
        ),
      );
      _replaceDatesInBackground(
        ses,
        remote,
        client,
        folder,
        entries,
        gen,
        tree: true,
      );
    } on FolderListCancelled {
      if (ses.treeGen[folder] == gen) {
        if (identical(ses.treeListingJobs[folder], job)) {
          ses.treeListingJobs.remove(folder);
        }
        _setTree(
          ses,
          (t) => t.loading.contains(folder)
              ? t.copyWith(loading: {...t.loading}..remove(folder))
              : t,
        );
      }
      return;
    } catch (e) {
      if (superseded()) return;
      if (identical(ses.treeListingJobs[folder], job)) {
        ses.treeListingJobs.remove(folder);
      }
      final message = listingFailure(ref, remote, e);
      final missing = looksLikeMissingFolder(message);
      _setTree(
        ses,
        (t) => (missing ? withoutGone(t, folder, const {}) : t).copyWith(
          children: missing ? ({...t.children}..remove(folder)) : null,
          errors: {...t.errors, folder: message},
          loading: {...t.loading}..remove(folder),
        ),
      );
    }
  }

  /// If [remote] lists with server dates, fetch the real dates in a background
  /// job for folders up to [kRealDateFolderLimit] rows, and stop it when the
  /// folder is left or listed again. Bigger folders keep the upload date.
  void _replaceDatesInBackground(
    _Session ses,
    Remote remote,
    RcloneClient? client,
    String folder,
    List<RcloneFile> entries,
    int gen, {
    bool tree = false,
  }) {
    if (client == null ||
        !usesServerDates(remote) ||
        entries.isEmpty ||
        entries.length > kRealDateFolderLimit) {
      return;
    }
    final dates = RealDatesJob(client: client, remote: remote, folder: folder);
    if (tree) {
      ses.treeDatesJobs[folder]?.stop();
      ses.treeDatesJobs[folder] = dates;
    } else {
      ses.datesJob?.stop();
      ses.datesJob = dates;
    }
    unawaited(
      dates.run().then(
        (real) {
          if (tree
              ? ses.treeDatesJobs[folder] != dates
              : ses.datesJob != dates) {
            return;
          }
          if (tree) {
            ses.treeDatesJobs.remove(folder);
            if (ses.treeGen[folder] != gen || ses.state.remote != remote) {
              return;
            }
            final t = ses.state.tree;
            final rows = t.children[folder];
            if (rows == null) return;
            final updated = applyRealDates(rows, real);
            final ordered = ses.state.ordered(folder, updated);
            _commit(
              ses,
              ses.state.copyWith(
                tree: t.copyWith(children: {...t.children, folder: ordered}),
              ),
            );
          } else {
            ses.datesJob = null;
            if (ses.state.remote != remote || ses.state.path != folder) return;
            final updated = applyRealDates(ses.state.entries, real);
            _commit(
              ses,
              ses.state.copyWith(entries: ses.state.ordered(folder, updated)),
            );
          }
        },
        onError: (_) {
          if (tree) {
            if (identical(ses.treeDatesJobs[folder], dates)) {
              // Keep the server dates; the folder still shows them.
              ses.treeDatesJobs.remove(folder);
            }
          } else if (identical(ses.datesJob, dates)) {
            ses.datesJob = null;
          }
        },
      ),
    );
  }

  /// List the folder of [of] (the active tab when null), committed to that
  /// tab, which may no longer be the active one when the reply lands.
  Future<void> _load([_Session? of, bool allowFallthrough = true]) async {
    final ses = of ?? _s;
    void commit(BrowserState s) => _commit(ses, s);

    // A failed refresh keeps the rows it could not replace (the pane marks them
    // as possibly out of date) unless the folder itself is gone. Rows that go
    // take the selection with them: it would come back with the names.
    void fail(String message) {
      final s = ses.state;
      commit(
        s.entries.isNotEmpty && !looksLikeMissingFolder(message)
            ? s.copyWith(
                loading: false,
                error: message,
                clearListingCount: true,
              )
            : s.copyWith(
                entries: const [],
                selected: const {},
                tree: s.tree.copyWith(selected: const {}, clearCursor: true),
                loading: false,
                error: message,
                clearListingCount: true,
                clearBigFolder: true,
                hiddenUndecryptable: 0,
              ),
      );
    }

    // Loads overlap (fast folder clicks, a pull-to-refresh, the jobs-done
    // auto-refresh, or slow cloud lists racing thumbnail traffic on the one
    // engine), and whichever RPC returns last would otherwise win — clobbering
    // the current folder with a stale/empty response and flashing "Empty
    // folder". Going to another folder drops everything still in flight
    // ([_Session.dropLoads]). Refreshing the SAME folder does not: its earlier
    // reply is still a listing of this folder, and insisting on the last one
    // would leave the pane waiting for as long as finishing transfers keep
    // refreshing it faster than the remote answers.
    final gen = ++ses.loadGen;
    final changes = ref.read(_changesProvider);
    bool outdated() => gen <= ses.loadShown;
    final remote = ses.state.remote;
    final client = ref.read(engineControllerProvider).client;
    if (remote == startupCloudFolder) return;
    final path = ses.state.path;
    final local = remote != null && client == null
        ? listBeforeEngine(remote, path)
        : null;
    if (remote == null || (client == null && local == null)) {
      ses.loadShown = gen;
      fail('Engine not ready');
      return;
    }
    if (local != null) ses.listedBeforeEngine = true;
    // Sample the undecryptable-name counter across the request. rclone answers
    // 200 with the surviving entries and says nothing about the ones it dropped,
    // so the count of notices the engine emitted WHILE this listing ran is the
    // only way to know the list came back short.
    final skipsBefore = undecryptableNameCount;
    final flags = _hiddenFlags(remote, [path]);
    // A refresh of the same folder keeps the earlier listing job running: its
    // answer may arrive first and still ends the wait. Going to another folder
    // or closing the tab stops them through [dropLoads]/[stopListingJobs].
    final oldPartial = ses.state.bigFolder;
    final refreshPartial =
        allowFallthrough &&
        local == null &&
        oldPartial != null &&
        oldPartial.incomplete &&
        ses.state.entries.isNotEmpty;
    ses.paging?.pager.dispose();
    ses.paging = null;
    ses.datesJob?.stop();
    ses.datesJob = null;
    if (refreshPartial) {
      final done = await _refreshBigFolder(
        ses,
        remote,
        client!,
        path,
        gen,
        changes,
        oldPartial,
      );
      if (done) return;
      allowFallthrough = false;
    }
    FolderListJob? job;
    Timer? pagingTimer;
    if (local == null) {
      final group = 'airclone-browse-${++_listGroupSeq}';
      late final FolderListJob created;
      created = FolderListJob(
        client: client!,
        remote: remote,
        folder: path,
        group: group,
        onProgress: (count) {
          if (outdated() ||
              !identical(ses.listingJob, created) ||
              created.done) {
            return;
          }
          if (ses.state.listingCount == count) return;
          commit(ses.state.copyWith(listingCount: count));
        },
      );
      job = created;
      ses.listingJob = created;
      ses.listingJobs.add(created);
      if (ses.state.listingCount != null) {
        commit(ses.state.copyWith(clearListingCount: true));
      }
      var pageable = false;
      if (allowFallthrough &&
          remote.type == 's3' &&
          !remote.temporary &&
          !kIsWeb &&
          (ses.state.entries.isEmpty ||
              (ses.state.bigFolder?.incomplete ?? false))) {
        try {
          pageable = s3FolderTarget(path) != null;
        } on S3PagingException {
          pageable = false;
        }
      }
      if (pageable) {
        pagingTimer = Timer(bigFolderFallthrough, () {
          unawaited(
            _maybeFallThrough(ses, remote, client, path, gen, job!, changes),
          );
        });
      }
    }
    try {
      final entries = await ref
          .read(closedFolderCheckProvider)
          .listing(remote, path, local ?? job!.run());
      final flagged = flags == null ? null : await flags;
      if (outdated()) return;
      ses.loadShown = gen;
      ses.listedAt = changes;
      if (job != null) {
        ses.listingJobs.remove(job);
        if (identical(ses.listingJob, job)) ses.listingJob = null;
      }
      if (local == null) {
        ref
            .read(folderPreviewServiceProvider)
            .folderListed(remote, path, entries);
      }
      final list = _knowing(ses, flagged).ordered(path, entries);
      final names = {for (final f in list) f.name};
      commit(
        _selectVisible(
          ses.state.copyWith(
            entries: list,
            hidden: flagged == null
                ? null
                : ses.state.hidden.withFlags(flagged),
            // For the cursor, which [_selectVisible] leaves alone.
            tree: withoutGone(ses.state.tree, path, names),
            loading: false,
            clearError: true,
            clearListingCount: true,
            clearBigFolder: true,
            hiddenUndecryptable: hiddenForBackend(
              remote.type,
              skipsBefore,
              undecryptableNameCount,
            ),
          ),
        ),
      );
      if (local == null) {
        _replaceDatesInBackground(ses, remote, client, path, entries, gen);
      }
    } on FolderListCancelled {
      return;
    } catch (e) {
      if (outdated()) return;
      // Keep a listing that is on screen until the newer request has answered.
      if (gen < ses.loadGen && ses.state.entries.isNotEmpty) return;
      ses.loadShown = gen;
      fail(listingFailure(ref, remote, e));
    } finally {
      pagingTimer?.cancel();
      if (job != null) {
        ses.listingJobs.remove(job);
        if (identical(ses.listingJob, job)) ses.listingJob = null;
      }
    }
  }

  /// After the normal listing has not answered in time, try direct S3 paging.
  /// Only a plain S3 remote with static keys starts it; otherwise step 1 goes
  /// on untouched. The key is read only here, when paging actually starts.
  Future<void> _maybeFallThrough(
    _Session ses,
    Remote remote,
    RcloneClient client,
    String path,
    int gen,
    FolderListJob job,
    int changes,
  ) async {
    bool completeOnScreen() =>
        ses.state.entries.isNotEmpty &&
        !(ses.state.bigFolder?.incomplete ?? false);
    if (ses.loadGen != gen ||
        ses.loadShown >= gen ||
        job.done ||
        completeOnScreen()) {
      return;
    }
    S3Pager? pager;
    try {
      pager = await S3Pager.forRemote(
        client,
        remote,
        engineFlags: ref.read(engineFlagsProvider),
      );
    } catch (_) {
      pager = null;
    }
    if (pager == null) return;
    if (ses.loadGen != gen ||
        ses.loadShown >= gen ||
        job.done ||
        completeOnScreen()) {
      pager.dispose();
      return;
    }
    BigFolderPagingSession session;
    try {
      session = BigFolderPagingSession(
        pager: pager,
        remote: remote,
        folder: path,
        startsWith: '',
      );
    } on S3PagingException {
      pager.dispose();
      return;
    }
    for (final j in [...ses.listingJobs]) {
      j.stop();
    }
    ses.listingJobs.clear();
    ses.listingJob = null;
    ses.loadShown = gen;
    ses.paging = session;
    _commit(
      ses,
      ses.state.copyWith(
        entries: const [],
        selected: const {},
        loading: true,
        clearError: true,
        clearListingCount: true,
        bigFolder: const BigFolderState(loading: true, more: true),
      ),
    );
    await _pumpBigFolder(
      ses,
      session,
      gen,
      remote,
      path,
      client,
      changes,
      firstChunk: true,
    );
  }

  /// Load one more chunk of a partial S3 folder (scroll near the end, or Load
  /// more). Never holds more than [kBigFolderMaxRows] rows.
  Future<void> loadMoreBigFolder() async {
    final ses = _s;
    final session = ses.paging;
    final remote = ses.state.remote;
    final client = ref.read(engineControllerProvider).client;
    final bf = ses.state.bigFolder;
    if (session == null ||
        remote == null ||
        client == null ||
        bf == null ||
        !session.more ||
        bf.loading ||
        bf.stopped ||
        bf.capped ||
        bf.unsupportedName ||
        bf.refreshError ||
        bf.filterError) {
      return;
    }
    final path = ses.state.path;
    final gen = ses.loadGen;
    _commit(
      ses,
      ses.state.copyWith(
        bigFolder: bf.copyWith(loading: true, loadError: false),
      ),
    );
    await _pumpBigFolder(
      ses,
      session,
      gen,
      remote,
      path,
      client,
      ses.listedAt ?? ref.read(_changesProvider),
      firstChunk: false,
    );
  }

  /// Ask S3 again with a name prefix (the "Name starts with" field).
  Future<void> setBigFolderStartsWith(String raw) async {
    final ses = _s;
    final remote = ses.state.remote;
    final client = ref.read(engineControllerProvider).client;
    final path = ses.state.path;
    final bf = ses.state.bigFolder;
    if (remote == null || client == null || bf == null) return;
    final starts = raw.trim();
    if (starts.isNotEmpty) {
      try {
        checkS3NameParts(starts);
      } on S3PagingException {
        _commit(
          ses,
          ses.state.copyWith(
            bigFolder: bf.copyWith(
              nameError: 'That name cannot be used to filter here.',
              refreshError: false,
              filterError: false,
            ),
          ),
        );
        return;
      }
    }
    if (starts == bf.startsWith && bf.nameError == null && !bf.filterError) {
      return;
    }
    final gen = ++ses.loadGen;
    final oldMark = bf;
    final hadRows = ses.state.entries.isNotEmpty;
    final old = ses.paging;
    ses.paging = null;
    old?.pager.dispose();
    // Keep the rows and selection on screen while the new prefix is fetched.
    _commit(
      ses,
      ses.state.copyWith(
        loading: true,
        clearError: true,
        bigFolder: oldMark.copyWith(
          loading: true,
          more: true,
          capped: false,
          stopped: false,
          loadError: false,
          refreshError: false,
          filterError: false,
          startsWith: starts,
          filterText: '',
          unsupportedName: false,
          clearNameError: true,
        ),
      ),
    );
    bool stale() =>
        ses.loadGen != gen ||
        ses.state.remote != remote ||
        ses.state.path != path;
    Future<void> failed() async {
      if (stale()) return;
      if (hadRows) {
        _commit(
          ses,
          ses.state.copyWith(
            loading: false,
            clearListingCount: true,
            bigFolder: oldMark.copyWith(
              loading: false,
              loadError: false,
              refreshError: false,
              filterError: true,
              filterText: starts,
              clearNameError: true,
            ),
          ),
        );
        return;
      }
      _commit(ses, ses.state.copyWith(loading: true, clearBigFolder: true));
      await _load(ses, false);
    }

    S3Pager? pager;
    try {
      pager = await S3Pager.forRemote(
        client,
        remote,
        engineFlags: ref.read(engineFlagsProvider),
      );
    } catch (_) {
      pager = null;
    }
    if (stale()) {
      pager?.dispose();
      return;
    }
    if (pager == null) {
      await failed();
      return;
    }
    BigFolderPagingSession session;
    try {
      session = BigFolderPagingSession(
        pager: pager,
        remote: remote,
        folder: path,
        startsWith: starts,
      );
    } on S3PagingException {
      pager.dispose();
      await failed();
      return;
    }
    ses.paging = session;
    await _pumpBigFolder(
      ses,
      session,
      gen,
      remote,
      path,
      client,
      ref.read(_changesProvider),
      firstChunk: true,
      filterAttempt: starts,
      previousMark: hadRows ? oldMark : null,
    );
  }

  /// Stop paging; loaded rows stay, still marked as a part of the folder.
  void stopBigFolder() {
    final ses = _s;
    final session = ses.paging;
    if (session == null) return;
    ses.paging = null;
    session.pager.dispose();
    final bf = ses.state.bigFolder ?? const BigFolderState();
    ses.loadShown = ses.loadGen;
    _commit(
      ses,
      ses.state.copyWith(
        loading: false,
        clearListingCount: true,
        bigFolder: bf.copyWith(
          loading: false,
          stopped: true,
          loadError: false,
          refreshError: false,
          filterError: false,
        ),
      ),
    );
  }

  /// Refresh a folder already shown as a partial listing: keep its rows and
  /// partial mark while the first new chunk loads, and ask S3 at once instead
  /// of waiting for step 1's timeout. Returns false only when step 1 should
  /// take over; an overtaken refresh or a failure over existing rows is
  /// handled here and returns true.
  Future<bool> _refreshBigFolder(
    _Session ses,
    Remote remote,
    RcloneClient client,
    String path,
    int gen,
    int changes,
    BigFolderState oldMark,
  ) async {
    bool stale() =>
        ses.loadGen != gen ||
        ses.state.remote != remote ||
        ses.state.path != path;
    S3Pager? pager;
    try {
      pager = await S3Pager.forRemote(
        client,
        remote,
        engineFlags: ref.read(engineFlagsProvider),
      );
    } catch (_) {
      pager = null;
    }
    if (stale()) {
      pager?.dispose();
      return true;
    }
    Future<void> failed() async {
      if (stale()) return;
      _commit(
        ses,
        ses.state.copyWith(
          loading: false,
          clearListingCount: true,
          bigFolder: oldMark.copyWith(
            loading: false,
            loadError: false,
            refreshError: true,
            filterError: false,
            clearNameError: true,
          ),
        ),
      );
    }

    if (pager == null) {
      await failed();
      return true;
    }
    BigFolderPagingSession session;
    try {
      session = BigFolderPagingSession(
        pager: pager,
        remote: remote,
        folder: path,
        startsWith: oldMark.startsWith,
      );
    } on S3PagingException {
      pager.dispose();
      await failed();
      return true;
    }
    ses.paging = session;
    _commit(
      ses,
      ses.state.copyWith(
        bigFolder: oldMark.copyWith(
          loading: true,
          more: true,
          capped: false,
          stopped: false,
          loadError: false,
          refreshError: false,
          filterError: false,
          clearNameError: true,
        ),
      ),
    );
    List<RcloneFile> chunk;
    try {
      chunk = await session.loadChunk(
        wantRows: kBigFolderFirstChunk,
        currentRows: 0,
      );
    } catch (_) {
      if (identical(ses.paging, session)) ses.paging = null;
      session.pager.dispose();
      if (stale()) return true;
      await failed();
      return true;
    }
    if (stale() || !identical(ses.paging, session)) {
      if (identical(ses.paging, session)) ses.paging = null;
      session.pager.dispose();
      return true;
    }
    if (oldMark.startsWith.isEmpty && chunk.isEmpty) {
      ses.paging = null;
      session.pager.dispose();
      ses.loadShown = gen;
      ses.listedAt = changes;
      _commit(
        ses,
        _selectVisible(
          ses.state.copyWith(
            entries: const [],
            loading: false,
            clearError: true,
            clearListingCount: true,
            hiddenUndecryptable: 0,
            clearBigFolder: true,
          ),
        ),
      );
      return true;
    }
    final doneAll = !session.more && !session.capped;
    final wholeFolder = doneAll && session.startsWith.isEmpty;
    final BigFolderState? bf = wholeFolder
        ? null
        : BigFolderState(
            more: session.more,
            loading: false,
            capped: session.capped,
            stopped: false,
            startsWith: session.startsWith,
          );
    var next = ses.state.copyWith(
      entries: chunk,
      loading: false,
      clearError: true,
      clearListingCount: true,
      hiddenUndecryptable: 0,
      bigFolder: bf,
      clearBigFolder: bf == null,
    );
    if (!(ses.state.sortKey == SortKey.name && ses.state.ascending)) {
      next = next.copyWith(entries: next.ordered(path, chunk));
    }
    ses.loadShown = gen;
    ses.listedAt = changes;
    _commit(ses, _selectVisible(next));
    if (!session.more) {
      ses.paging = null;
      session.pager.dispose();
    }
    if (wholeFolder) {
      ref.read(folderPreviewServiceProvider).folderListed(remote, path, chunk);
      _replaceDatesInBackground(ses, remote, client, path, chunk, gen);
    }
    return true;
  }

  Future<void> _pumpBigFolder(
    _Session ses,
    BigFolderPagingSession session,
    int gen,
    Remote remote,
    String path,
    RcloneClient client,
    int changes, {
    required bool firstChunk,
    String? filterAttempt,
    BigFolderState? previousMark,
  }) async {
    bool current() =>
        identical(ses.paging, session) &&
        ses.loadGen == gen &&
        ses.state.remote == remote &&
        ses.state.path == path;
    try {
      final chunk = await session.loadChunk(
        wantRows: firstChunk ? kBigFolderFirstChunk : kBigFolderChunk,
        currentRows: ses.state.entries.length,
      );
      if (!current()) return;
      if (firstChunk && session.startsWith.isEmpty && chunk.isEmpty) {
        throw const S3PagingException('empty listing');
      }
      final existing = ses.state.entries;
      final combined = firstChunk ? chunk : [...existing, ...chunk];
      final doneAll = !session.more && !session.capped;
      final wholeFolder = doneAll && session.startsWith.isEmpty;
      final BigFolderState? bf = wholeFolder
          ? null
          : BigFolderState(
              more: session.more,
              loading: false,
              capped: session.capped,
              stopped: false,
              startsWith: session.startsWith,
            );
      final inS3NameOrder =
          ses.state.sortKey == SortKey.name && ses.state.ascending;
      final List<RcloneFile> orderedList;
      if (inS3NameOrder) {
        orderedList = firstChunk ? chunk : mergeS3Ordered(existing, chunk);
      } else {
        orderedList = const [];
      }
      var next = ses.state.copyWith(
        entries: combined,
        loading: false,
        clearError: true,
        clearListingCount: true,
        hiddenUndecryptable: 0,
        bigFolder: bf,
        clearBigFolder: bf == null,
      );
      next = next.copyWith(
        entries: inS3NameOrder ? orderedList : next.ordered(path, combined),
      );
      if (wholeFolder) {
        final names = {for (final f in combined) f.name};
        next = next.copyWith(tree: withoutGone(next.tree, path, names));
      }
      _commit(ses, _selectVisible(next));
      if (!session.more) {
        // The pager is finished (or capped). Release its key; a later filter
        // change reads the key again only when paging starts anew.
        ses.paging = null;
        session.pager.dispose();
      }
      if (wholeFolder) {
        ses.loadShown = gen;
        ses.listedAt = changes;
        ref
            .read(folderPreviewServiceProvider)
            .folderListed(remote, path, combined);
        _replaceDatesInBackground(ses, remote, client, path, combined, gen);
      }
    } catch (e) {
      if (!current()) return;
      final unsupported =
          e is S3UnsupportedNameException ||
          (e is BigFolderChunkInterrupted && e.unsupportedName);
      if (firstChunk) {
        if (filterAttempt != null && previousMark != null) {
          // A new prefix failed while the folder was already on screen: keep
          // the old rows, mark and text; Try again retries the prefix.
          ses.paging = null;
          session.pager.dispose();
          _commit(
            ses,
            ses.state.copyWith(
              loading: false,
              clearListingCount: true,
              bigFolder: previousMark.copyWith(
                loading: false,
                loadError: false,
                refreshError: false,
                filterError: true,
                filterText: filterAttempt,
                clearNameError: true,
              ),
            ),
          );
          return;
        }
        // Only an error in the first chunk, with nothing on screen yet, goes
        // back to step 1 without a word.
        ses.paging = null;
        session.pager.dispose();
        _commit(
          ses,
          ses.state.copyWith(
            entries: const [],
            selected: const {},
            loading: true,
            clearError: true,
            clearListingCount: true,
            clearBigFolder: true,
          ),
        );
        unawaited(_load(ses, false));
        return;
      }
      // A later chunk never clears what is on screen. Rows fetched before the
      // failed page stay; the token still points at that page.
      final rows = e is BigFolderChunkInterrupted
          ? e.rows
          : const <RcloneFile>[];
      final existing = ses.state.entries;
      final combined = [...existing, ...rows];
      final inS3NameOrder =
          ses.state.sortKey == SortKey.name && ses.state.ascending;
      if (unsupported) {
        ses.paging = null;
        session.pager.dispose();
        final bf = (ses.state.bigFolder ?? const BigFolderState(more: true))
            .copyWith(
              loading: false,
              loadError: false,
              more: false,
              unsupportedName: true,
            );
        var next = ses.state.copyWith(
          entries: combined,
          loading: false,
          clearError: true,
          clearListingCount: true,
          bigFolder: bf,
        );
        next = next.copyWith(
          entries: inS3NameOrder
              ? mergeS3Ordered(existing, rows)
              : next.ordered(path, combined),
        );
        _commit(ses, _selectVisible(next));
        return;
      }
      final bf = (ses.state.bigFolder ?? const BigFolderState(more: true))
          .copyWith(loading: false, loadError: true);
      var next = ses.state.copyWith(
        entries: combined,
        loading: false,
        clearError: true,
        clearListingCount: true,
        bigFolder: bf,
      );
      next = next.copyWith(
        entries: inS3NameOrder
            ? mergeS3Ordered(existing, rows)
            : next.ordered(path, combined),
      );
      _commit(ses, _selectVisible(next));
    }
  }
}

/// The two panes of the desktop commander.
final browserAProvider = NotifierProvider<BrowserController, BrowserState>(
  BrowserController.new,
);
final browserBProvider = NotifierProvider<BrowserController, BrowserState>(
  BrowserController.new,
);

/// Which pane is focused (0 = A / left, 1 = B / right). Sidebar clicks and the
/// destination of a "copy between panes" target the active pane.
final activePaneProvider = StateProvider<int>((_) => 0);

/// The provider for a pane index.
NotifierProvider<BrowserController, BrowserState> paneProvider(int index) =>
    index == 0 ? browserAProvider : browserBProvider;

/// App-lifetime FocusNode per pane filter box (Ctrl+F focuses the active pane's).
final paneFilterFocusProvider = Provider.family<FocusNode, int>((ref, index) {
  final node = FocusNode();
  ref.onDispose(node.dispose);
  return node;
});

/// Bumped by Ctrl+L / Alt+D to pop the active pane's address bar into edit
/// mode (the Explorer/Finder "focus the address bar" gesture). The PathBar
/// watches the tick and starts editing when it changes.
final pathEditRequestProvider = StateProvider.family<int, int>(
  (ref, index) => 0,
);

/// App-lifetime ScrollController per pane list view (so type-to-navigate can
/// scroll the active pane to a matched row).
final paneScrollProvider = Provider.family<ScrollController, int>((ref, index) {
  final ctrl = ScrollController();
  ref.onDispose(ctrl.dispose);
  return ctrl;
});

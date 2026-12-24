part of 'browser_controller.dart';

/// One open tab of a pane as a value that can be kept, compared (by identity)
/// and handed to the other pane with everything in it: listing, selection,
/// history, view and any listing still on its way.
extension type PaneTab._(_Session _ses) {
  /// A tab on Home, looking like [like].
  factory PaneTab.home(BrowserState like) => PaneTab._(
    _Session(BrowserState(viewMode: like.viewMode, gridSize: like.gridSize)),
  );

  /// A tab at [path] on [remote], viewed as [saved] says or else like [like].
  /// Nothing is listed until the tab is first in front.
  factory PaneTab.at(
    Remote remote,
    String path, {
    ViewPref? saved,
    required BrowserState like,
  }) {
    final at = BrowserController._cleanPath(path);
    return PaneTab._(
      _Session(
          BrowserState(
            remote: remote,
            path: at,
            viewMode: saved != null
                ? BrowserController._viewModeFrom(saved.viewMode)
                : like.viewMode,
            gridSize: saved?.gridSize ?? like.gridSize,
            listSize: saved?.listSize ?? like.listSize,
            sortKey: saved != null
                ? BrowserController._sortKeyFrom(saved.sortKey)
                : like.sortKey,
            ascending: saved?.ascending ?? like.ascending,
          ),
        )
        ..history = [
          PanePlace(remote, ''),
          if (at.isNotEmpty) PanePlace(remote, at),
        ]
        ..idx = at.isEmpty ? 0 : 1
        ..waiting = true,
    );
  }

  /// A new tab in the same place with the same view, sort and history. It gets
  /// its own listing when first shown. A console gives a new, empty console, and
  /// one below the files stays where it is.
  PaneTab duplicate() {
    if (kind == PaneKind.console) {
      return PaneTab._(
        _Session()
          ..kind = PaneKind.console
          ..consoleId = 'console-${BrowserController._consoleSeq++}',
      );
    }
    final s = view;
    return PaneTab._(
      _Session(
          BrowserState(
            remote: s.remote,
            path: s.path,
            viewMode: s.viewMode,
            gridSize: s.gridSize,
            listSize: s.listSize,
            sortKey: s.sortKey,
            ascending: s.ascending,
            columns: s.columns == null
                ? null
                : ColumnState(first: s.path, openFolder: s.openFolder),
          ),
        )
        ..history = [..._ses.history]
        ..idx = _ses.idx
        ..waiting = s.remote != null,
    );
  }

  /// A new tab on the folder that is open in this one, with the listing it has:
  /// nothing is asked of the remote unless there is none. Nothing is selected in
  /// it. On Home where this one is, or for a console.
  PaneTab sameFolder() {
    final s = view;
    final remote = s.remote;
    if (kind == PaneKind.console || remote == null) return PaneTab.home(s);
    final at = s.openFolder;
    return PaneTab._(
      _Session(
          BrowserState(
            remote: remote,
            path: at,
            entries: s.openEntries,
            viewMode: s.viewMode,
            gridSize: s.gridSize,
            listSize: s.listSize,
            sortKey: s.sortKey,
            ascending: s.ascending,
            hiddenUndecryptable: at == s.path ? s.hiddenUndecryptable : 0,
            hidden: s.hidden,
            order: s.order,
          ),
        )
        ..history = [PanePlace(remote, at)]
        ..listedAt = _ses.listedAt
        ..waiting = _ses.waiting || s.openLoading || s.openError != null,
    );
  }

  /// What the tab shows. The tab-strip fields in it are not filled in.
  BrowserState get view => _ses.state;
  PaneKind get kind => _ses.kind;
  String get consoleId => _ses.consoleId;

  /// On Home: closing this tab loses nothing.
  bool get isHome =>
      kind == PaneKind.browser && view.remote == null && _ses.panelId.isEmpty;

  /// Opened in the background and not listed yet.
  bool get isWaiting => _ses.waiting;

  /// The id of the console below its files, in sight or not. Empty without one.
  String get panelId => _ses.panelId;

  /// Takes the console from below the files and gives it a tab of its own, with
  /// its output and whatever it is running.
  PaneTab takeConsole() {
    final own = _Session()
      ..kind = PaneKind.console
      ..consoleId = _ses.panelId;
    _ses
      ..panelId = ''
      ..panelOpen = false;
    return PaneTab._(own);
  }

  /// Out of sight, but not closed: it keeps everything it shows and asks for
  /// nothing. Once it is in front again it is listed again, as much can have
  /// happened meanwhile.
  void putAside() {
    _ses
      ..cancelScan()
      ..columns?.inFront = false
      ..waiting = view.remote != null;
  }
}

/// A pane's tab list as a whole, for `WindowTabs`, which keeps two of them in
/// step. The one-tab-at-a-time actions are on [BrowserController] itself.
extension PaneTabs on BrowserController {
  List<PaneTab> get openTabs => [for (final s in _sessions) PaneTab._(s)];

  PaneTab get shownTab => PaneTab._(_s);

  /// Make [tabs] this pane's tabs, with [active] in front. Tabs may come from
  /// the other pane. One that is left out is not cleaned up: [releaseTab] is
  /// for closing. Emits nothing when all of it is already so.
  void setTabs(List<PaneTab> tabs, int active) {
    var same = active == _active && tabs.length == _sessions.length;
    for (var i = 0; same && i < tabs.length; i++) {
      same = identical(tabs[i]._ses, _sessions[i]);
    }
    if (same) return;
    _sessions
      ..clear()
      ..addAll([for (final t in tabs) t._ses..pane = this]);
    _active = active;
    _listWaiting();
    _publish();
  }

  /// Stop what [tab] still has running, because it is being closed.
  void releaseTab(PaneTab tab) => _release(tab._ses);
}

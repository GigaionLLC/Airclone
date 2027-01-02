part of 'browser_controller.dart';

/// Shown instead of rows when a listing was stopped before it had any.
const String kListingStopped = 'Stopped before the folder finished loading.';

/// One step of a tab's history: where it was, and how it was left.
@immutable
class PanePlace {
  PanePlace(this.remote, this.path, {this.focused, this.scroll = 0, this.first})
    : visit = _visits++;

  /// The page of places, which belongs to no remote.
  PanePlace.home() : this(null, '');

  const PanePlace._(
    this.visit,
    this.remote,
    this.path,
    this.focused,
    this.scroll,
    this.first,
  );

  static int _visits = 0;

  /// Tells this stay from every other, also from one in the same folder.
  final int visit;

  /// Null for Home.
  final Remote? remote;
  final String path;

  /// The entry the keyboard was on. After going up, the folder that was left.
  /// It may be gone by now, and it is not a selection.
  final String? focused;

  /// How far the files were scrolled.
  final double scroll;

  /// Where the columns began that [path] was the last of. Null for a place that
  /// was not opened in columns: they begin there.
  final String? first;

  bool get isHome => remote == null;
}

/// A tab's history as places, for layouts where Home is a step like any other.
/// The plain [BrowserController.open] and [BrowserController.clear] start a new
/// history instead.
extension PaneHistory on BrowserController {
  /// Every step of the tab in front, oldest first.
  List<PanePlace> get places => List.unmodifiable(_s.history);

  /// The step being shown, as an index into [places].
  int get placeIndex => _s.idx;

  /// The step being shown.
  PanePlace get place => _s.history[_s.idx];

  /// Show step [index] of [places], with one listing however far away it is.
  Future<void> goToPlace(int index) async {
    if (index < 0 || index >= _s.history.length || index == _s.idx) return;
    _s.idx = index;
    final PanePlace(:remote, :path, :first) = place;
    if (remote == null) return _showHome();
    if (remote != _s.state.remote) return _openAt(remote, path, first: first);
    await _navigate(path, record: false, first: first ?? path);
  }

  /// Go to [path] on [remote] as one step, whatever remote is open now. The
  /// path is taken letter by letter, unlike in [BrowserController.navigateTo]:
  /// a remote may hold both `Photos` and `Photos `.
  ///
  /// Columns show all folders from the top of the remote, unless it is a [place]
  /// such as a favorite: that is the first one.
  Future<void> goTo(Remote remote, String path, {bool place = false}) async {
    final first = place ? path : null;
    if (remote == _s.state.remote) return _navigate(path, first: first);
    _s.addStep(PanePlace(remote, path, first: first ?? ''));
    await _openAt(remote, path, first: first ?? '');
  }

  /// Go to Home as a step, so Back returns to the folder.
  void goHome() {
    if (_s.state.remote == null) return;
    _s.addStep(PanePlace.home());
    _showHome();
  }

  /// The folder above, or Home from the top of a remote.
  Future<void> upOrHome() async =>
      (_inColumns(_s) ? _s.state.selectionFolder : _s.state.path).isEmpty
      ? goHome()
      : up();

  void _showHome() {
    _s.leaveRemote();
    _set(
      BrowserState(
        viewMode: _s.state.viewMode,
        gridSize: _s.state.gridSize,
        sortKey: _s.state.sortKey,
        ascending: _s.state.ascending,
      ),
    );
  }

  /// Note how the stay [visit] looks, for when the user comes back to it. Cheap
  /// enough to call on every change; it repaints nothing. A null [focused] or
  /// [scroll] leaves the earlier value.
  void rememberPlace(int visit, {String? focused, double? scroll}) {
    final i = _s.history.lastIndexWhere((p) => p.visit == visit);
    if (i < 0) return;
    final p = _s.history[i];
    _s.history[i] = PanePlace._(
      visit,
      p.remote,
      p.path,
      focused ?? p.focused,
      scroll ?? p.scroll,
      p.first,
    );
  }

  /// Give up on the listings the tab in front is waiting for. Rows on screen
  /// stay; a folder without any says [kListingStopped], as an error, so
  /// everything that offers to try again after one does here too.
  void stop() {
    if (_s.columns case final view?) return view.stop();
    if (_s.paging != null) {
      stopBigFolder();
      return;
    }
    final tree = _s.state.tree;
    if (!_s.state.isListing) return;
    _s
      ..dropLoads()
      ..treeGen.clear();
    _set(
      _s.state.copyWith(
        loading: false,
        clearListingCount: true,
        error: _s.state.loading && _s.state.entries.isEmpty
            ? kListingStopped
            : null,
        tree: tree.copyWith(
          loading: const {},
          errors: {
            ...tree.errors,
            for (final f in tree.loading)
              if (tree.children[f] == null) f: kListingStopped,
          },
        ),
      ),
    );
  }
}

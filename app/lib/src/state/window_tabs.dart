import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../rclone/models/remote.dart';
import 'arranged_layout.dart';
import 'browser_controller.dart';
import 'console/console_controller.dart';
import 'device_form.dart';
import 'engine_controller.dart';
import 'pane_layout.dart';
import 'remotes_provider.dart';
import 'startup_browsing.dart';
import 'view_memory.dart';

/// Window tabs: one row of tabs for the whole window, each holding one or two
/// panes, for a layout that is built that way.
///
/// The two pane controllers stay the only place where folders are listed and
/// tabs live. This class keeps their tab lists **in step**: window tab *i* is
/// tab *i* of pane A plus tab *i* of pane B, both panes always have the same
/// tab in front, and [singlePaneProvider] and [activePaneProvider] describe the
/// window tab in front. So everything that acts on "the active pane" or "the
/// other pane" works unchanged. The content of a tab without a split is always
/// in pane A, and its tab in pane B is an empty Home.
///
/// **Other code acts on a pane directly** (the tab strip, Ctrl+T and Ctrl+W,
/// the command palette, "open in other pane", deleting a remote, the dual-pane
/// button). Those calls are not routed through here. They are accepted
/// afterwards, by comparing the panes with what they should be ([_adopt]). That
/// is the more robust choice: routing holds only while every caller, present
/// and future, remembers to check which layout is on, and one that forgets
/// leaves the lists out of step for good. Comparing holds whoever acted and
/// needs no change in the callers. It also comes early enough: providers tell
/// their listeners synchronously, so the lists agree again before the call that
/// changed them returns. What such a call means here:
///
///  * a new tab in either pane is a new window tab, which comes to the front;
///  * closing a tab in either pane closes the whole window tab;
///  * opening something in the empty pane B splits the window tab;
///  * the dual-pane switch is the split switch.
///
/// **A side that is closed is put aside** ([_Win.aside]), whole, for as long as
/// its window tab is open. It is in neither pane then. [bringBack] shows it
/// again.
///
/// Until [enter] and after [leave] this class listens to nothing and changes
/// nothing. Do not call any of it while widgets are building.
class WindowTabs extends Notifier<WindowTabsState> {
  final List<_Win> _wins = [];
  late _Win _current;
  final List<_Closed> _closed = [];

  /// What the tabs on [startupCloudFolder] stand for.
  final Expando<_Place> _startingClouds = Expando();

  /// From [restore] at the start until [resolveStartingClouds].
  bool _cloudsWait = false;
  final List<ProviderSubscription<Object?>> _subs = [];
  bool _on = false;

  /// True while the panes are being written, when what they emit is our own.
  bool _busy = false;

  /// What was asked for while [_busy], by something that listens to a pane. It
  /// has to wait until both panes are written.
  final List<void Function()> _asked = [];

  /// Whether [enter] or [leave] was called last while [_busy]; null for neither.
  bool? _wantOn;

  /// The [_Win.id] a tab of pane A had when window tabs were last left, so that
  /// closed tabs still find their neighbours after coming back.
  final Expando<int> _idOf = Expando();

  /// The tab of pane B that was the other side of a tab of pane A when window
  /// tabs were last left, and which side was active.
  final Expando<({PaneTab b, int side})> _splitOf = Expando();

  /// The side that was put aside in a tab of pane A when window tabs were last
  /// left. Meanwhile it is a tab of pane B.
  final Expando<({PaneTab tab})> _asideOf = Expando();

  BrowserController get _a => ref.read(browserAProvider.notifier);
  BrowserController get _b => ref.read(browserBProvider.notifier);

  @override
  WindowTabsState build() {
    // A phone that unfolds is a tablet, and is called one.
    ref.listen(deviceFormProvider, (_, _) => _publish());
    ref.onDispose(() {
      _on = false;
      _wins.clear();
      _subs.clear();
    });
    return const WindowTabsState();
  }

  // ── on and off ─────────────────────────────────────────────────────────────

  /// Take over the tabs the panes have now. Nothing is closed or listed again:
  /// pane A's tabs become window tabs; the tab showing in pane B becomes the
  /// split of the current one if both panes were showing. Other tabs that were
  /// split when window tabs were last left are so again; the rest of pane B's
  /// become window tabs of their own, except those on Home, which hold nothing.
  void enter() {
    if (_busy) {
      _wantOn = true;
      return;
    }
    if (_on) return;
    final dual = !ref.read(singlePaneProvider);
    final side = ref.read(activePaneProvider);
    final shownB = _b.shownTab;
    _wins
      ..clear()
      ..addAll([
        for (final t in _a.openTabs) _Win(t, _home(), id: _idOf[t as Object]),
      ]);
    _current = _winOf(_a.shownTab)!;
    var front = _current;
    for (final t in _b.openTabs) {
      final shown = t == shownB;
      if (shown && dual && !_current.isConsole && t.kind == PaneKind.browser) {
        _current
          ..b = t
          ..split = true
          ..side = side;
        continue;
      }
      final was = _wins
          .where(
            (w) => w != _current && !w.split && _splitOf[w.a as Object]?.b == t,
          )
          .firstOrNull;
      if (was != null) {
        was
          ..b = t
          ..split = true
          ..side = _splitOf[was.a as Object]!.side;
        continue;
      }
      final inUse = shown && side == 1;
      final putBy = inUse
          ? null
          : _wins
                .where(
                  (w) => w.aside == null && _asideOf[w.a as Object]?.tab == t,
                )
                .firstOrNull;
      if (putBy != null) {
        putBy.aside = t..putAside();
        continue;
      }
      if (t.isHome && !inUse) continue;
      final w = _Win(t, _home());
      _wins.add(w);
      if (inUse) front = w;
    }
    _current = front;

    _on = true;
    for (final pane in [_a, _b]) {
      pane.onBackgroundTab = _publish;
    }
    _subs.addAll([
      ref.listen<BrowserState>(browserAProvider, (_, _) => _onPane()),
      ref.listen<BrowserState>(browserBProvider, (_, _) => _onPane()),
      ref.listen<int>(activePaneProvider, (_, side) => _onActivePane(side)),
      ref.listen<bool>(
        singlePaneProvider,
        (_, single) => _onSinglePane(single),
      ),
    ]);
    _settle();
  }

  /// Give the panes their own tabs back: every window tab is a tab of pane A,
  /// every split and every side put aside a tab of pane B. Nothing is closed.
  void leave() {
    if (_busy) {
      _wantOn = false;
      return;
    }
    if (!_on) return;
    _on = false;
    for (final s in _subs) {
      s.close();
    }
    _subs.clear();
    for (final pane in [_a, _b]) {
      pane.onBackgroundTab = null;
    }
    final at = _wins.indexOf(_current);
    final others = <PaneTab>[
      for (final w in _wins) ...[if (w.split) w.b, ?w.aside],
    ];
    // The other side of the current tab, or else of the nearest one before it.
    PaneTab? near = _current.split ? _current.b : _current.aside;
    for (var i = at - 1; near == null && i >= 0; i--) {
      if (_wins[i].split) near = _wins[i].b;
    }
    if (near == null) others.insert(0, _current.b);
    for (final w in _wins) {
      _idOf[w.a as Object] = w.id;
      _splitOf[w.a as Object] = w.split ? (b: w.b, side: w.side) : null;
      _asideOf[w.a as Object] = switch (w.aside) {
        final t? => (tab: t),
        null => null,
      };
    }
    _busy = true;
    try {
      _a.setTabs([for (final w in _wins) w.a], at);
      _b.setTabs(others, near == null ? 0 : others.indexOf(near));
    } finally {
      _busy = false;
    }
    _wins.clear();
    state = const WindowTabsState();
    _onOrOff();
  }

  /// Do what [enter] or [leave] could not while the panes were being written.
  void _onOrOff() {
    final want = _wantOn;
    _wantOn = null;
    if (want == null) return;
    want ? enter() : leave();
  }

  // ── what the user does ─────────────────────────────────────────────────────

  void select(int id) => _edit(() => _current = _byId(id) ?? _current);

  void next() => _step(1);
  void previous() => _step(-1);
  void _step(int by) => _edit(
    () => _current = _wins[(_wins.indexOf(_current) + by) % _wins.length],
  );

  /// Open a tab on Home, or at [path] on [remote]. Home goes to the end; a
  /// folder goes right after the current tab and after the ones opened from it
  /// before. In the [background] nothing is listed until the tab is selected.
  void openNew({Remote? remote, String path = '', bool background = false}) =>
      _edit(() {
        final w = _Win(
          remote == null ? _home() : _tabAt(remote, path),
          _home(),
          openedFrom: remote == null ? null : _current.id,
        );
        var at = _wins.length;
        if (remote != null) {
          at = _wins.indexOf(_current) + 1;
          while (at < _wins.length && _wins[at].openedFrom == _current.id) {
            at++;
          }
        }
        _wins.insert(at, w);
        if (!background) _current = w;
      });

  /// A tab at the end on the folder that is open now, without listing it again.
  void openSame() => _edit(() {
    final w = _Win(_current.shown.sameFolder(), _home());
    _wins.add(w);
    _current = w;
  });

  /// A second window tab right after [id], in the same place on both sides. What
  /// was put aside in the first stays there.
  void duplicate(int id) => _edit(() {
    final w = _byId(id);
    if (w == null) return;
    final copy = _Win(_copyOf(w.a), _copyOf(w.b), split: w.split, side: w.side);
    _wins.insert(_wins.indexOf(w) + 1, copy);
    _current = copy;
  });

  /// Close a window tab. Closing the last one leaves a new one on Home.
  void close(int id) => _edit(() {
    final w = _byId(id);
    if (w != null) _close(w);
  });

  /// Closes the tabs in the background that show nothing but this remote.
  void closeOn(String remote) => _edit(() {
    bool on(PaneTab t) => t.view.remote?.name == remote;
    for (final w in _wins.toList()) {
      if (w != _current && on(w.a) && (!w.split || on(w.b))) _close(w);
    }
  });

  void closeOthers(int id) => _edit(() {
    final keep = _byId(id);
    if (keep == null) return;
    _current = keep;
    // From the right, so that reopening puts each back where it was.
    for (final w in _wins.reversed.toList()) {
      if (w != keep) _close(w);
    }
  });

  void closeToRight(int id) => _edit(() {
    final keep = _byId(id);
    if (keep == null) return;
    final from = _wins.indexOf(keep) + 1;
    if (_wins.indexOf(_current) >= from) _current = keep;
    for (final w in _wins.skip(from).toList().reversed) {
      _close(w);
    }
  });

  /// Move a window tab so that it ends up at index [to].
  void move(int id, int to) => _edit(() {
    final w = _byId(id);
    if (w == null) return;
    _wins.remove(w);
    _wins.insert(to.clamp(0, _wins.length), w);
  });

  /// Bring back the tab closed last, both sides and the one put aside, where it
  /// was. Only places are remembered, so it is listed again. A place on a remote that is no longer
  /// set up cannot come back: a split then returns with the other side only,
  /// and a tab with nothing left is passed over for the one closed before it.
  /// [ReopenResult.missing] names those remotes, to tell the user. Asked for
  /// by something that listens to a pane it happens a moment later, and the
  /// result is then empty.
  ReopenResult reopenClosed() {
    final missing = <String>{};
    var reopened = false;
    _edit(() {
      PaneTab? open(_Place? place) {
        if (place == null) return null;
        if (_cloudsWait && !place.remote.isLocal) return _startingCloud(place);
        final remote = _stillThere(place.remote);
        if (remote != null) return _tabAt(remote, place.path);
        missing.add(place.remote.name);
        return null;
      }

      while (_closed.isNotEmpty && !reopened) {
        final c = _closed.removeLast();
        var a = open(c.a);
        final b = open(c.b);
        var aside = open(c.aside);
        if (a == null && b == null) {
          a = aside;
          aside = null;
        }
        if (a == null && b == null) continue;
        final lostSide =
            (c.a != null && a == null) || (c.b != null && b == null);
        final w = c.split && !lostSide
            ? _Win(
                a ?? _home(),
                b ?? _home(),
                split: true,
                side: c.side,
                id: c.id,
              )
            : _Win(a ?? b!, _home(), id: c.id);
        w.aside = aside;
        final left = c.left.map(_byId).nonNulls.firstOrNull;
        _wins.insert(left == null ? 0 : _wins.indexOf(left) + 1, w);
        _current = w;
        reopened = true;
      }
    });
    return (reopened: reopened, missing: missing.toList());
  }

  /// The places that are open, for [restore] in a later run of the app.
  OpenTabs get openTabs {
    final kept = [
      for (final w in _wins)
        if (!w.isConsole) w,
    ];
    ({Remote remote, String path})? place(PaneTab t) => switch (_placeOf(t)) {
      final p? => (remote: p.remote, path: p.path),
      null => null,
    };
    final before = _wins.take(_wins.indexOf(_current));
    return (
      tabs: [
        for (final w in kept)
          (
            a: place(w.a),
            b: w.split ? place(w.b) : null,
            split: w.split,
            side: w.side,
          ),
      ],
      current: before.where((w) => !w.isConsole).length,
    );
  }

  /// Open [saved] in place of the one empty tab the app starts with. Does
  /// nothing once anything else is open. Only what is in front is listed. A
  /// place on a remote that is no longer set up is left out.
  void restore(OpenTabs saved, {bool starting = false}) => _edit(() {
    _cloudsWait = starting;
    final empty = _current;
    if (_wins.length > 1 || empty.split || !empty.a.isHome) return;
    PaneTab? open(({Remote remote, String path})? place) {
      if (place == null) return _home();
      if (starting && !place.remote.isLocal) {
        return _startingCloud(_Place(place.remote, place.path));
      }
      final remote = _stillThere(place.remote);
      return remote == null ? null : _tabAt(remote, place.path);
    }

    _Win? front;
    for (final (i, t) in saved.tabs.indexed) {
      final a = open(t.a);
      final b = t.split ? open(t.b) : null;
      if (a == null && b == null) continue;
      final w = a != null && b != null
          ? _Win(a, b, split: true, side: t.side == 1 ? 1 : 0)
          : _Win(a ?? b!, _home());
      _wins.add(w);
      // The one that was in front, or else the last before it.
      if (i <= saved.current || front == null) front = w;
    }
    if (front == null) return;
    _close(empty);
    _current = front;
  });

  /// Replace only anonymous saved cloud sides. Local panes and their browse
  /// state stay in the same tab even if the user has already started browsing.
  void resolveStartingClouds() => _edit(() {
    _cloudsWait = false;
    PaneTab resolve(PaneTab tab) {
      final place = _startingClouds[tab as Object];
      if (place == null || tab.view.remote != startupCloudFolder) return tab;
      _startingClouds[tab as Object] = null;
      final remote = _stillThere(place.remote);
      return remote == null ? _home() : _tabAt(remote, place.path);
    }

    for (final win in _wins) {
      win
        ..a = resolve(win.a)
        ..b = resolve(win.b);
      if (win.aside case final aside?) win.aside = resolve(aside);
    }
  });

  /// Show the current tab as two sides, or as one. The second starts on Home
  /// and is the active one. Going back to one keeps the active side, unless that
  /// is still on Home and the other is not: so on and off changes nothing. A
  /// console is never split.
  void setSplit(bool split) => _edit(() => _setSplit(split));

  /// Close side [side] of the current split and keep the other. It is put aside.
  void closeSide(int side) => _edit(() => _closeSide(side));

  /// Show the side that was put aside again, in the side that is still on Home.
  /// Does nothing without such a side, or when its remote is gone.
  void bringBack() => _edit(() {
    final w = _current;
    final side = w.emptySide;
    final aside = w.aside;
    if (side == null || aside == null || !_canComeBack(aside)) return;
    side == 0 ? w.a = aside : w.b = aside;
    w
      ..aside = null
      ..side = side;
  });

  /// Make a side of the current split the active one: 0 left, 1 right.
  void setSide(int side) => _edit(() => _setSide(side));

  // ── the work ───────────────────────────────────────────────────────────────

  /// Change the window tabs, then make the panes match.
  void _edit(void Function() change) {
    if (!_on) return;
    if (_busy) {
      _asked.add(change);
      return;
    }
    change();
    _settle();
  }

  void _close(_Win w) {
    _remember(w);
    _a
      ..releaseTab(w.a)
      ..releaseTab(w.b);
    if (w.aside case final aside?) _a.releaseTab(aside);
    // Made while the closed tab is still there to take the view from.
    if (_wins.length == 1) _wins.add(_Win(_home(), _home()));
    final at = _wins.indexOf(w);
    _wins.removeAt(at);
    if (w == _current) _current = _wins[at.clamp(0, _wins.length - 1)];
  }

  void _setSide(int side) {
    if (_current.split && (side == 0 || side == 1)) _current.side = side;
  }

  void _setSplit(bool split) {
    final w = _current;
    if (split == w.split || w.isConsole) return;
    if (split) {
      w
        ..b = _home()
        ..split = true
        ..side = 1;
      return;
    }
    final other = 1 - w.side;
    final keepsOther = w.shown.isHome && !w.at(other).isHome;
    _closeSide(keepsOther ? w.side : other);
  }

  void _closeSide(int side) {
    final w = _current;
    if (!w.split || side != 0 && side != 1) return;
    final keep = w.at(1 - side);
    final drop = w.at(side);
    // A command that is running goes on where it can be seen.
    if (_consoleOf(drop)?.running ?? false) _ownTabForConsole(drop, w);
    if (drop.isHome) {
      _a.releaseTab(drop);
    } else {
      // Only one can be put aside. The one before it goes the way of a closed
      // tab, which does not bring a console back.
      if (w.aside case final older?) {
        final console = _consoleOf(older);
        if (console != null &&
            (console.draft.trim().isNotEmpty || console.log.isNotEmpty)) {
          _ownTabForConsole(older, w);
        }
        if (_placeOf(older) case final place?) {
          _addClosed(
            _Closed(
              id: _Win._ids++,
              left: [w.id, ..._leftOf(w)],
              a: place,
              b: null,
              split: false,
              side: 0,
            ),
          );
        }
        _a.releaseTab(older);
      }
      w.aside = drop..putAside();
    }
    w
      ..a = keep
      ..b = _home()
      ..split = false
      ..side = 0;
  }

  /// The console below the files of [t], in sight or not.
  ConsoleState? _consoleOf(PaneTab t) =>
      t.panelId.isEmpty ? null : ref.read(consoleControllerProvider(t.panelId));

  /// Moves the console of [t] to a tab of its own, behind [w].
  void _ownTabForConsole(PaneTab t, _Win w) =>
      _wins.insert(_wins.indexOf(w) + 1, _Win(t.takeConsole(), _home()));

  void _onPane() {
    if (!_on || _busy) return;
    _adopt() ? _settle() : _publish();
  }

  /// The active pane was set directly. On a tab without a split there is no
  /// second pane to activate, so [_settle] puts it back.
  void _onActivePane(int side) {
    if (side != _current.side) _edit(() => _setSide(side));
  }

  /// The dual-pane switch was used. [_settle] puts it back on a console.
  void _onSinglePane(bool single) {
    if (single == _current.split) _edit(() => _setSplit(!single));
  }

  /// Write until the panes agree. That is once, unless something that listens
  /// to a pane reacted to the write by changing a pane itself or by asking for
  /// something here. A listener that never gives in is not followed for ever:
  /// that would freeze the app.
  void _settle() {
    _busy = true;
    try {
      _write();
      for (var round = 0; round < _maxRounds; round++) {
        final changed = _adopt();
        if (!changed && _asked.isEmpty) break;
        final asked = [..._asked];
        _asked.clear();
        for (final change in asked) {
          change();
        }
        _write();
      }
    } finally {
      _asked.clear();
      _busy = false;
    }
    _publish();
    _onOrOff();
  }

  static const _maxRounds = 20;

  void _write() {
    final at = _wins.indexOf(_current);
    _a.setTabs([for (final w in _wins) w.a], at);
    _b.setTabs([for (final w in _wins) w.b], at);
    final w = _current;
    if (ref.read(singlePaneProvider) == w.split) {
      ref.read(singlePaneProvider.notifier).state = !w.split;
    }
    if (ref.read(activePaneProvider) != w.side) {
      ref.read(activePaneProvider.notifier).state = w.side;
    }
  }

  /// Take over what was done to the panes directly. True when anything was, and
  /// the panes then still have to be written.
  bool _adopt() {
    final openA = _a.openTabs;
    final openB = _b.openTabs;
    var changed = false;

    // A tab gone from one pane: the window tab is closed, its other side too.
    final was = _current;
    final wasAt = _wins.indexOf(was);
    for (final w in _wins.reversed.toList()) {
      final hasA = openA.contains(w.a);
      final hasB = openB.contains(w.b);
      if (hasA && hasB) continue;
      _remember(w);
      if (hasA) _a.releaseTab(w.a);
      if (hasB) _b.releaseTab(w.b);
      if (w.aside case final aside?) _a.releaseTab(aside);
      openA.remove(w.a);
      openB.remove(w.b);
      _wins.remove(w);
      changed = true;
    }

    // A tab nobody here made: a window tab of its own, after the one it follows
    // in its pane.
    for (final open in [openA, openB]) {
      for (var i = 0; i < open.length; i++) {
        if (_winOf(open[i]) != null) continue;
        final before = i == 0 ? null : _winOf(open[i - 1]);
        _wins.insert(
          before == null ? 0 : _wins.indexOf(before) + 1,
          _Win(open[i], _home()),
        );
        changed = true;
      }
    }

    // Each pane lost a different one of the last tabs.
    if (_wins.isEmpty) _wins.add(_Win(_home(), _home()));

    // In front is what a pane was switched to.
    final front = _winOf(_a.shownTab);
    final frontB = _winOf(_b.shownTab);
    if (front != null && front != was) {
      _current = front;
    } else if (frontB != null && frontB != was) {
      _current = frontB;
    } else if (!_wins.contains(was)) {
      _current = _wins[wasAt.clamp(0, _wins.length - 1)];
    }
    if (_current != was) changed = true;

    // Something was opened in the empty pane B.
    for (final w in _wins.toList()) {
      if (w.split || w.b.isHome) continue;
      changed = true;
      if (!w.isConsole) {
        w.split = true;
        continue;
      }
      // Beside a console it gets a window tab of its own. It stays in pane B,
      // because the caller may not be done with that pane.
      final own = _Win(_home(), w.b, split: true, side: 1);
      w.b = _home();
      _wins.insert(_wins.indexOf(w) + 1, own);
      if (w == _current) _current = own;
    }
    return changed;
  }

  _Win? _byId(int id) => _wins.where((w) => w.id == id).firstOrNull;

  _Win? _winOf(PaneTab t) =>
      _wins.where((w) => w.a == t || w.b == t).firstOrNull;

  /// The view a new tab starts with: the one in front.
  BrowserState get _like => (_wins.isEmpty ? _a.shownTab : _current.shown).view;

  PaneTab _home() => PaneTab.home(_like);

  /// A cloud folder that is not known yet: its name may be in a locked config.
  PaneTab _startingCloud(_Place place) {
    final tab = _tabAt(startupCloudFolder, '');
    _startingClouds[tab as Object] = place;
    return tab;
  }

  PaneTab _copyOf(PaneTab tab) {
    final copy = tab.duplicate();
    _startingClouds[copy as Object] = _startingClouds[tab as Object];
    return copy;
  }

  PaneTab _tabAt(Remote remote, String path) => PaneTab.at(
    remote,
    path,
    saved: ref.read(
      viewMemoryProvider,
    )[viewKey(viewScopeOf(ref.read(arrangedLayoutProvider)), remote.name)],
    like: _like,
  );

  // ── closed tabs ────────────────────────────────────────────────────────────

  void _remember(_Win w) {
    final a = _placeOf(w.a);
    final b = _placeOf(w.b);
    final aside = switch (w.aside) {
      final t? => _placeOf(t),
      null => null,
    };
    if (a == null && b == null && aside == null) return;
    _addClosed(
      _Closed(
        id: w.id,
        left: _leftOf(w),
        a: a,
        b: b,
        aside: aside,
        split: w.split,
        side: w.side,
      ),
    );
  }

  void _addClosed(_Closed c) {
    _closed.add(c);
    if (_closed.length > kMaxClosedTabs) _closed.removeAt(0);
  }

  /// The ids of the tabs left of [w], nearest first.
  List<int> _leftOf(_Win w) =>
      _wins.take(_wins.indexOf(w)).map((l) => l.id).toList().reversed.toList();

  _Place? _placeOf(PaneTab t) {
    final remote = t.view.remote;
    if (remote == null || t.kind == PaneKind.console) return null;
    return remote == startupCloudFolder
        ? _startingClouds[t as Object]
        : _Place(remote, t.view.openFolder);
  }

  /// [remote] as it is set up now, or null when it no longer is. When the list
  /// of remotes is not known, it is given the benefit of the doubt: a folder
  /// that cannot be listed says why.
  Remote? _stillThere(Remote remote) {
    if (remote.isLocal || !ref.read(engineControllerProvider).isReady) {
      return remote;
    }
    final known = ref.read(remotesProvider);
    if (known.isLoading || known.hasError || !known.hasValue) return remote;
    return known.requireValue.where((r) => r.name == remote.name).firstOrNull;
  }

  bool _canComeBack(PaneTab aside) {
    final remote = aside.view.remote;
    return remote == null || _stillThere(remote) != null;
  }

  // ── for the UI ─────────────────────────────────────────────────────────────

  void _publish() {
    if (!_on || _busy) return;
    final home = ref.read(deviceFormProvider).thisOneTitle;
    final next = WindowTabsState(
      enabled: true,
      tabs: [
        for (final w in _wins)
          w.info(
            home,
            withAside: switch (w.aside) {
              final t? => w.emptySide != null && _canComeBack(t),
              null => false,
            },
          ),
      ],
      current: _wins.indexOf(_current),
      canReopen: _closed.isNotEmpty,
    );
    if (next != state) state = next;
  }
}

/// How many closed tabs can be brought back, for this run of the app only.
const int kMaxClosedTabs = 20;

typedef ReopenResult = ({bool reopened, List<String> missing});

/// See [WindowTabs.openTabs]. A side without a place is on Home.
typedef OpenTabs = ({
  List<
    ({
      ({Remote remote, String path})? a,
      ({Remote remote, String path})? b,
      bool split,
      int side,
    })
  >
  tabs,
  int current,
});

final windowTabsProvider = NotifierProvider<WindowTabs, WindowTabsState>(
  WindowTabs.new,
);

/// The window's tab row. Changes only when something in it does, not on every
/// click in a folder.
@immutable
class WindowTabsState {
  const WindowTabsState({
    this.enabled = false,
    this.tabs = const [],
    this.current = 0,
    this.canReopen = false,
  });

  /// False while the layout in use does not have window tabs.
  final bool enabled;
  final List<WindowTab> tabs;

  /// Index of the tab in front.
  final int current;
  final bool canReopen;

  @override
  bool operator ==(Object other) =>
      other is WindowTabsState &&
      other.enabled == enabled &&
      listEquals(other.tabs, tabs) &&
      other.current == current &&
      other.canReopen == canReopen;

  @override
  int get hashCode =>
      Object.hash(enabled, Object.hashAll(tabs), current, canReopen);
}

@immutable
class WindowTab {
  const WindowTab({
    required this.id,
    required this.sides,
    this.side = 0,
    this.kind = PaneKind.browser,
    this.consoleId = '',
    this.aside,
  });

  /// Stays the same for as long as the tab is open, wherever it moves.
  final int id;

  /// One side, or two when the tab is split.
  final List<WindowTabSide> sides;

  /// Which of [sides] is the active one.
  final int side;
  final PaneKind kind;

  /// For `consoleControllerProvider`; empty on a browser tab.
  final String consoleId;

  /// The side that was closed before and can be shown again, while a side is on
  /// Home, where it would go. See [WindowTabs.bringBack].
  final WindowTabSide? aside;

  bool get split => sides.length == 2;

  /// What the tab is about: the active side, unless nothing is open there yet
  /// and the other one has something. A split just made does not rename a tab.
  WindowTabSide get front {
    final active = sides[side];
    if (!split || !active.isHome) return active;
    final other = sides[1 - side];
    return other.isHome ? active : other;
  }

  String get label => front.label;
  String get location => front.location;

  /// Either side is waiting for its folder.
  bool get loading => sides.any((s) => s.loading);

  /// Why a folder could not be listed: the active side's reason first.
  String? get error => sides[side].error ?? sides[split ? 1 - side : 0].error;

  @override
  bool operator ==(Object other) =>
      other is WindowTab &&
      other.id == id &&
      listEquals(other.sides, sides) &&
      other.side == side &&
      other.kind == kind &&
      other.consoleId == consoleId &&
      other.aside == aside;

  @override
  int get hashCode =>
      Object.hash(id, Object.hashAll(sides), side, kind, consoleId, aside);
}

@immutable
class WindowTabSide {
  const WindowTabSide({
    required this.label,
    required this.location,
    this.isHome = false,
    this.loading = false,
    this.error,
    this.remote,
  });

  /// The folder's name, or the remote's at its top level.
  final String label;

  /// The whole location, for a tooltip.
  final String location;
  final bool isHome;
  final bool loading;
  final String? error;

  /// Set at the top level of a remote only, for the logo of its service.
  final Remote? remote;

  @override
  bool operator ==(Object other) =>
      other is WindowTabSide &&
      other.label == label &&
      other.location == location &&
      other.isHome == isHome &&
      other.loading == loading &&
      other.error == error &&
      other.remote == remote;

  @override
  int get hashCode =>
      Object.hash(label, location, isHome, loading, error, remote);
}

class _Win {
  _Win(
    this.a,
    this.b, {
    this.split = false,
    this.side = 0,
    this.openedFrom,
    int? id,
  }) : id = id ?? _ids++;

  static int _ids = 0;
  final int id;

  /// The [id] of the tab this one was opened from.
  final int? openedFrom;

  PaneTab a;
  PaneTab b;
  bool split;
  int side;

  /// The side that was closed last, whole. It is in neither pane.
  PaneTab? aside;

  bool get isConsole => a.kind == PaneKind.console;
  PaneTab at(int side) => side == 0 ? a : b;
  PaneTab get shown => at(side);

  /// The side of a split that has nothing open yet, or null. The active one
  /// first.
  int? get emptySide => !split
      ? null
      : shown.isHome
      ? side
      : at(1 - side).isHome
      ? 1 - side
      : null;

  /// [home] is what the start page is called.
  WindowTab info(String home, {required bool withAside}) => WindowTab(
    id: id,
    sides: [_side(a, home), if (split) _side(b, home)],
    side: side,
    kind: a.kind,
    consoleId: a.consoleId,
    aside: withAside ? _side(aside!, home) : null,
  );

  static WindowTabSide _side(PaneTab t, String home) {
    if (t.kind == PaneKind.console) {
      return const WindowTabSide(label: 'Console', location: 'Console');
    }
    final s = t.view;
    final r = s.remote;
    if (r == null) {
      return WindowTabSide(label: home, location: home, isHome: true);
    }
    final root = !r.isLocal
        ? '${r.name}:'
        : r.fs.endsWith('/')
        ? r.fs
        : '${r.fs}/';
    final at = s.openFolder;
    return WindowTabSide(
      label: at.isEmpty ? r.name : leafOf(at),
      location: '$root$at',
      loading: s.openLoading,
      error: s.openError,
      remote: at.isEmpty && !r.isLocal ? r : null,
    );
  }
}

/// Names only: which remote and which folder, never what was in it.
class _Place {
  const _Place(this.remote, this.path);
  final Remote remote;
  final String path;
}

class _Closed {
  const _Closed({
    required this.id,
    required this.left,
    required this.a,
    required this.b,
    required this.split,
    required this.side,
    this.aside,
  });

  /// The window tab's [_Win.id], which it gets back, so that tabs closed after
  /// it still find their place beside it.
  final int id;

  /// The tabs that were to its left, nearest first. It goes back after the
  /// first of them that is open; a plain index would be off by every Home tab
  /// closed meanwhile, as those are not remembered.
  final Iterable<int> left;
  final _Place? a;
  final _Place? b;
  final _Place? aside;
  final bool split;
  final int side;
}

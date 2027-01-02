/// Trying a look on: the whole app wears it, nothing is stored, and taking it
/// off again leaves no trace. See `look_intro.dart`.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_layout.dart';
import 'browser_controller.dart';
import 'device_form.dart';
import 'pane_layout.dart';
import 'window_tabs.dart';

/// The look being tried on, or null. `HomeScreen` and the app's theme put it
/// before the stored one. It is only ever in memory: a crash or a quit in the
/// middle leaves the stored look, which was never touched.
class LookPreview extends Notifier<Look?> {
  _Tabs? _before;
  ProviderSubscription<Object?>? _waiting;

  @override
  Look? build() {
    ref.onDispose(() => _waiting = null);
    return null;
  }

  void show(Look look) {
    if (state == null) {
      _stopWaiting();
      _before ??= _Tabs.now(ref);
    }
    state = look;
  }

  /// Back to the stored look.
  void undo() {
    state = null;
    _putTabsBack();
  }

  /// Keep [look], tried on or not.
  ///
  /// The stored layout can be another than the one in use: hidden for now, or
  /// from a newer version. It stays when [look] is only what stands in for it,
  /// and is replaced by any other, or that one would come back by itself later.
  Future<void> use(Look look) async {
    final now = ref.read(currentLookProvider);
    final form = ref.read(deviceFormProvider);
    final layouts = ref.read(savedLayoutsProvider.notifier);
    final saved = ref.read(savedLayoutsProvider)[form];
    final writes = [
      if (look.layout != now.layout ||
          // In use only because it was chosen on the other side of a foldable.
          saved == null ||
          (look != now && saved != look.layout.name))
        layouts.set(form, look.layout),
      if (look.skin != ref.read(layoutSkinProvider(look.layout)))
        ref.read(layoutSkinsProvider.notifier).set(look.layout, look.skin),
    ];
    // All of it is in use already; only the disk is still being written.
    state = null;
    if (look.layout == now.layout) {
      _putTabsBack();
    } else {
      _before = null;
    }
    try {
      await Future.wait(writes);
      await layouts.replaceOther(
        form,
        look.layout,
        keep: look == now ? saved : null,
      );
    } catch (_) {
      // It could not be stored, and holds until the app is closed.
    }
  }

  /// A layout with window tabs gathers the tabs of both panes into one row, and
  /// going back leaves them as window tabs had them. Nobody asked for that when
  /// only trying it, so each pane gets back the tabs it had. It has to wait for
  /// the shell, which changes just after the next frame.
  void _putTabsBack() {
    final before = _before;
    if (before == null) return;
    void put() {
      _stopWaiting();
      _before = null;
      before.restore(ref);
    }

    if (ref.read(windowTabsProvider).enabled == before.windowTabs) return put();
    _stopWaiting();
    _waiting = ref.listen(windowTabsProvider.select((s) => s.enabled), (_, on) {
      // After whoever switched them is done with the panes.
      if (on == before.windowTabs) {
        scheduleMicrotask(() {
          if (_waiting != null) put();
        });
      }
    });
  }

  void _stopWaiting() {
    _waiting?.close();
    _waiting = null;
  }
}

final lookPreviewProvider = NotifierProvider<LookPreview, Look?>(
  LookPreview.new,
);

/// Counts the looks accepted with the page's "Use this look" button. Merely
/// trying one on or closing the page leaves it alone; the window-tab session
/// waits for an accepted look before it is written or brought back.
final lookAcceptedProvider = StateProvider<int>((_) => 0);

/// The layout that is chosen for this device now: one being tried on goes
/// before the stored one.
final shownLayoutProvider = Provider<AppLayout>(
  (ref) =>
      ref.watch(lookPreviewProvider.select((l) => l?.layout)) ??
      ref.watch(chosenLayoutProvider),
);

/// Which tabs each pane has, by identity: with what they list, their selection
/// and their history in them.
class _Tabs {
  _Tabs.now(Ref ref)
    : windowTabs = ref.read(windowTabsProvider).enabled,
      single = ref.read(singlePaneProvider),
      active = ref.read(activePaneProvider),
      panes = [
        for (final pane in [browserAProvider, browserBProvider])
          (
            tabs: ref.read(pane.notifier).openTabs,
            shown: ref.read(pane.notifier).shownTab,
          ),
      ];

  final bool windowTabs;
  final bool single;
  final int active;
  final List<({List<PaneTab> tabs, PaneTab shown})> panes;

  void restore(Ref ref) {
    // Window tabs find their own way back.
    if (windowTabs) return;
    final now = [
      ref.read(browserAProvider.notifier),
      ref.read(browserBProvider.notifier),
    ];
    final open = [for (final pane in now) ...pane.openTabs];
    final had = [for (final pane in panes) ...pane.tabs];
    // A tab opened or closed meanwhile is not ours to undo.
    if (had.any((t) => !open.contains(t)) ||
        open.any((t) => !had.contains(t) && !t.isHome)) {
      return;
    }
    for (final (i, pane) in panes.indexed) {
      now[i].setTabs(pane.tabs, pane.tabs.indexOf(pane.shown));
    }
    ref.read(singlePaneProvider.notifier).state = single;
    ref.read(activePaneProvider.notifier).state = active;
  }
}

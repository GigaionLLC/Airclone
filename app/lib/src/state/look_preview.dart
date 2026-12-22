/// Trying a look on: the whole app wears it, nothing is stored, and taking it
/// off again leaves no trace. See `look_intro.dart`.
library;

import 'dart:async';

import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_layout.dart';
import 'browser_controller.dart';
import 'device_form.dart';
import 'pane_layout.dart';
import 'settings_controller.dart';
import 'skin.dart';
import 'window_tabs.dart';

/// Everything the page lets one choose.
typedef Look = ({AppLayout layout, Skin skin, ThemeMode theme});

/// The look the app has now, whatever is being tried on.
final currentLookProvider = Provider<Look>((ref) {
  final layout = ref.watch(chosenLayoutProvider);
  return (
    layout: layout,
    skin: ref.watch(layoutSkinProvider(layout)),
    theme: ref.watch(settingsControllerProvider.select((s) => s.themeMode)),
  );
});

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

  /// Keep [look]. Only what differs from before is stored, so that a choice
  /// waiting for its turn (a layout that is hidden now) is not replaced by the
  /// one that stands in for it.
  Future<void> use(Look look) async {
    final now = ref.read(currentLookProvider);
    final writes = [
      if (look.layout != now.layout)
        ref
            .read(savedLayoutsProvider.notifier)
            .set(ref.read(deviceFormProvider), look.layout),
      if (look.skin != ref.read(layoutSkinProvider(look.layout)))
        ref.read(layoutSkinsProvider.notifier).set(look.layout, look.skin),
      if (look.theme != now.theme)
        ref.read(settingsControllerProvider.notifier).setThemeMode(look.theme),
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

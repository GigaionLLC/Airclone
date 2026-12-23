/// Tabs in the title bar of a Windows window: Airclone draws the bar, Windows
/// keeps the rest of the frame (`windows/runner/title_bar.cpp`).
///
/// Whoever draws tabs that can stand in the bar holds it with [TitleBar.hold]
/// for as long as they are on screen. Nobody holding it, the setting, a system
/// other than Windows, or a runner that does not answer all leave the ordinary
/// title bar, and [TitleBarState.shown] says which of the two there is NOW.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_layout.dart' show layoutPreferencesProvider;
import 'desktop_window.dart';
import 'host_platform.dart';

/// Whether windows here have a title bar we can draw. Windows only: elsewhere
/// the runner has no such calls and is never asked.
final titleBarSupportedProvider = Provider<bool>((_) => HostPlatform.isWindows);

/// The setting "Use the Windows title bar". Off by default.
class UseWindowsTitleBar extends Notifier<bool> {
  static const _key = 'windows_title_bar';

  /// A choice made while the stored one was being read wins.
  bool _chosen = false;

  @override
  bool build() {
    _chosen = false;
    final loaded = ref.watch(layoutPreferencesProvider);
    if (loaded != null) return loaded.get(_key) == true;
    _load();
    return false;
  }

  Future<void> _load() async {
    try {
      final p = await SharedPreferences.getInstance();
      if (!_chosen) state = p.get(_key) == true;
    } catch (_) {
      // keep the default
    }
  }

  Future<void> set(bool value) async {
    _chosen = true;
    state = value;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool(_key, value);
    } catch (_) {
      // best-effort
    }
  }
}

final useWindowsTitleBarProvider = NotifierProvider<UseWindowsTitleBar, bool>(
  UseWindowsTitleBar.new,
);

/// What the pointer does on the maximize button. Windows owns it there, for the
/// Snap Layouts, and says what to draw.
enum TitleBarPress { none, hover, pressed }

/// What the runner last said about the window.
@immutable
class TitleBarState {
  const TitleBarState({
    this.enabled = false,
    this.fullScreen = false,
    this.maximized = false,
    this.active = true,
    this.maximize = TitleBarPress.none,
  });

  /// Anything missing or odd reads as the ordinary title bar.
  factory TitleBarState.from(Map<Object?, Object?>? said) => TitleBarState(
    enabled: said?['enabled'] == true,
    fullScreen: said?['fullScreen'] == true,
    maximized: said?['maximized'] == true,
    active: said?['active'] != false,
    maximize: switch (said?['maxButton']) {
      'hover' => TitleBarPress.hover,
      'pressed' => TitleBarPress.pressed,
      _ => TitleBarPress.none,
    },
  );

  final bool enabled;

  /// A video fills the screen: no bar at all.
  final bool fullScreen;
  final bool maximized;

  /// The window is the one in front.
  final bool active;
  final TitleBarPress maximize;

  /// The bar is ours to draw.
  bool get shown => enabled && !fullScreen;

  @override
  bool operator ==(Object other) =>
      other is TitleBarState &&
      other.enabled == enabled &&
      other.fullScreen == fullScreen &&
      other.maximized == maximized &&
      other.active == active &&
      other.maximize == maximize;

  @override
  int get hashCode =>
      Object.hash(enabled, fullScreen, maximized, active, maximize);
}

class TitleBar extends Notifier<TitleBarState> {
  /// The empty part of the bar, which moves the window.
  GlobalKey get dragArea => dragAreaOf(0);

  /// The same for a bar with several of them, counted from 0.
  GlobalKey dragAreaOf(int part) {
    while (_dragAreas.length <= part) {
      _dragAreas.add(GlobalKey(debugLabel: 'title bar ${_dragAreas.length}'));
    }
    return _dragAreas[part];
  }

  /// Every part that was asked for so far, on screen or not.
  Iterable<GlobalKey> get dragAreas => _dragAreas;
  final _dragAreas = <GlobalKey>[];

  final _holders = <Object>{};
  bool _asked = false;
  bool _asking = false;
  bool _gone = false;
  Int32List? _sent;

  @override
  TitleBarState build() {
    _gone = false;
    ref.onDispose(() {
      _gone = true;
      DesktopWindow.onTitleBarState(null);
    });
    ref.listen(useWindowsTitleBarProvider, (_, _) => _ask());
    return const TitleBarState();
  }

  bool get _wanted =>
      _holders.isNotEmpty &&
      ref.read(titleBarSupportedProvider) &&
      !ref.read(useWindowsTitleBarProvider);

  /// [holder] has tabs on screen that belong in the bar. May be called while
  /// building: the state changes later, when the runner has answered.
  void hold(Object holder) {
    if (_holders.add(holder)) _ask();
  }

  void release(Object holder) {
    if (_holders.remove(holder) && !_gone) _ask();
  }

  /// One question at a time, so that a quick change of mind ends as it should.
  /// A refusal is not asked again until the bar was given up in between.
  Future<void> _ask() async {
    if (_asking) return;
    _asking = true;
    try {
      while (!_gone && _wanted != _asked) {
        _asked = !_asked;
        DesktopWindow.onTitleBarState(
          (said) => _heard(TitleBarState.from(said)),
        );
        final said = await DesktopWindow.setTitleBar(_asked);
        _sent = null; // The runner starts without any regions.
        if (!_gone) _heard(TitleBarState.from(said));
      }
    } finally {
      _asking = false;
    }
  }

  void _heard(TitleBarState now) {
    if (_gone) return;
    state = now;
  }

  void minimize() => unawaited(DesktopWindow.minimize());
  void toggleMaximize() => unawaited(DesktopWindow.toggleMaximize());
  void close() => unawaited(DesktopWindow.close());

  /// Where the bar moves the window and where its maximize button is, in
  /// physical pixels of the window. An empty rectangle switches one off. Cheap
  /// to call every frame: only a change is sent.
  void setRegions({required List<Rect> drag, required Rect maximize}) {
    if (!state.shown) return;
    final all = Int32List.fromList([
      for (final r in [...drag, maximize]) ...[
        r.left.round(),
        r.top.round(),
        r.right.round(),
        r.bottom.round(),
      ],
    ]);
    if (listEquals(_sent, all)) return;
    _sent = all;
    unawaited(
      DesktopWindow.setTitleBarRegions(
        drag: all.sublist(0, all.length - 4),
        maximize: all.sublist(all.length - 4),
      ),
    );
  }
}

final titleBarProvider = NotifierProvider<TitleBar, TitleBarState>(
  TitleBar.new,
);

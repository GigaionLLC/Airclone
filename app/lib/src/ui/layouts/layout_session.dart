/// Going from one layout to another while the app runs.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../state/app_layout.dart';
import '../../state/arranged_layout.dart';
import '../../state/browser_controller.dart';
import '../../state/restore_tabs.dart';
import '../../state/shell_layout.dart';
import '../../state/window_tabs.dart';
import '../commands/side_panes.dart';
import '../inspector_panel.dart' show inspectorVisibleProvider;
import 'layout_spec.dart';

/// Distinguishes the first layout from a later switch whose outgoing pane
/// state must be kept out of the incoming layout for one frame.
final windowArrangedOnceProvider = StateProvider<bool>((_) => false);

/// While a layout is being arranged, wait if a previous layout owns the panes
/// or if the saved startup folder is about to replace the default Home view.
final waitForLayoutContentProvider = Provider<bool>(
  (ref) =>
      ref.watch(windowArrangedOnceProvider) ||
      ref.watch(startingWithSavedFolderProvider),
);

/// Arranges the window for [to]. Tabs, folders, selections and transfers stay:
/// between two layouts with window tabs the tabs are not even touched. Not
/// during a build, because it changes providers.
void arrangeWindow(WidgetRef ref, AppLayout to) {
  final from = ref.read(arrangedLayoutProvider);
  if (from == to) {
    ref.read(windowArrangedOnceProvider.notifier).state = true;
    return;
  }
  final keepTabs = layoutSpec(from).windowTabs && layoutSpec(to).windowTabs;
  layoutSpec(from).leave?.call(ref, keepTabs: keepTabs);
  ref.read(arrangedLayoutProvider.notifier).state = to;
  for (final pane in const [0, 1]) {
    ref
        .read(paneProvider(pane).notifier)
        .changeViewScope(viewScopeOf(from), viewScopeOf(to));
  }
  layoutSpec(to).enter?.call(ref, keepTabs: keepTabs);
  if (layoutSpec(to).windowTabs) ref.read(tabKeeperProvider.notifier).start();
  ref.read(windowArrangedOnceProvider.notifier).state = true;
}

/// Gives every tab the views of a [narrow] form of the layout in use, or takes
/// them away again. For the shell of a layout that has one, once the window is
/// arranged for it, and for its [LayoutSpec.leave]. Not during a build.
void arrangeViews(WidgetRef ref, {required bool narrow}) {
  if (ref.read(narrowViewsProvider) == narrow) return;
  final layout = ref.read(arrangedLayoutProvider);
  final wide = viewScopeOf(layout);
  final small = narrowScopeOf(layout);
  ref.read(narrowViewsProvider.notifier).state = narrow;
  for (final pane in const [0, 1]) {
    ref
        .read(paneProvider(pane).notifier)
        .changeViewScope(narrow ? wide : small, narrow ? small : wide);
  }
}

/// What a layout remembers about the window: which side panes and bars are
/// shown and how wide the panes are. The switches are the same providers in
/// every layout. While one is in use they hold its values, and the ones from
/// before come back when it goes.
///
/// True once the window is arranged for [arg]. What is open belongs to the
/// layout before it until then. Explorer has a session of its own.
class LayoutSession extends FamilyNotifier<bool, AppLayout> {
  /// Kept as `<layout>_<name>`. The transfers only for this run of the app.
  static final _switches = {
    'sidebar': sidebarVisibleProvider,
    'details': inspectorVisibleProvider,
    'preview': previewPaneVisibleProvider,
    'path_bar': pathBarVisibleProvider,
    'status_bar': statusBarVisibleProvider,
    _dock: jobsDockExpandedProvider,
  };
  static const _dock = 'dock';
  static final _widths = {
    'nav_width': sidebarWidthProvider,
    'details_width': detailsWidthProvider,
  };

  /// This layout's, until and while it is in use.
  final _on = <String, bool>{
    'sidebar': true,
    'details': false,
    'preview': false,
    'path_bar': true,
    'status_bar': true,
    _dock: false,
  };
  late final _wide = <String, double>{
    'nav_width': layoutSpec(arg).sidebarWidth,
    'details_width': 300,
  };

  /// Changed in this run, so what was stored no longer counts.
  final _changed = <String>{};

  Map<String, bool>? _onElsewhere;
  Map<String, double> _wideElsewhere = const {};
  final _subs = <ProviderSubscription<Object?>>[];
  bool _loaded = false;

  @override
  bool build(AppLayout arg) {
    ref.onDispose(_subs.clear);
    return false;
  }

  /// Not during a build.
  void enter() {
    if (state) return;
    _onElsewhere = {
      for (final e in _switches.entries) e.key: ref.read(e.value),
    };
    _wideElsewhere = {
      for (final e in _widths.entries) e.key: ref.read(e.value),
    };
    if (!_loaded) {
      _loaded = true;
      final p = ref.read(layoutPreferencesProvider);
      p != null ? _read(p) : unawaited(_load());
    }
    ref.read(windowTabsProvider.notifier).enter();
    _put(_on, _wide);
    for (final MapEntry(key: name, value: provider) in _switches.entries) {
      _subs.add(
        ref.listen<bool>(provider, (_, on) {
          if (_on[name] == on) return;
          _on[name] = on;
          _changed.add(name);
          if (name == _dock) return;
          unawaited(_save((p) => p.setBool('${arg.name}_$name', on)));
        }),
      );
    }
    for (final MapEntry(key: name, value: provider) in _widths.entries) {
      _subs.add(
        ref.listen<double>(provider, (_, width) {
          if (_wide[name] == width) return;
          _wide[name] = width;
          _changed.add(name);
          unawaited(_save((p) => p.setDouble('${arg.name}_$name', width)));
        }),
      );
    }
    state = true;
  }

  /// As [enter].
  void leave({bool keepTabs = false}) {
    if (!state) return;
    for (final s in _subs) {
      s.close();
    }
    _subs.clear();
    if (!keepTabs) ref.read(windowTabsProvider.notifier).leave();
    ref.read(sidePanesProvider.notifier).arrange();
    _put(_onElsewhere!, _wideElsewhere);
    state = false;
  }

  void _put(Map<String, bool> on, Map<String, double> wide) {
    for (final e in on.entries) {
      ref.read(_switches[e.key]!.notifier).state = e.value;
    }
    for (final e in wide.entries) {
      ref.read(_widths[e.key]!.notifier).state = e.value;
    }
  }

  void _read(SharedPreferences p) {
    for (final name in _switches.keys) {
      if (_changed.contains(name)) continue;
      if (p.get('${arg.name}_$name') case final bool on) _on[name] = on;
    }
    for (final name in _widths.keys) {
      if (_changed.contains(name)) continue;
      if (p.get('${arg.name}_$name') case final double width
          when width.isFinite && width > 0) {
        _wide[name] = width;
      }
    }
  }

  /// Only when they could not be read before the first frame.
  Future<void> _load() async {
    try {
      _read(await SharedPreferences.getInstance());
      if (state) _put({..._on}, {..._wide});
    } catch (_) {
      // Without them it starts as it does the first time.
    }
  }

  Future<void> _save(AsyncValueSetter<SharedPreferences> write) async {
    try {
      await write(await SharedPreferences.getInstance());
    } catch (_) {
      // Best effort: it still holds for this run of the app.
    }
  }
}

final layoutSessionProvider =
    NotifierProvider.family<LayoutSession, bool, AppLayout>(LayoutSession.new);

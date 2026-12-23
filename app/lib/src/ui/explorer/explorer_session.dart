import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../state/app_layout.dart' show layoutPreferencesProvider;
import '../../state/explorer_view.dart';
import '../../state/shell_layout.dart';
import '../../state/window_tabs.dart';
import '../commands/side_panes.dart';
import '../inspector_panel.dart' show inspectorVisibleProvider;
import 'explorer_details_pane.dart';
import 'explorer_nav_pane.dart';

/// Whether the window is arranged for the Explorer layout, and the switch
/// between that and the arrangement every other layout has.
///
/// The side panes and the transfers dock are the same switches in both, but
/// each layout has its own idea of whether they are open. So this one's are
/// remembered here, and the other's put back on leaving.
class ExplorerSession extends Notifier<bool> {
  static const _widthKey = 'explorer_nav_width';
  static const _detailsWidthKey = 'explorer_details_width';

  final _subs = <ProviderSubscription<Object?>>[];
  bool _loaded = false;

  /// Kept as `explorer_<name>`. The transfers only for this run of the app.
  static final _switches = {
    'nav': sidebarVisibleProvider,
    'details': inspectorVisibleProvider,
    'preview': previewPaneVisibleProvider,
    _dock: jobsDockExpandedProvider,
  };
  static const _dock = 'dock';

  /// This layout's, until and while it is in use.
  final _on = <String, bool>{
    'nav': true,
    'details': false,
    'preview': false,
    _dock: false,
  };

  /// Changed in this run, so what was stored no longer counts.
  final _changed = <String>{};
  Map<String, bool>? _elsewhere;

  @override
  bool build() {
    ref.onDispose(_subs.clear);
    return false;
  }

  /// Not during a build: it changes providers.
  void enter() {
    if (state) return;
    _elsewhere = {for (final e in _switches.entries) e.key: ref.read(e.value)};
    if (!_loaded) {
      _loaded = true;
      final p = ref.read(layoutPreferencesProvider);
      p != null ? _read(p) : unawaited(_load());
    }
    ref.read(windowTabsProvider.notifier).enter();
    _put(_on);
    _subs.addAll([
      for (final MapEntry(key: name, value: provider) in _switches.entries)
        ref.listen<bool>(provider, (_, on) {
          if (_on[name] == on) return;
          _on[name] = on;
          _changed.add(name);
          if (name == _dock) return;
          unawaited(_save((p) => p.setBool('explorer_$name', on)));
        }),
      ref.listen<double>(
        explorerNavWidthProvider,
        (_, width) => unawaited(_save((p) => p.setDouble(_widthKey, width))),
      ),
      ref.listen<double>(
        explorerDetailsWidthProvider,
        (_, width) =>
            unawaited(_save((p) => p.setDouble(_detailsWidthKey, width))),
      ),
    ]);
    state = true;
  }

  /// As [enter]. Tabs, folders and selections stay as they are. [keepTabs] when
  /// the next layout has window tabs too.
  void leave({bool keepTabs = false}) {
    if (!state) return;
    for (final s in _subs) {
      s.close();
    }
    _subs.clear();
    if (!keepTabs) ref.read(windowTabsProvider.notifier).leave();
    ref.read(sidePanesProvider.notifier).arrange();
    final views = ref.read(explorerViewProvider.notifier);
    for (final pane in const [0, 1]) {
      views.restoreClassic(pane);
    }
    if (_elsewhere case final was?) _put(was);
    state = false;
  }

  void _put(Map<String, bool> on) {
    for (final e in on.entries) {
      ref.read(_switches[e.key]!.notifier).state = e.value;
    }
  }

  void _read(SharedPreferences p) {
    for (final name in _switches.keys) {
      if (name == _dock || _changed.contains(name)) continue;
      if (p.get('explorer_$name') case final bool on) _on[name] = on;
    }
    // They share one place.
    if (_on['details']!) _on['preview'] = false;
    if (p.get(_widthKey) case final double width when width.isFinite) {
      ref.read(explorerNavWidthProvider.notifier).state = width.clamp(
        ExplorerNavPane.minWidth,
        ExplorerNavPane.maxWidth,
      );
    }
    if (p.get(_detailsWidthKey) case final double width when width.isFinite) {
      ref.read(explorerDetailsWidthProvider.notifier).state = width.clamp(
        ExplorerDetailsPane.minWidth,
        ExplorerDetailsPane.maxWidth,
      );
    }
  }

  /// Only when they could not be read before the first frame.
  Future<void> _load() async {
    try {
      final p = await SharedPreferences.getInstance();
      _read(p);
      if (state) _put({..._on});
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

final explorerSessionProvider = NotifierProvider<ExplorerSession, bool>(
  ExplorerSession.new,
);

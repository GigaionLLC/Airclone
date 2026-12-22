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
/// The details pane and the transfers dock are the same switches in both, but
/// each layout has its own idea of whether they are open. So this one's are
/// remembered here, and the other's put back on leaving.
class ExplorerSession extends Notifier<bool> {
  static const _widthKey = 'explorer_nav_width';
  static const _detailsKey = 'explorer_details';
  static const _detailsWidthKey = 'explorer_details_width';

  final _subs = <ProviderSubscription<Object?>>[];
  bool _loaded = false;
  bool _details = false;
  bool _dock = false;
  ({bool details, bool dock})? _elsewhere;

  @override
  bool build() {
    ref.onDispose(_subs.clear);
    return false;
  }

  /// Not during a build: it changes providers.
  void enter() {
    if (state) return;
    _elsewhere = (
      details: ref.read(inspectorVisibleProvider),
      dock: ref.read(jobsDockExpandedProvider),
    );
    if (!_loaded) {
      _loaded = true;
      final p = ref.read(layoutPreferencesProvider);
      p != null ? _read(p) : unawaited(_load());
    }
    ref.read(windowTabsProvider.notifier).enter();
    _arrange(details: _details, dock: _dock);
    _subs.addAll([
      ref.listen<bool>(inspectorVisibleProvider, (_, on) {
        if (on == _details) return;
        _details = on;
        unawaited(_save((p) => p.setBool(_detailsKey, on)));
      }),
      ref.listen<bool>(jobsDockExpandedProvider, (_, on) => _dock = on),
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
    if (_elsewhere case final was?) {
      _arrange(details: was.details, dock: was.dock);
    }
    state = false;
  }

  void _arrange({required bool details, required bool dock}) {
    ref.read(inspectorVisibleProvider.notifier).state = details;
    ref.read(jobsDockExpandedProvider.notifier).state = dock;
  }

  void _read(SharedPreferences p) {
    if (p.get(_detailsKey) case final bool on) _details = on;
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
      final before = _details;
      _read(p);
      if (state && ref.read(inspectorVisibleProvider) == before) {
        ref.read(inspectorVisibleProvider.notifier).state = _details;
      }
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

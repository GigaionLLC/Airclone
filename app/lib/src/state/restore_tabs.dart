/// Opens the tabs of the last run again when the app starts, for the layouts
/// with window tabs. Kept are the places and which tabs were split, not what
/// was in the folders.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../rclone/models/remote.dart';
import 'app_layout.dart';
import 'arranged_layout.dart';
import 'browser_controller.dart';
import 'device_form.dart';
import 'device_words.dart';
import 'engine_controller.dart';
import 'host_platform.dart';
import 'local_locations.dart';
import 'look_preview.dart';
import 'remotes_provider.dart';
import 'startup_browsing.dart';
import 'window_tabs.dart';

/// The setting "Continue where I left off".
///
/// A phone or a tablet ends an app whenever it likes, and people expect to find
/// it as they left it. On a computer it is off, as it is in Windows.
class RestoreTabs extends Notifier<bool> {
  static const _key = 'restore_tabs';

  bool? _chosen;

  /// Completes when the stored choice is known.
  Future<void> ready = Future.value();

  @override
  bool build() {
    final form = ref.watch(deviceFormProvider);
    final normal = form == DeviceForm.phone || form == DeviceForm.tablet;
    if (_chosen case final chosen?) return chosen;
    final loaded = ref.watch(layoutPreferencesProvider);
    if (loaded == null) {
      ready = _load();
    } else if (loaded.get(_key) case final bool stored) {
      return _chosen = stored;
    }
    return normal;
  }

  Future<void> _load() async {
    try {
      final stored = (await SharedPreferences.getInstance()).get(_key);
      if (stored is bool && _chosen == null) state = _chosen = stored;
    } catch (_) {
      // keep the default
    }
  }

  Future<void> set(bool value) async {
    state = _chosen = value;
    try {
      await (await SharedPreferences.getInstance()).setBool(_key, value);
    } catch (_) {
      // best-effort
    }
  }
}

final restoreTabsProvider = NotifierProvider<RestoreTabs, bool>(
  RestoreTabs.new,
);

/// A saved folder can replace Home during the first layout setup. Avoid
/// painting a whole Home view just to replace it on the next frame.
final startingWithSavedFolderProvider = Provider<bool>((ref) {
  if (!ref.watch(restoreTabsProvider)) return false;
  final prefs = ref.watch(layoutPreferencesProvider);
  final saved = TabKeeper._parse(prefs?.get(TabKeeper._key));
  if (saved == null || saved.tabs.isEmpty) return false;
  final current = saved.tabs[saved.current.clamp(0, saved.tabs.length - 1)];
  return current.a != null || current.b != null;
});

/// Brings back device folders immediately and holds saved cloud names until
/// the engine can read the config. Until then nothing is written: a start that
/// gets no further must not lose the tabs of the one before.
class TabKeeper extends Notifier<void> {
  static const _key = 'window_tabs_v1';

  bool _started = false;
  bool _trying = false;
  bool _staged = false;

  /// The tabs were brought back, or there was nothing to bring back.
  bool _settled = false;
  bool _gone = false;
  String? _written;

  @override
  void build() => ref.onDispose(() => _gone = true);

  /// When the window gets window tabs. Every time after the first does nothing.
  void start() {
    if (_started) return;
    _started = true;
    ref
      ..listen(windowTabsProvider, (_, _) => _changed())
      ..listen(lookPreviewProvider, (_, _) => _changed())
      ..listen(restoreTabsProvider, (_, _) => _changed())
      ..listen(engineControllerProvider, (_, _) => _changed())
      ..listen(remotesProvider, (_, _) => _changed());
    final prefs = ref.read(layoutPreferencesProvider);
    if (prefs != null &&
        !_onlyTried &&
        _canRestore &&
        !ref.read(foldersNeedGrantProvider)) {
      _stage(prefs);
    }
    _changed();
  }

  // Not at once: a listener can be told in the middle of a build.
  void _changed() => scheduleMicrotask(() {
    if (_gone || _onlyTried) return;
    _settled ? unawaited(_write()) : unawaited(_restore());
  });

  /// The window has its tabs from a look that nobody has chosen, or until the next
  /// frame still has them. That is not to leave a trace.
  bool get _onlyTried =>
      ref.read(lookPreviewProvider) != null ||
      (ref.read(arrangedLayoutProvider) != AppLayout.airclone &&
          ref.read(chosenLayoutProvider) == AppLayout.airclone);

  bool get _canList {
    final remotes = ref.read(remotesProvider);
    return ref.read(windowTabsProvider).enabled &&
        ref.read(engineControllerProvider).isReady &&
        !remotes.isLoading &&
        // A list that failed counts: the clouds are then opened as they were
        // saved, and say themselves why they cannot be listed.
        (remotes.hasValue || remotes.hasError);
  }

  bool get _canRestore =>
      ref.read(windowTabsProvider).enabled && (!HostPlatform.isWeb || _canList);

  Future<void> _restore() async {
    if (_trying || !_canRestore) return;
    _trying = true;
    try {
      if (!_staged) {
        await ref.read(restoreTabsProvider.notifier).ready;
        if (_gone) return;
        // The Mac App Store has to regain permission for saved device folders.
        if (ref.read(foldersNeedGrantProvider)) {
          await ref.read(userLocationsProvider.notifier).ready;
          if (_gone) return;
        }
        final p = await SharedPreferences.getInstance();
        if (_gone || _onlyTried || !_canRestore) return;
        _stage(p);
      }
      if (!_canList) return;
      _settled = true;
      ref.read(windowTabsProvider.notifier).resolveStartingClouds();
      await _write();
    } catch (_) {
      // A failed early read must not overwrite the previous session.
      _settled = _canList;
    } finally {
      _trying = false;
    }
  }

  void _stage(SharedPreferences prefs) {
    _staged = true;
    if (!ref.read(restoreTabsProvider)) return;
    final saved = _parse(prefs.get(_key));
    if (saved == null) return;
    ref.read(windowTabsProvider.notifier).restore(saved, starting: !_canList);
  }

  Future<void> _write() async {
    final on = ref.read(restoreTabsProvider);
    // Another layout has them now. They are still those of last time.
    if (on && !ref.read(windowTabsProvider).enabled) return;
    final now = on
        ? jsonEncode(_json(ref.read(windowTabsProvider.notifier).openTabs))
        : '';
    if (now == _written) return;
    _written = now;
    try {
      final p = await SharedPreferences.getInstance();
      // What has been switched off leaves no list of folders behind.
      if (on) {
        await p.setString(_key, now);
      } else if (p.containsKey(_key)) {
        await p.remove(_key);
      }
    } catch (_) {
      // best-effort
    }
  }

  static Map<String, dynamic> _json(OpenTabs open) {
    // A server of Quick Connect leaves no trace.
    Object? place(({Remote remote, String path})? p) =>
        p == null || p.remote.temporary
        ? null
        : {
            'name': p.remote.isLocal
                ? storedFolderName(p.remote.name)
                : p.remote.name,
            'type': p.remote.type,
            'fs': p.remote.fs,
            'isLocal': p.remote.isLocal,
            'path': p.path,
          };
    return {
      'current': open.current,
      'tabs': [
        for (final t in open.tabs)
          {
            'a': place(t.a),
            if (t.split) ...{'b': place(t.b), 'side': t.side},
          },
      ],
    };
  }

  /// Null when it is not what [_json] writes.
  static OpenTabs? _parse(Object? raw) {
    if (raw is! String) return null;
    ({Remote remote, String path})? place(Object? p) => p == null
        ? null
        : (
            remote: Remote(
              name: (p as Map)['isLocal'] == true
                  ? shownFolderName(p['name'] as String)
                  : p['name'] as String,
              type: p['type'] as String,
              fs: p['fs'] as String,
              isLocal: p['isLocal'] == true,
            ),
            path: p['path'] as String,
          );
    try {
      final all = jsonDecode(raw) as Map;
      return (
        current: all['current'] as int,
        tabs: [
          for (final t in (all['tabs'] as List).cast<Map>())
            (
              a: place(t['a']),
              b: place(t['b']),
              split: t.containsKey('b'),
              side: t['side'] == 1 ? 1 : 0,
            ),
        ],
      );
    } catch (_) {
      return null;
    }
  }
}

final tabKeeperProvider = NotifierProvider<TabKeeper, void>(TabKeeper.new);

/// The classic layout has pane tabs rather than window tabs. It remembers its
/// active folder independently so a change of layout cannot overwrite the
/// window tabs belonging to the other styles.
class ClassicStartFolder extends Notifier<void> {
  static const _key = 'classic_start_folder_v1';
  bool _started = false;
  bool _loaded = false;
  bool _disposed = false;
  String? _written;
  ({Remote remote, String path})? _cloud;

  @override
  void build() => ref.onDispose(() => _disposed = true);

  bool get _classic =>
      ref.read(chosenLayoutProvider) == AppLayout.airclone &&
      ref.read(lookPreviewProvider) == null;

  int get _pane => ref.read(activePaneProvider);

  Future<void> start() async {
    if (_started) return;
    _started = true;
    ref
      ..listen(browserAProvider, (_, _) => _changed())
      ..listen(browserBProvider, (_, _) => _changed())
      ..listen(activePaneProvider, (_, _) => _changed())
      ..listen(engineControllerProvider, (_, _) => _changed())
      ..listen(remotesProvider, (_, _) => _changed())
      ..listen(restoreTabsProvider, (_, _) => _changed());
    try {
      await ref.read(restoreTabsProvider.notifier).ready;
      if (_disposed) return;
      if (ref.read(foldersNeedGrantProvider)) {
        await ref.read(userLocationsProvider.notifier).ready;
        if (_disposed) return;
      }
      final prefs = await SharedPreferences.getInstance();
      if (_disposed || !_classic) return;
      _written = prefs.getString(_key);
      final saved = TabKeeper._parse(_written);
      final place = saved?.tabs.firstOrNull?.a;
      final pane = ref.read(paneProvider(_pane));
      if (ref.read(restoreTabsProvider) &&
          pane.remote == null &&
          place != null) {
        final browser = ref.read(paneProvider(_pane).notifier);
        if (place.remote.isLocal) {
          unawaited(browser.open(place.remote, path: place.path));
        } else {
          _cloud = place;
          unawaited(browser.open(startupCloudFolder));
        }
      }
      _loaded = true;
      _changed();
    } catch (_) {
      // A failed preference read leaves the old session intact.
    }
  }

  void _changed() => scheduleMicrotask(() {
    if (_disposed || !_loaded || !_classic) return;
    final index = _pane;
    final pane = ref.read(paneProvider(index));
    if (_cloud case final place?) {
      if (pane.remote != startupCloudFolder) {
        // The user has already opened something else.
        _cloud = null;
      } else {
        final remotes = ref.read(remotesProvider);
        if (!ref.read(engineControllerProvider).isReady ||
            remotes.isLoading ||
            !remotes.hasValue) {
          return;
        }
        _cloud = null;
        final remote = remotes.requireValue
            .where((candidate) => candidate.name == place.remote.name)
            .firstOrNull;
        final browser = ref.read(paneProvider(index).notifier);
        if (remote == null) {
          browser.clear();
        } else {
          unawaited(browser.open(remote, path: place.path));
        }
        return;
      }
    }
    unawaited(_store(pane));
  });

  Future<void> _store(BrowserState pane) async {
    final remote = pane.remote;
    if (remote == startupCloudFolder || remote?.temporary == true) return;
    final remember = ref.read(restoreTabsProvider);
    final next = !remember || remote == null
        ? null
        : jsonEncode(
            TabKeeper._json((
              current: 0,
              tabs: [
                (
                  a: (remote: remote, path: pane.openFolder),
                  b: null,
                  split: false,
                  side: 0,
                ),
              ],
            )),
          );
    if (next == _written) return;
    _written = next;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (next == null) {
        await prefs.remove(_key);
      } else {
        await prefs.setString(_key, next);
      }
    } catch (_) {
      // Best-effort like the rest of the view preferences.
    }
  }
}

final classicStartFolderProvider = NotifierProvider<ClassicStartFolder, void>(
  ClassicStartFolder.new,
);

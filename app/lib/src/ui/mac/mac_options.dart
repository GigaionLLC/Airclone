/// What can be chosen in this layout alone.
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../state/app_layout.dart' show layoutPreferencesProvider;

/// "Enter opens": Enter opens what is selected, and F2 renames, as on Windows.
/// Off, also there: the keys belong to the layout and not to the system.
final macEnterOpensProvider = NotifierProvider<MacSwitch, bool>(
  () => MacSwitch('mac_enter_opens'),
);

/// The hint about Enter was shown and answered.
final macEnterHintSeenProvider = NotifierProvider<MacSwitch, bool>(
  () => MacSwitch('mac_enter_hint_seen'),
);

/// One switch, off until it was switched on, kept under [key].
class MacSwitch extends Notifier<bool> {
  MacSwitch(this.key);
  final String key;

  /// A choice made while the stored one was being read wins.
  bool _chosen = false;

  @override
  bool build() {
    final loaded = ref.watch(layoutPreferencesProvider);
    if (loaded != null) return loaded.get(key) == true;
    unawaited(_load());
    return false;
  }

  Future<void> _load() async {
    try {
      final p = await SharedPreferences.getInstance();
      if (!_chosen) state = p.get(key) == true;
    } catch (_) {
      // It stays off.
    }
  }

  Future<void> set(bool on) async {
    _chosen = true;
    state = on;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool(key, on);
    } catch (_) {
      // Best effort: it still holds for this run of the app.
    }
  }
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Whether Advanced mode can be switched off, as it could up to v1.1.
///
/// Deprecated and never true: people did not find what it hid. The switch in
/// Settings and the simple mode behind it are still here in case it has to come
/// back; tests override this to keep them working.
final advancedModeSwitchProvider = Provider<bool>((_) => false);

/// Whether the power-user features are shown: always, unless
/// [advancedModeSwitchProvider] says there is a choice. What was stored before
/// is then neither read nor changed.
class AdvancedMode extends Notifier<bool> {
  static const _key = 'advanced_mode';

  @override
  bool build() {
    if (!ref.watch(advancedModeSwitchProvider)) return true;
    _load();
    return false;
  }

  Future<void> _load() async {
    try {
      final p = await SharedPreferences.getInstance();
      state = p.getBool(_key) ?? false;
    } catch (_) {
      // keep default
    }
  }

  Future<void> set(bool v) async {
    if (!ref.read(advancedModeSwitchProvider)) return;
    state = v;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool(_key, v);
    } catch (_) {
      // best-effort
    }
  }
}

final advancedModeProvider = NotifierProvider<AdvancedMode, bool>(
  AdvancedMode.new,
);

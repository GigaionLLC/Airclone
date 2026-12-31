import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../ui/theme/tokens.dart' show Skin;

export '../ui/theme/tokens.dart' show Skin;

/// A skin stored by an earlier version before styles carried their own
/// (`skin` key). Null until loaded, or when only a newer version knows the
/// stored one.
class SavedSkin extends Notifier<Skin?> {
  static const _key = 'skin';

  @override
  Skin? build() {
    _load();
    return null;
  }

  Future<void> _load() async {
    try {
      final p = await SharedPreferences.getInstance();
      // A choice made during the load wins.
      state ??= Skin.values.asNameMap()[p.getString(_key)];
    } catch (_) {
      // keep default
    }
  }

  Future<void> set(Skin value) async {
    state = value;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_key, value.name);
    } catch (_) {
      // best-effort
    }
  }

  /// [value], which is in use already, was chosen as well. A skin from a newer
  /// version stays stored and comes back with that version.
  Future<void> keep(Skin value) async {
    try {
      final p = await SharedPreferences.getInstance();
      // Another tab of the browser may have stored a different one.
      await p.reload();
      final stored = p.get(_key);
      if (stored == null ||
          (stored != value.name &&
              Skin.values.any((skin) => skin.name == stored))) {
        await set(value);
      }
    } catch (_) {
      // best-effort
    }
  }
}

final savedSkinProvider = NotifierProvider<SavedSkin, Skin?>(SavedSkin.new);

/// The legacy saved skin, else Windows ([Skin.forHost]).
final skinProvider = Provider<Skin>(
  (ref) => ref.watch(savedSkinProvider) ?? Skin.forHost(),
);

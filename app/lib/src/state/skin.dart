import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../ui/theme/tokens.dart' show Skin;

export '../ui/theme/tokens.dart' show Skin;

/// The skin someone picked for the Airclone layout, persisted. Null until they
/// have, or when only a newer version knows the stored one.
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

  /// [value], which is in use already, was chosen as well. Stored only if
  /// nothing is: a skin from a newer version comes back with that version.
  Future<void> keep(Skin value) async {
    try {
      final p = await SharedPreferences.getInstance();
      if (!p.containsKey(_key)) await set(value);
    } catch (_) {
      // best-effort
    }
  }
}

final savedSkinProvider = NotifierProvider<SavedSkin, Skin?>(SavedSkin.new);

/// The skin of the Airclone layout: the one picked, else the host system's
/// ([Skin.forHost]), so that it reads like the file manager the user came from.
final skinProvider = Provider<Skin>(
  (ref) => ref.watch(savedSkinProvider) ?? Skin.forHost(),
);

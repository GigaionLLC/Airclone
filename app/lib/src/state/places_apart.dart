import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Remembers for 30 days which folders were found to be two (see `SamePlace`),
/// so that nothing has to be made online to find it out again.
///
/// What is asked with holds everything that is set for the remotes. When one of
/// them is edited or renamed, or a drive is mounted, it is another question. So
/// it is when another disk has the letter or a link leads elsewhere, because it
/// also holds which folder of which disk is meant.
abstract final class PlacesApart {
  static const _key = 'places_apart';
  static const _for = Duration(days: 30);

  /// How often it was forgotten, for what is kept elsewhere.
  static int get forgotten => _forgotten;
  static int _forgotten = 0;

  /// Somebody has signed in to a remote again or replaced its settings. Not
  /// everything that this changes can be seen in them.
  static Future<void> forget() async {
    _forgotten++;
    try {
      await (await SharedPreferences.getInstance()).remove(_key);
    } catch (_) {
      // There is nothing kept then.
    }
  }

  static Map<String, dynamic> _read(SharedPreferences p) {
    final known = jsonDecode(p.getString(_key) ?? '{}');
    final since = DateTime.now().subtract(_for).millisecondsSinceEpoch;
    return {
      if (known is Map)
        for (final MapEntry(:key, :value) in known.entries)
          if (value is int && value > since) '$key': value,
    };
  }

  /// It can hold a password, so only a hash is written down.
  static String _hash(List<String> pair) =>
      sha256.convert(utf8.encode(jsonEncode(pair))).toString();

  static Future<bool> has(List<String> pair) async {
    try {
      final known = _read(await SharedPreferences.getInstance());
      return known.containsKey(_hash(pair));
    } catch (_) {
      return false;
    }
  }

  static Future<void> add(List<String> pair) async {
    try {
      final p = await SharedPreferences.getInstance();
      final now = DateTime.now().millisecondsSinceEpoch;
      await p.setString(_key, jsonEncode({..._read(p), _hash(pair): now}));
    } catch (_) {
      // Asked again next time.
    }
  }
}

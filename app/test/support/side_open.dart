import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Preferences of a user who opened every group of the side bar. A new user
/// finds two of them closed, and most tests look for what is in those.
const kSideOpen = <String, Object>{
  'side_tree_v1': '{"groups":{"head:explorer":true,"head:pc":true}}',
  'mac_folded_sections': <String>[],
  'collapsed_sidebar_sections': '[]',
};

/// What is stored, without [kSideOpen] where that is still as it was put there.
Map<String, Object?> storedIn(SharedPreferences p) => {
  for (final k in p.getKeys())
    if (!_same(p.get(k), kSideOpen[k])) k: p.get(k),
};

bool _same(Object? a, Object? b) =>
    a is List && b is List ? listEquals(a, b) : a == b;

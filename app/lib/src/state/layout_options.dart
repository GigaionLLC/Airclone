/// How every layout with its own file views shows files: hidden ones, the ends
/// of names, check boxes, and how close rows stand. One choice for all windows
/// and remotes.
library;

import 'dart:async';
import 'dart:convert';

import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_layout.dart' show layoutPreferencesProvider;

@immutable
class LayoutOptions {
  const LayoutOptions({
    this.hiddenItems = true,
    this.extensions = true,
    this.checkBoxes = false,
    this.compact = false,
    this.explorerPlaces = true,
    this.explorerPlacesFolded = false,
  });

  /// Show hidden files and folders.
  final bool hiddenItems;

  /// Show the end of a name, such as `.txt`; see [shownName].
  final bool extensions;

  /// A box to tick beside every item, for a mouse.
  final bool checkBoxes;

  /// Rows closer together, for a mouse.
  final bool compact;

  /// Windows only: show what Explorer has on its left side, and whether that
  /// group is folded.
  final bool explorerPlaces;
  final bool explorerPlacesFolded;

  LayoutOptions copyWith({
    bool? hiddenItems,
    bool? extensions,
    bool? checkBoxes,
    bool? compact,
    bool? explorerPlaces,
    bool? explorerPlacesFolded,
  }) => LayoutOptions(
    hiddenItems: hiddenItems ?? this.hiddenItems,
    extensions: extensions ?? this.extensions,
    checkBoxes: checkBoxes ?? this.checkBoxes,
    compact: compact ?? this.compact,
    explorerPlaces: explorerPlaces ?? this.explorerPlaces,
    explorerPlacesFolded: explorerPlacesFolded ?? this.explorerPlacesFolded,
  );

  Map<String, dynamic> toJson() => {
    'hiddenItems': hiddenItems,
    'extensions': extensions,
    'checkBoxes': checkBoxes,
    'compact': compact,
    'explorerPlaces': explorerPlaces,
    'explorerPlacesFolded': explorerPlacesFolded,
  };

  static LayoutOptions fromJson(Map<String, dynamic> j) {
    const normal = LayoutOptions();
    bool read(String key, bool otherwise) =>
        j[key] is bool ? j[key] as bool : otherwise;
    return LayoutOptions(
      hiddenItems: read('hiddenItems', normal.hiddenItems),
      extensions: read('extensions', normal.extensions),
      checkBoxes: read('checkBoxes', normal.checkBoxes),
      compact: read('compact', normal.compact),
      explorerPlaces: read('explorerPlaces', normal.explorerPlaces),
      explorerPlacesFolded: read(
        'explorerPlacesFolded',
        normal.explorerPlacesFolded,
      ),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is LayoutOptions &&
      other.hiddenItems == hiddenItems &&
      other.extensions == extensions &&
      other.checkBoxes == checkBoxes &&
      other.compact == compact &&
      other.explorerPlaces == explorerPlaces &&
      other.explorerPlacesFolded == explorerPlacesFolded;

  @override
  int get hashCode => Object.hash(
    hiddenItems,
    extensions,
    checkBoxes,
    compact,
    explorerPlaces,
    explorerPlacesFolded,
  );
}

final layoutOptionsProvider =
    NotifierProvider<LayoutOptionsController, LayoutOptions>(
      LayoutOptionsController.new,
    );

class LayoutOptionsController extends Notifier<LayoutOptions> {
  static const _key = 'layout_options_v1';

  /// Something was chosen before the saved choice came in, which is then old.
  bool _chosen = false;

  @override
  LayoutOptions build() {
    final p = ref.read(layoutPreferencesProvider);
    if (p != null) return _read(p) ?? const LayoutOptions();
    unawaited(_load());
    return const LayoutOptions();
  }

  static LayoutOptions? _read(SharedPreferences p) {
    try {
      final raw = p.getString(_key);
      return raw == null
          ? null
          : LayoutOptions.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      // An unreadable value is the same as none.
      return null;
    }
  }

  Future<void> _load() async {
    try {
      final saved = _read(await SharedPreferences.getInstance());
      if (saved != null && !_chosen) state = saved;
    } catch (_) {
      // The normal choice holds.
    }
  }

  /// `change((o) => o.copyWith(compact: true))`.
  void change(LayoutOptions Function(LayoutOptions now) how) {
    final next = how(state);
    if (next == state) return;
    _chosen = true;
    state = next;
    unawaited(_save(next));
  }

  Future<void> _save(LayoutOptions options) async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_key, jsonEncode(options.toJson()));
    } catch (_) {
      // Best effort: the choice still holds for this run of the app.
    }
  }
}

/// The name to show for [file]: without its extension when those are off.
///
/// Only for looking at. A question about deleting, replacing or a conflict
/// shows the whole name, and so does everything that acts on the file.
String shownName(RcloneFile file, LayoutOptions options) =>
    file.name.substring(0, file.name.length - hiddenEnd(file, options).length);

/// What [shownName] leaves out, `.txt` with its dot, or an empty text. A rename
/// of the shown part puts this back behind it.
///
/// Never of a folder, of a name that starts with its only dot (`.gitignore`),
/// or of an end that is no extension: `Report 3.14`, `v1. Draft`.
String hiddenEnd(RcloneFile file, LayoutOptions options) {
  if (options.extensions || file.isDir) return '';
  final dot = file.name.lastIndexOf('.');
  if (dot <= 0) return '';
  final end = file.name.substring(dot);
  return _extension.hasMatch(end) ? end : '';
}

final _extension = RegExp(r'^\.(?=.*[A-Za-z])[A-Za-z0-9_+~-]+$');

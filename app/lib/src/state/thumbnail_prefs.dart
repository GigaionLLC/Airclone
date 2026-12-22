import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../rclone/models/remote.dart';

/// What one place shows in its thumbnail views.
enum ThumbChoice {
  all('Pictures and videos'),
  pictures('Pictures only'),
  off('Off, show icons');

  const ThumbChoice(this.label);
  final String label;
}

/// Where a folder shows a picture from inside it. On a remote that costs a
/// listing and a download for each folder on screen.
enum FolderPictures {
  here('On this computer'),
  everywhere('Everywhere'),
  never('Never');

  const FolderPictures(this.label);
  final String label;
}

/// Stands for every disk and folder of this computer, which share one choice.
/// No remote can have this name.
const kThisComputer = ':this-computer';

/// The key [remote]'s choice is kept under.
String thumbPlaceOf(Remote remote) =>
    remote.isLocal ? kThisComputer : remote.fs;

/// Whether reading a file of [remote] stays on this machine. Covers the
/// synthetic disks and a `local` remote from the config.
bool isOnThisMachine(Remote remote) => remote.isLocal || remote.type == 'local';

@immutable
class ThumbnailPrefs {
  const ThumbnailPrefs({
    this.off = const {},
    this.picturesOnly = const {},
    this.never = false,
    this.folders = FolderPictures.here,
    this.saveMobileData = true,
  });

  /// Places that show icons, and places that show pictures but not videos.
  final Set<String> off;
  final Set<String> picturesOnly;

  /// Icons everywhere, whatever the places say.
  final bool never;
  final FolderPictures folders;

  /// On mobile data only small pictures are downloaded.
  final bool saveMobileData;

  /// What was chosen for [place], whether or not [never] overrules it.
  ThumbChoice choiceFor(String place) => off.contains(place)
      ? ThumbChoice.off
      : picturesOnly.contains(place)
      ? ThumbChoice.pictures
      : ThumbChoice.all;

  bool shows(String place, {required bool video}) =>
      !never &&
      switch (choiceFor(place)) {
        ThumbChoice.all => true,
        ThumbChoice.pictures => !video,
        ThumbChoice.off => false,
      };

  /// Whether the folders of [remote] show a picture from inside them.
  bool showsFolderPictures(Remote remote) =>
      thumbnailsOn(remote, this) &&
      switch (folders) {
        FolderPictures.here => isOnThisMachine(remote),
        FolderPictures.everywhere => true,
        FolderPictures.never => false,
      };

  ThumbnailPrefs copyWith({
    Set<String>? off,
    Set<String>? picturesOnly,
    bool? never,
    FolderPictures? folders,
    bool? saveMobileData,
  }) => ThumbnailPrefs(
    off: off ?? this.off,
    picturesOnly: picturesOnly ?? this.picturesOnly,
    never: never ?? this.never,
    folders: folders ?? this.folders,
    saveMobileData: saveMobileData ?? this.saveMobileData,
  );
}

/// The user's thumbnail choices, persisted to SharedPreferences.
///
/// Thumbnails are on by default. Versions up to 1.1.0 knew only on and off for
/// a remote; the list they saved is still the list of places that are off, so a
/// choice made there keeps its meaning, also after going back to one of them.
class ThumbnailPrefsController extends Notifier<ThumbnailPrefs> {
  static const _offKey = 'thumb_disabled';
  static const _picturesKey = 'thumb_pictures_only';
  static const _neverKey = 'thumb_never';
  static const _foldersKey = 'thumb_folder_pictures';
  static const _mobileKey = 'thumb_save_mobile_data';

  late Future<void> _loaded;

  /// Whether the saved choices are in [state]. Until then it reads as "on
  /// everywhere", so whoever is about to use the network has to wait for
  /// [ready].
  bool isReady = false;
  Future<void> get ready => _loaded;

  @override
  ThumbnailPrefs build() {
    isReady = false;
    _loaded = _load();
    return const ThumbnailPrefs();
  }

  Future<void> _load() async {
    try {
      final p = await SharedPreferences.getInstance();
      state = ThumbnailPrefs(
        off: _places(p.getString(_offKey)),
        picturesOnly: _places(p.getString(_picturesKey)),
        never: p.getBool(_neverKey) ?? false,
        folders:
            FolderPictures.values.asNameMap()[p.getString(_foldersKey)] ??
            FolderPictures.here,
        saveMobileData: p.getBool(_mobileKey) ?? true,
      );
    } catch (_) {
      // Leave the state as it is.
    }
    isReady = true;
  }

  static Set<String> _places(String? raw) {
    try {
      return (jsonDecode(raw ?? '[]') as List).whereType<String>().toSet();
    } catch (_) {
      return const {};
    }
  }

  Future<void> _set(ThumbnailPrefs Function(ThumbnailPrefs old) change) async {
    // Or the saved choices would replace the one just made.
    if (!isReady) await _loaded;
    final now = state = change(state);
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(_offKey, jsonEncode(now.off.toList()));
      await p.setString(_picturesKey, jsonEncode(now.picturesOnly.toList()));
      await p.setBool(_neverKey, now.never);
      await p.setString(_foldersKey, now.folders.name);
      await p.setBool(_mobileKey, now.saveMobileData);
    } catch (_) {
      // Best effort: the choice still holds until the app closes.
    }
  }

  Future<void> choose(String place, ThumbChoice choice) => _set(
    (old) => old.copyWith(
      off: {
        ...old.off.where((p) => p != place),
        if (choice == ThumbChoice.off) place,
      },
      picturesOnly: {
        ...old.picturesOnly.where((p) => p != place),
        if (choice == ThumbChoice.pictures) place,
      },
    ),
  );

  /// The one switch of the Airclone layout: off, or everything.
  Future<void> toggle(String place) => choose(
    place,
    state.off.contains(place) ? ThumbChoice.all : ThumbChoice.off,
  );

  Future<void> setNever(bool v) => _set((old) => old.copyWith(never: v));
  Future<void> setFolders(FolderPictures v) =>
      _set((old) => old.copyWith(folders: v));
  Future<void> setSaveMobileData(bool v) =>
      _set((old) => old.copyWith(saveMobileData: v));
}

final thumbnailPrefsProvider =
    NotifierProvider<ThumbnailPrefsController, ThumbnailPrefs>(
      ThumbnailPrefsController.new,
    );

/// Whether [remote] shows any thumbnails at all.
bool thumbnailsOn(Remote remote, ThumbnailPrefs prefs) =>
    prefs.shows(thumbPlaceOf(remote), video: false);

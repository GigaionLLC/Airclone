import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'host_platform.dart';
import 'local_locations.dart';
import 'mac_bookmarks.dart';

/// The remembered default download folder (or null until one is chosen).
class DownloadDir extends Notifier<String?> {
  static const _key = 'download_dir';
  static const _bookmarkKey = 'download_dir_bookmark';

  /// The bookmark that macOS has opened for this run.
  String? _opened;

  @override
  String? build() {
    _load();
    return null;
  }

  String? get current => state;

  Future<void> _load() async {
    try {
      final p = await SharedPreferences.getInstance();
      state = p.getString(_key);
    } catch (_) {
      // keep null
    }
  }

  /// [bookmark] is what opens the folder again after a restart, where
  /// `bookmarksRequired`.
  Future<void> set(String? v, {String? bookmark}) async {
    state = (v == null || v.isEmpty) ? null : v;
    try {
      final p = await SharedPreferences.getInstance();
      if (state == null) {
        await p.remove(_key);
      } else {
        await p.setString(_key, state!);
      }
      if (!bookmarksRequired) return;
      if (state == null || bookmark == null) {
        await p.remove(_bookmarkKey);
      } else {
        await p.setString(_bookmarkKey, bookmark);
      }
    } catch (_) {
      // best-effort
    }
  }

  /// Whether the app may write to the folder. In the sandbox of the Mac App Store
  /// the path alone opens nothing after a restart, so its bookmark is started
  /// here, and held: downloads go on after the call that asked for them.
  Future<bool> open() async {
    if (!bookmarksRequired) return true;
    final p = await SharedPreferences.getInstance();
    final bookmark = p.getString(_bookmarkKey);
    if (bookmark == null) return false;
    if (bookmark == _opened) return true;
    final found = await resolveBookmark(bookmark);
    if (found == null || !await startAccess(bookmark)) return false;
    _opened = bookmark;
    // It was moved or renamed since.
    if (found.path != state) await set(found.path, bookmark: bookmark);
    return true;
  }
}

final downloadDirProvider = NotifierProvider<DownloadDir, String?>(
  DownloadDir.new,
);

/// When true, every download asks where to save (instead of using the default).
class DownloadAlwaysPrompt extends Notifier<bool> {
  static const _key = 'download_always_prompt';

  @override
  bool build() {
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
    state = v;
    try {
      final p = await SharedPreferences.getInstance();
      await p.setBool(_key, v);
    } catch (_) {
      // best-effort
    }
  }
}

final downloadAlwaysPromptProvider =
    NotifierProvider<DownloadAlwaysPrompt, bool>(DownloadAlwaysPrompt.new);

/// Resolves the folder a download should go to. Uses the remembered default
/// unless "always ask" is on (or there is no default yet), in which case it
/// opens a native folder picker and remembers the choice. Returns a
/// forward-slashed path with NO trailing slash, or null if the user cancelled.
///
/// iOS has no folder picker (file_selector's getDirectoryPath is not
/// implemented there: this threw, and Download did nothing, #46). It always
/// downloads into Downloads in the app's Documents, which is the "On My Device"
/// location here and On My iPhone → Airclone in the Files app.
Future<String?> resolveDownloadDir(WidgetRef ref) async {
  if (HostPlatform.isIOS) return iosDownloadDir();
  final always = ref.read(downloadAlwaysPromptProvider);
  final saved = ref.read(downloadDirProvider);
  if (!always && saved != null && saved.isNotEmpty) {
    final dir = ref.read(downloadDirProvider.notifier);
    if (!bookmarksRequired) return saved;
    if (await dir.open()) return dir.current;
  }
  return pickDownloadDir(ref);
}

/// Asks for the folder to download to and remembers it. Null if the user
/// cancelled.
Future<String?> pickDownloadDir(WidgetRef ref) async {
  final dir = ref.read(downloadDirProvider.notifier);
  final saved = ref.read(downloadDirProvider);
  if (bookmarksRequired) {
    // file_selector would return a path that is closed after a restart.
    final grant = await grantFolder(initialPath: saved);
    if (grant == null) return null;
    await dir.set(grant.path, bookmark: grant.bookmark);
    await dir.open();
    return dir.current;
  }
  final picked = await getDirectoryPath(
    initialDirectory: (saved != null && saved.isNotEmpty) ? saved : null,
  );
  if (picked == null) return null;
  final norm = picked.replaceAll('\\', '/');
  await dir.set(norm);
  return norm;
}

/// The iOS download folder (see [resolveDownloadDir]), created on first use.
/// Null when the Documents dir could not be resolved.
Future<String?> iosDownloadDir() async {
  if (iosDocumentsRoot.isEmpty) return null;
  final dir = Directory('$iosDocumentsRoot/Downloads');
  await dir.create(recursive: true);
  return dir.path;
}

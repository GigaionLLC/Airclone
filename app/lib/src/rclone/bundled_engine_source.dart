/// The older rclone engines that come with a build for computers, as programs
/// and as librclone for the engine inside the app: a folder beside the app,
/// `engines/`, with the files and a list of them, `engines.json`:
///
/// ```json
/// {"engines": [
///   {"version": "v1.75.2", "kind": "program",
///    "file": "rclone-v1.75.2.exe", "sha256": "…"},
///   {"version": "v1.75.2", "kind": "library",
///    "file": "librclone-v1.75.2.dll", "sha256": "…"},
///   {"version": "v1.76.1", "kind": "library", "sha256": "…"}
/// ]}
/// ```
///
/// `file` is a plain name in the same folder. `sha256` is of the file as it is
/// shipped (after code signing, where that changes it), and the list is written
/// by our own build. The current engine stays where it is; only its library can
/// be listed, without a `file`, so that it is checked too. Nothing is
/// downloaded and nothing is written here: the folder belongs to the package.
library;

// The hash is asked through BetaEngines.hashOf, which tests replace.
// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'dart:convert';
import 'dart:io';

import 'package:airclone_rc/airclone_rc.dart' show defaultLibrclonePath;

import '../state/host_platform.dart';
import 'beta_engine.dart' show BetaEngineError, BetaEngines;
import 'engine_version_source.dart';
import 'engine_versions.dart';

const kBundledEngineList = 'engines.json';

/// Where that folder is, if this platform has one. Null elsewhere.
String? bundledEngineFolder() {
  if (!HostPlatform.isWindows && !HostPlatform.isLinux) return null;
  final app = File(Platform.resolvedExecutable).parent.path;
  return '$app${HostPlatform.pathSeparator}engines';
}

class BundledEngineSource implements CheckedEngineSource {
  BundledEngineSource(this.folder, {String? currentLibrary})
    : currentLibrary = currentLibrary ?? defaultLibrclonePath();

  final String folder;

  /// The library of the current engine, which is not in [folder].
  final String currentLibrary;

  String _in(String name) => '$folder${HostPlatform.pathSeparator}$name';

  @override
  EngineDelivery get delivery => EngineDelivery.insideApp;

  @override
  bool get canChoose => File(_in(kBundledEngineList)).existsSync();

  /// (version, kind) to (path, SHA256). Empty when the list is missing or
  /// damaged.
  Future<Map<(String, String), (String, String)>> _list() async {
    try {
      final json = jsonDecode(
        await File(_in(kBundledEngineList)).readAsString(),
      );
      final found = <(String, String), (String, String)>{};
      for (final Object? entry
          in (json as Map<String, Object?>)['engines']! as List<Object?>) {
        if (entry case {
          'version': final String version,
          'kind': final String kind,
          'sha256': final String hash,
        }) {
          final file = entry['file'];
          if (file is String && _plain(file)) {
            found[(version, kind)] = (_in(file), hash);
          } else if (file == null &&
              kind == 'library' &&
              version == currentEngineVersion.version) {
            found[(version, kind)] = (currentLibrary, hash);
          }
        }
      }
      return found;
    } catch (_) {
      return const {};
    }
  }

  static bool _plain(String name) =>
      name != '..' && name != '.' && !name.contains(RegExp(r'[/\\:]'));

  Future<String?> _installed(PinnedEngineVersion pin, String kind) async {
    final entry = (await _list())[(pin.version, kind)];
    if (entry == null) return null;
    final (path, hash) = entry;
    if (!await File(path).exists()) return null;
    return await BetaEngines.hashOf(path) == hash ? path : null;
  }

  @override
  Future<String?> installedProgram(PinnedEngineVersion pin) =>
      _installed(pin, 'program');

  @override
  Future<String?> installedLibrary(PinnedEngineVersion pin) =>
      _installed(pin, 'library');

  @override
  Future<bool> intact(String path) async {
    for (final (file, hash) in (await _list()).values) {
      if (file == path) return await BetaEngines.hashOf(path) == hash;
    }
    // Nothing else of the folder may be used; anything outside is not its
    // business.
    return !path.startsWith(_in(''));
  }

  @override
  Future<void> makeAvailable(
    PinnedEngineVersion pin, {
    void Function(String message)? onStatus,
  }) async {
    if (await installedProgram(pin) != null) return;
    throw BetaEngineError(
      'rclone ${pin.version} is missing or damaged in this copy of Airclone.',
    );
  }
}

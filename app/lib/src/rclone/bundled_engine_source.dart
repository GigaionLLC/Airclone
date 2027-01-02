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
///
/// Builds that keep each library at a path of its own (the Apple builds, where
/// every version is a framework or a dylib in `Contents/Frameworks`) use
/// [BundledEngineSource.libraries] instead of a folder and `engines.json`. The
/// choice, checking, fallback and guard stay the same.
library;

// The hash is asked through BetaEngines.hashOf, which tests replace.
// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'dart:convert';
import 'dart:io';

import 'package:airclone_rc/airclone_rc.dart' show defaultLibrclonePath;

import '../state/build_flavor.dart';
import '../state/host_platform.dart';
import 'beta_engine.dart' show BetaEngineError, BetaEngines;
import 'engine_version_source.dart';
import 'engine_versions.dart';

const kBundledEngineList = 'engines.json';

/// The folder for a platform, when it has one. Windows and Linux keep it
/// beside the app (`engines/`); the direct Mac build in the app's resources
/// (`Contents/Resources/engines`). The Mac App Store build has no programs and
/// lists its libraries in Contents/Frameworks through its own source instead.
String? bundledEngineFolderFor({
  required bool isWindows,
  required bool isLinux,
  required bool isMacOS,
  required bool macAppStoreBuild,
  required String executable,
  required String separator,
}) {
  final file = File(executable);
  if (isMacOS) {
    if (macAppStoreBuild) return null;
    final contents = file.parent.parent.path;
    return '$contents${separator}Resources${separator}engines';
  }
  if (!isWindows && !isLinux) return null;
  return '${file.parent.path}${separator}engines';
}

/// Where that folder is, if this platform has one. Null elsewhere.
String? bundledEngineFolder() {
  if (HostPlatform.isWeb) return null;
  return bundledEngineFolderFor(
    isWindows: HostPlatform.isWindows,
    isLinux: HostPlatform.isLinux,
    isMacOS: HostPlatform.isMacOS,
    macAppStoreBuild: kMacAppStoreBuild,
    executable: Platform.resolvedExecutable,
    separator: HostPlatform.pathSeparator,
  );
}

class BundledEngineSource implements CheckedEngineSource {
  BundledEngineSource(this.folder, {String? currentLibrary})
    : currentLibrary = currentLibrary ?? defaultLibrclonePath(),
      _fixed = null;

  /// A build whose libraries are listed by the build itself, each at its own
  /// path, with no `engines.json` beside them. [libraries] maps a version
  /// (`v1.75.2` and so on) to the library file and optionally the SHA256 of
  /// its shipped bytes. The current library (`v1.76.1`) is included the same
  /// way so that it is checked too.
  ///
  /// A null `sha256` is for libraries in a signed app bundle (the Mac App
  /// Store, iPhone and iPad): Apple re-signs embedded frameworks and dylibs
  /// when they are uploaded, so a hash of the bytes we built would no longer
  /// match. The system verifies the signature of the app and of every nested
  /// code item; here only the listed path's presence is checked, and the
  /// engine's own version is checked when it starts.
  BundledEngineSource.libraries(
    Map<String, ({String path, String? sha256})> libraries, {
    String? currentLibrary,
  }) : folder = '',
       currentLibrary = currentLibrary ?? defaultLibrclonePath(),
       _fixed = _fixedLibraries(libraries);

  static Map<(String, String), (String, String?)> _fixedLibraries(
    Map<String, ({String path, String? sha256})> libraries,
  ) => {
    for (final MapEntry(:key, :value) in libraries.entries)
      (key, 'library'): (value.path, value.sha256),
  };

  final String folder;

  /// The library of the current engine, which is not in [folder].
  final String currentLibrary;

  /// The listed libraries of [BundledEngineSource.libraries], else null.
  final Map<(String, String), (String, String?)>? _fixed;

  String _in(String name) => '$folder${HostPlatform.pathSeparator}$name';

  @override
  EngineDelivery get delivery => EngineDelivery.insideApp;

  @override
  bool get canChoose =>
      _fixed?.isNotEmpty ?? File(_in(kBundledEngineList)).existsSync();

  @override
  bool get downloadsProgram => _fixed == null;

  @override
  Future<bool> includesProgram(PinnedEngineVersion pin) async =>
      (await _list()).containsKey((pin.version, 'program'));

  /// (version, kind) to (path, SHA256 or null when the bundle signature is the
  /// check). Empty when the list is missing or damaged.
  Future<Map<(String, String), (String, String?)>> _list() async {
    if (_fixed case final fixed?) return fixed;
    try {
      final json = jsonDecode(
        await File(_in(kBundledEngineList)).readAsString(),
      );
      final found = <(String, String), (String, String?)>{};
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
    if (hash != null && await BetaEngines.hashOf(path) != hash) return null;
    return path;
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
      if (file != path) continue;
      if (hash != null) return await BetaEngines.hashOf(path) == hash;
      // No hash: the list is part of a signed app bundle, and the operating
      // system verifies the signature of every framework and dylib in it.
      return await File(path).exists();
    }
    if (_fixed != null) {
      // A listed build knows only its listed files; another path (a program
      // named in Settings, the download folder) is not its business.
      return true;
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

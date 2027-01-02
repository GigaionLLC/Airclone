/// How a pinned engine reaches this installation. Android can add a
/// store-delivered implementation without changing the choice or safety rules.
library;

import 'dart:io' show Platform;

import 'package:airclone_rc/airclone_rc.dart' show defaultLibrclonePath;

import '../state/build_flavor.dart';
import '../state/host_platform.dart';
import 'android_engine_source.dart';
import 'bundled_engine_source.dart';
import 'engine_versions.dart';
import 'rclone_engine.dart';

enum EngineDelivery { download, insideApp, store }

abstract interface class EngineVersionSource {
  EngineDelivery get delivery;
  bool get canChoose;

  /// Whether a program this source does not carry may be downloaded from
  /// rclone at run time. True only for the direct desktop builds; false for a
  /// store, the Apple library lists and Android/iPhone.
  bool get downloadsProgram;

  /// Whether this build/package itself carries the program for [pin] (listed
  /// in engines.json, bundled in the APK, or delivered by its store).
  Future<bool> includesProgram(PinnedEngineVersion pin);

  Future<void> makeAvailable(
    PinnedEngineVersion pin, {
    void Function(String message)? onStatus,
  });
  Future<String?> installedProgram(PinnedEngineVersion pin);
}

/// A source whose files are checked before each start, and that also has
/// librclone for the engine inside the app.
abstract interface class CheckedEngineSource implements EngineVersionSource {
  /// The librclone of [pin], if it is here and has its bytes.
  Future<String?> installedLibrary(PinnedEngineVersion pin);

  /// False only for a program or library of this source that is not the one it
  /// should be.
  Future<bool> intact(String path);
}

/// Where the library of [version] lives in a signed Apple app bundle:
/// `Frameworks/RcloneEngine.framework/RcloneEngine` (current) or
/// `Frameworks/RcloneEngine_X_Y_Z.framework/RcloneEngine_X_Y_Z` (older) on
/// iPhone and iPad, and `Contents/Frameworks/librclone.dylib` or
/// `librclone-X.Y.Z.dylib` in the Mac App Store build. Null off those Apple
/// layouts or for an unknown version.
///
/// Kept pure so the names can be tested without an Apple host and checked
/// against the scripts that build them (`dev/ios/build-librclone-ios.sh` and
/// `dev/desktop/build-librclone-older.sh`).
String? appleEngineLibraryPath({
  required bool isIOS,
  required bool macAppStore,
  required String executable,
  required String separator,
  required String version,
}) {
  final parts = executable.split(RegExp(r'[/\\]'));
  if (parts.isNotEmpty && parts.last.isNotEmpty) parts.removeLast();
  final n = version.startsWith('v') ? version.substring(1) : version;
  String join(List<String> tail) => [...parts, ...tail].join(separator);
  if (isIOS) {
    final name = version == currentEngineVersion.version
        ? 'RcloneEngine'
        : 'RcloneEngine_${n.replaceAll('.', '_')}';
    return join(['Frameworks', '$name.framework', name]);
  }
  if (!macAppStore || parts.isEmpty || parts.last != 'MacOS') return null;
  parts.removeLast();
  final name = version == currentEngineVersion.version
      ? 'librclone.dylib'
      : 'librclone-$n.dylib';
  return join(['Frameworks', name]);
}

/// The libraries of a signed Apple bundle: the two versions the app carries,
/// each at its own path, with no byte hash.
///
/// The list comes from [pinnedEngineVersions] compiled into the app (generated
/// from `dev/rclone-versions.json`), never from a writable file, so it cannot
/// be extended or pointed elsewhere. No SHA256 of the shipped Mach-O is kept:
/// Apple re-signs embedded frameworks and dylibs on upload, which changes their
/// bytes. The system checks the code signature of the app and of everything
/// nested in it; a modified or replaced library fails that check, and the app
/// checks the engine's reported version when it starts.
Map<String, ({String path, String? sha256})> appleEngineLibraries({
  required bool isIOS,
  required bool macAppStore,
  required String executable,
  required String separator,
}) => {
  for (final pin in pinnedEngineVersions)
    if (appleEngineLibraryPath(
          isIOS: isIOS,
          macAppStore: macAppStore,
          executable: executable,
          separator: separator,
          version: pin.version,
        )
        case final path?)
      pin.version: (path: path, sha256: null),
};

/// The libraries a build carries and lists itself, rather than in an
/// `engines/` folder: the Mac App Store build's libraries in
/// `Contents/Frameworks` and the phones' frameworks. Returns a
/// `BundledEngineSource.libraries(...)` with the paths from
/// [appleEngineLibraries]; the shared choice, checking and fallback then work
/// unchanged. Null on the other builds.
EngineVersionSource? libraryListEngineSource() {
  if (HostPlatform.isWeb) return null;
  final isIOS = HostPlatform.isIOS;
  final macAppStore = HostPlatform.isMacOS && kMacAppStoreBuild;
  if (!isIOS && !macAppStore) return null;
  final libraries = appleEngineLibraries(
    isIOS: isIOS,
    macAppStore: macAppStore,
    executable: Platform.resolvedExecutable,
    separator: HostPlatform.pathSeparator,
  );
  if (libraries.isEmpty) return null;
  return BundledEngineSource.libraries(
    libraries,
    currentLibrary: defaultLibrclonePath(),
  );
}

/// The source of this platform when it is not the download that
/// `BetaEngines` does itself: Android, where the older engine comes inside the
/// APK or from the store, a build that lists its own libraries, and a computer
/// build that has them beside or inside the app. Null for none. A function,
/// because the headless and background entry points must find it too, without
/// anything set up first.
EngineVersionSource? deliveredEngineSource() {
  if (HostPlatform.isAndroid) {
    return kOlderEnginesBuild
        ? const AndroidEngineSource(fromStore: kPlayBuild)
        : null;
  }
  if (libraryListEngineSource() case final own?) return own;
  final folder = bundledEngineFolder();
  if (folder == null) return null;
  final bundled = BundledEngineSource(folder);
  // A store's copy never downloads an engine, also with the folder gone.
  return bundled.canChoose || RcloneEngine.isStoreManaged() ? bundled : null;
}

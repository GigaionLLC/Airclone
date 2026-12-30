/// How a pinned engine reaches this installation. Android can add a
/// store-delivered implementation without changing the choice or safety rules.
library;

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

/// The source of this platform when it is not the download that
/// `BetaEngines` does itself: Android, where the older engines come inside the
/// APK or from the store, and a computer build that has them beside the app.
/// Null for none. A function, because the headless and background entry points
/// must find it too, without anything set up first.
EngineVersionSource? deliveredEngineSource() {
  if (HostPlatform.isAndroid) {
    return kOlderEnginesBuild
        ? const AndroidEngineSource(fromStore: kPlayBuild)
        : null;
  }
  final folder = bundledEngineFolder();
  if (folder == null) return null;
  final bundled = BundledEngineSource(folder);
  // A store's copy never downloads an engine, also with the folder gone.
  return bundled.canChoose || RcloneEngine.isStoreManaged() ? bundled : null;
}

/// How a pinned engine reaches this installation. Android can add a
/// store-delivered implementation without changing the choice or safety rules.
library;

import '../state/build_flavor.dart';
import 'android_engine_source.dart';
import 'engine_versions.dart';
import '../state/host_platform.dart';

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

/// The source of this platform when it is not the download that
/// `BetaEngines` does itself: Android, where the older engines come inside the
/// APK or from the store. Null for none. A function, because the headless and
/// background entry points must find it too, without anything set up first.
EngineVersionSource? deliveredEngineSource() =>
    HostPlatform.isAndroid && kOlderEnginesBuild
    ? const AndroidEngineSource(fromStore: kPlayBuild)
    : null;

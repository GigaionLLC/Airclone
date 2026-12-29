/// How a pinned engine reaches this installation. Android can add a
/// store-delivered implementation without changing the choice or safety rules.
library;

import 'engine_versions.dart';

enum EngineDelivery { download, insideApp, store }

abstract interface class EngineVersionSource {
  EngineDelivery get delivery;
  bool get canChoose;
  Future<void> makeAvailable(PinnedEngineVersion pin, {
    void Function(String message)? onStatus,
  });
  Future<String?> installedProgram(PinnedEngineVersion pin);
}

/// A Store or bundled build reports its running version, but cannot fetch code.
class FixedEngineVersionSource implements EngineVersionSource {
  const FixedEngineVersionSource(this.delivery);
  @override
  final EngineDelivery delivery;
  @override
  bool get canChoose => false;
  @override
  Future<String?> installedProgram(PinnedEngineVersion pin) async => null;
  @override
  Future<void> makeAvailable(PinnedEngineVersion pin, {
    void Function(String message)? onStatus,
  }) async => throw StateError('This build receives rclone with the app.');
}

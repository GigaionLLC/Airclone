/// Own small copy of the frozen bridge contract (DECISIONS.md) used until
/// `packages/airclone_ipc` from lane airclone-14-ipc lands.
library;

abstract class BridgeConnection {
  Stream<Map<String, Object?>> get frames;
  Future<void> send(Map<String, Object?> frame);
  Future<void> close();
}

abstract class BridgeListener {
  Stream<BridgeConnection> get connections;
  Future<void> close();
}

abstract class BridgeEndpoint {
  Future<BridgeListener> listen();
  Future<BridgeConnection?> connect();
}

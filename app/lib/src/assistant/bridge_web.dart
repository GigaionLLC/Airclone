abstract class BridgeConnection {
  Stream<Map<String, Object?>> get frames;
  Future<void> send(Map<String, Object?> frame);
  Future<void> close();
}

abstract class BridgeListener {
  Stream<BridgeConnection> get connections;
  Future<void> close();
}

typedef BridgeListen = Future<BridgeListener> Function();

BridgeListen? get bridgeListen => null;

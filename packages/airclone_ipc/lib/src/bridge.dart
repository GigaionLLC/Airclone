/// The connection, listener and endpoint surface frozen in the bridge contract.
library;

/// One local bridge connection.
///
/// [frames] yields only validated frames (server side: client->app; client
/// side: app->client). A protocol error from the app side of a server
/// connection sends one `error` frame and closes the connection.
abstract class BridgeConnection {
  Stream<Map<String, Object?>> get frames;

  Future<void> send(Map<String, Object?> frame);

  Future<void> close();
}

/// Accepts local bridge connections until it is closed.
abstract class BridgeListener {
  Stream<BridgeConnection> get connections;

  Future<void> close();
}

/// The endpoint cannot be used as requested (bad folder, wrong owner or
/// permissions, too long path, missing environment, platform error).
class BridgeException implements Exception {
  const BridgeException(this.message);

  final String message;

  @override
  String toString() => 'BridgeException: $message';
}

/// Another listener already owns the endpoint.
class BridgeInUseException extends BridgeException {
  const BridgeInUseException([
    super.message = 'another Airclone bridge listener is already running',
  ]);

  @override
  String toString() => 'BridgeInUseException: $message';
}

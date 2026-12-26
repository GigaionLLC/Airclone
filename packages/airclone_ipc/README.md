# airclone_ipc

The local, same-user bridge between Airclone's app process and the thin clients
(`airclone-cli` and `airclone --mcp`) on the same computer.

No network port is ever opened. On Linux and macOS the endpoint is a Unix
domain socket (`0600`) in a private folder (`0700`) owned by the current user,
with the peer's user id checked with `SO_PEERCRED` / `LOCAL_PEERCRED`. On
Windows it is a named pipe with a current-user-only DACL, a random name per
start written to an owner-only file, `PIPE_REJECT_REMOTE_CLIENTS` and
`FILE_FLAG_FIRST_PIPE_INSTANCE`; pipe I/O is overlapped so the app's main
isolate never blocks.

## Contract

One JSON object per line, UTF-8, at most 1 MiB client→app and 4 MiB
app→client. A larger, malformed or unknown frame is answered with an `error`
frame (from the app) and the connection closes. Unknown keys and wrong types
are refused on both sides.

```dart
abstract class BridgeConnection {
  Stream<Map<String, Object?>> get frames;
  Future<void> send(Map<String, Object?> frame);
  Future<void> close();
}

abstract class BridgeListener {
  Stream<BridgeConnection> get connections;
  Future<void> close();
}

class BridgeEndpoint {
  static BridgeEndpoint forThisUser({Map<String, String>? environment, String? operatingSystem});
  Future<BridgeListener> listen();
  Future<BridgeConnection?> connect(); // null = nobody listens
}
```

Typed frames live in `src/frames.dart` (`ClientFrame`, `AppFrame` and their
subclasses) with strict `parse` methods. `BridgeConnection` validates every
frame it reads and writes: a server-side connection expects `hello` first and
once, refuses a second `hello`, refuses `settings` unless the connection's
`hello` said `mode: "cli"`, and enforces the byte limits per direction.

See `lib/airclone_ipc.dart` for the public exports.

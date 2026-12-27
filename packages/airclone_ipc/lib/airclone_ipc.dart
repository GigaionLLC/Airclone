/// The local, same-user bridge endpoint Airclone uses between its app process
/// and the thin clients on the same computer.
///
/// Linux and macOS use a Unix domain socket (`0600`) in a private folder
/// (`0700`) owned by this user, with peer user-id checks. Windows uses a named
/// pipe with a current-user-only DACL and overlapped I/O. No network port is
/// ever opened.
library;

export 'src/bridge.dart';
export 'src/endpoint.dart';
export 'src/frames.dart';

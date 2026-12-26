import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'bridge_contract.dart';

/// Temporary local implementation of the IPC endpoint until the real
/// `packages/airclone_ipc` (lane airclone-14-ipc) is merged. Same paths and
/// framing as the frozen contract, POSIX Unix socket only.
class UnixBridgeEndpoint implements BridgeEndpoint {
  final Map<String, String> environment;
  final String operatingSystem;

  UnixBridgeEndpoint(this.environment, this.operatingSystem);

  String get directory {
    String env(String key) => environment[key] ?? '';
    if (operatingSystem == 'windows') {
      final local = env('LOCALAPPDATA');
      return '$local\\Gigaion\\Airclone\\run';
    }
    if (operatingSystem == 'macos' ||
        operatingSystem == 'macos_x64' ||
        operatingSystem == 'macos_arm64') {
      final home = env('HOME');
      return '$home/Library/Caches/com.gigaionllc.airclone/run';
    }
    final runtime = env('XDG_RUNTIME_DIR');
    if (runtime.isNotEmpty) return '$runtime/airclone';
    final home = env('HOME');
    return '$home/.cache/airclone/run';
  }

  String get socketPath {
    final sep = operatingSystem == 'windows' ? '\\' : '/';
    return '$directory${sep}bridge.sock';
  }

  @override
  Future<BridgeConnection?> connect() async {
    if (operatingSystem == 'windows') {
      throw UnsupportedError('Named pipe client not available yet');
    }
    final path = socketPath;
    try {
      final socket = await Socket.connect(
        InternetAddress(path, type: InternetAddressType.unix),
        0,
        timeout: const Duration(seconds: 3),
      );
      return SocketBridgeConnection(socket);
    } on SocketException catch (error) {
      final code = error.osError?.errorCode;
      // ENOENT (2), ECONNREFUSED (111 Linux, 61 macOS): nobody listens.
      if (code == 2 || code == 111 || code == 61) return null;
      final message = error.message.toLowerCase();
      if (message.contains('no such file') ||
          message.contains('connection refused')) {
        return null;
      }
      rethrow;
    } on PathNotFoundException {
      return null;
    }
  }

  @override
  Future<BridgeListener> listen() {
    throw UnsupportedError('The thin client only connects');
  }
}

/// A line-delimited JSON connection over a Unix socket.
class SocketBridgeConnection implements BridgeConnection {
  final Socket _socket;
  final StreamController<Map<String, Object?>> _frames =
      StreamController<Map<String, Object?>>.broadcast();
  final List<int> _buffer = <int>[];
  Future<void> _writes = Future<void>.value();
  StreamSubscription<Uint8List>? _subscription;
  bool _closed = false;
  bool _shutDown = false;

  SocketBridgeConnection(this._socket) {
    _subscription = _socket.listen(
      _onData,
      onError: (Object error, StackTrace stackTrace) {
        if (!_frames.isClosed) _frames.addError(error, stackTrace);
        _shutdown();
      },
      onDone: _shutdown,
      cancelOnError: false,
    );
  }

  @override
  Stream<Map<String, Object?>> get frames => _frames.stream;

  void _onData(List<int> chunk) {
    _buffer.addAll(chunk);
    var start = 0;
    for (var i = 0; i < _buffer.length; i++) {
      if (_buffer[i] != 0x0A) continue;
      final line = _buffer.sublist(start, i);
      start = i + 1;
      if (line.isEmpty) continue;
      final text = utf8.decode(line, allowMalformed: true);
      try {
        final decoded = jsonDecode(text);
        if (decoded is Map) {
          _frames.add(decoded.cast<String, Object?>());
        }
      } on FormatException {
        // The bridge contract closes on malformed frames; an invalid line is
        // ignored here and the connection dies on EOF if the app closes it.
      }
    }
    if (start > 0) _buffer.removeRange(0, start);
  }

  @override
  Future<void> send(Map<String, Object?> frame) {
    if (_closed) {
      return Future<void>.error(StateError('Bridge connection is closed'));
    }
    final line = '${jsonEncode(frame)}\n';
    final next = _writes.then((_) async {
      if (_closed) return;
      _socket.add(utf8.encode(line));
      await _socket.flush();
    });
    _writes = next.catchError((Object _) {});
    return next;
  }

  @override
  Future<void> close() async {
    if (_closed && _shutDown) return;
    _closed = true;
    final subscription = _subscription;
    _subscription = null;
    try {
      await subscription?.cancel();
    } catch (_) {
      // Already gone.
    }
    try {
      _socket.destroy();
    } catch (_) {
      // Already gone.
    }
    await _shutdown();
  }

  Future<void> _shutdown() async {
    if (_shutDown) return;
    _shutDown = true;
    _closed = true;
    final subscription = _subscription;
    _subscription = null;
    try {
      await subscription?.cancel();
    } catch (_) {}
    try {
      _socket.destroy();
    } catch (_) {}
    if (!_frames.isClosed) await _frames.close();
  }
}

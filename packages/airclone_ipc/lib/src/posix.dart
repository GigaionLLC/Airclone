import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'bridge.dart';
import 'frames.dart';
import 'framing.dart';

/// The bits of POSIX libc the endpoint needs, called through FFI so no helper
/// program (chmod, mkdir, stat) is ever started.
class PosixLibc {
  PosixLibc._();

  static final PosixLibc instance = PosixLibc._();

  late final DynamicLibrary _lib = _open();

  late final int Function(Pointer<Utf8>, int) chmod = _lib
      .lookupFunction<
        Int32 Function(Pointer<Utf8>, Uint32),
        int Function(Pointer<Utf8>, int)
      >('chmod');

  late final int Function(Pointer<Utf8>, int) mkdir = _lib
      .lookupFunction<
        Int32 Function(Pointer<Utf8>, Uint32),
        int Function(Pointer<Utf8>, int)
      >('mkdir');

  late final int Function(Pointer<Utf8>) unlink = _lib
      .lookupFunction<
        Int32 Function(Pointer<Utf8>),
        int Function(Pointer<Utf8>)
      >('unlink');

  late final int Function(Pointer<Utf8>, Pointer<Uint8>) _lstat = _lib
      .lookupFunction<
        Int32 Function(Pointer<Utf8>, Pointer<Uint8>),
        int Function(Pointer<Utf8>, Pointer<Uint8>)
      >('lstat');

  late final int Function() _geteuid = _lib
      .lookupFunction<Uint32 Function(), int Function()>('geteuid');

  late final Pointer<Int32> Function() _errnoLocation = Platform.isMacOS
      ? _lib.lookupFunction<
          Pointer<Int32> Function(),
          Pointer<Int32> Function()
        >('__error')
      : _lib.lookupFunction<
          Pointer<Int32> Function(),
          Pointer<Int32> Function()
        >('__errno_location');

  static DynamicLibrary _open() {
    if (Platform.isMacOS) {
      return DynamicLibrary.open('/usr/lib/libSystem.B.dylib');
    }
    return DynamicLibrary.open('libc.so.6');
  }

  int get euid => _geteuid();

  int errno() => _errnoLocation().value;

  void chmodOrThrow(String path, int mode) {
    final native = path.toNativeUtf8();
    try {
      if (chmod(native, mode) != 0) {
        throw BridgeException('chmod($path) failed: error ${errno()}');
      }
    } finally {
      malloc.free(native);
    }
  }

  void mkdirOrThrow(String path, int mode) {
    final native = path.toNativeUtf8();
    try {
      if (mkdir(native, mode) != 0) {
        throw BridgeException('mkdir($path) failed: error ${errno()}');
      }
    } finally {
      malloc.free(native);
    }
  }

  void unlinkIfPresent(String path) {
    final native = path.toNativeUtf8();
    try {
      if (unlink(native) != 0) {
        final err = errno();
        if (err != 2) {
          throw BridgeException('unlink($path) failed: error $err');
        }
      }
    } finally {
      malloc.free(native);
    }
  }

  /// lstat (never follows a leaf link); null when the path does not exist.
  PosixStat? lstat(String path) {
    final native = path.toNativeUtf8();
    final buffer = calloc<Uint8>(512);
    try {
      final result = _lstat(native, buffer);
      if (result != 0) {
        final err = errno();
        if (err == 2) return null;
        throw BridgeException('lstat($path) failed: error $err');
      }
      final bytes = buffer.asTypedList(512);
      final data = ByteData.sublistView(bytes);
      final abi = Abi.current();
      final int mode;
      final int uid;
      final int ino;
      if (Platform.isLinux && abi == Abi.linuxX64) {
        mode = data.getUint32(24, Endian.host);
        uid = data.getUint32(28, Endian.host);
        ino = data.getUint64(8, Endian.host);
      } else if (Platform.isLinux && abi == Abi.linuxArm64) {
        mode = data.getUint32(16, Endian.host);
        uid = data.getUint32(24, Endian.host);
        ino = data.getUint64(8, Endian.host);
      } else if (Platform.isMacOS &&
          (abi == Abi.macosX64 || abi == Abi.macosArm64)) {
        mode = data.getUint16(4, Endian.host);
        uid = data.getUint32(16, Endian.host);
        ino = data.getUint64(8, Endian.host);
      } else {
        throw BridgeException('unsupported POSIX ABI: $abi');
      }
      return PosixStat._(mode: mode, uid: uid, ino: ino);
    } finally {
      calloc.free(buffer);
      malloc.free(native);
    }
  }
}

const int _sIfmt = 0xF000;
const int _sIfDir = 0x4000;
const int _sIfLnk = 0xA000;
const int _sIfSock = 0xC000;

class PosixStat {
  const PosixStat._({required this.mode, required this.uid, required this.ino});

  final int mode;
  final int uid;
  final int ino;

  int get permissions => mode & 0x1FF;
  bool get isDirectory => (mode & _sIfmt) == _sIfDir;
  bool get isSocket => (mode & _sIfmt) == _sIfSock;
  bool get isLink => (mode & _sIfmt) == _sIfLnk;
}

/// Reads the effective user id of the peer behind an accepted or connected
/// Unix socket (Linux SO_PEERCRED, macOS LOCAL_PEERCRED).
class PosixPeer {
  PosixPeer._();

  static int uidOf(RawSocket socket) {
    if (Platform.isLinux) {
      const soPeerCred = 17;
      final value = socket.getRawOption(
        RawSocketOption(RawSocketOption.levelSocket, soPeerCred, Uint8List(12)),
      );
      if (value.lengthInBytes < 8) {
        throw const BridgeException('peer credentials are truncated');
      }
      return ByteData.sublistView(value).getUint32(4, Endian.host);
    }
    if (Platform.isMacOS) {
      // SOL_LOCAL = 0, LOCAL_PEERCRED = 1, struct xucred (76 bytes):
      // cr_version u_int, cr_uid uid_t, cr_ngroups short, cr_groups[16] gid_t.
      const solLocal = 0;
      const localPeerCred = 1;
      final value = socket.getRawOption(
        RawSocketOption(solLocal, localPeerCred, Uint8List(76)),
      );
      if (value.lengthInBytes < 8) {
        throw const BridgeException('peer credentials are truncated');
      }
      final data = ByteData.sublistView(value);
      if (data.getUint32(0, Endian.host) != 0) {
        throw const BridgeException('unknown peer credential version');
      }
      return data.getUint32(4, Endian.host);
    }
    throw const BridgeException('peer credentials are not supported here');
  }
}

void checkSocketPathLength(String socketPath) {
  final length = utf8.encode(socketPath).length;
  if (Platform.isMacOS && length > 103) {
    throw BridgeException(
      'socket path is too long for macOS: $length bytes (limit 103)',
    );
  }
  if (Platform.isLinux && length > 107) {
    throw BridgeException(
      'socket path is too long for Linux: $length bytes (limit 107)',
    );
  }
}

void _ensurePrivateFolder(String folder) {
  final libc = PosixLibc.instance;
  final existing = libc.lstat(folder);
  if (existing != null) {
    _validatePrivateFolder(folder, existing);
    return;
  }
  _createParentDirectories(folder);
  libc.mkdirOrThrow(folder, 0x1C0);
  libc.chmodOrThrow(folder, 0x1C0);
  final created = libc.lstat(folder);
  if (created == null) {
    throw BridgeException('endpoint folder was not created: $folder');
  }
  _validatePrivateFolder(folder, created);
}

void _validatePrivateFolder(String folder, PosixStat info) {
  if (info.isLink) {
    throw BridgeException('endpoint folder is a link: $folder');
  }
  if (!info.isDirectory) {
    throw BridgeException('endpoint folder is not a directory: $folder');
  }
  if (info.uid != PosixLibc.instance.euid) {
    throw BridgeException('endpoint folder belongs to another user: $folder');
  }
  if (info.permissions != 0x1C0) {
    throw BridgeException(
      'endpoint folder must have permissions 0700: $folder '
      '(has 0${info.permissions.toRadixString(8).padLeft(3, '0')})',
    );
  }
}

void _createParentDirectories(String path) {
  final parts = path.split('/');
  if (parts.length < 2) return;
  var prefix = '';
  for (final part in parts.sublist(0, parts.length - 1)) {
    if (part.isEmpty) continue;
    if (prefix.isEmpty) {
      prefix = path.startsWith('/') ? '/$part' : part;
    } else {
      prefix = '$prefix/$part';
    }
    final info = PosixLibc.instance.lstat(prefix);
    if (info == null) {
      PosixLibc.instance.mkdirOrThrow(prefix, 0x1C0);
      PosixLibc.instance.chmodOrThrow(prefix, 0x1C0);
    } else if (!Directory(prefix).existsSync()) {
      throw BridgeException('endpoint parent is not a directory: $prefix');
    }
  }
}

Future<BridgeListener> listenPosix(String folder, String socketPath) async {
  checkSocketPathLength(socketPath);
  _ensurePrivateFolder(folder);
  final libc = PosixLibc.instance;
  final existing = libc.lstat(socketPath);
  if (existing != null) {
    if (existing.isLink) {
      throw BridgeException('endpoint socket path is a link: $socketPath');
    }
    if (!existing.isSocket) {
      throw BridgeException(
        'endpoint path exists and is not a socket: $socketPath',
      );
    }
    if (existing.uid != libc.euid) {
      throw BridgeException('endpoint socket belongs to another user');
    }
    // An unanswered socket of this user in our private folder is stale
    // whatever its rights are: a crash between bind and chmod must not block
    // the endpoint forever.
    if (await _socketAnswers(socketPath)) {
      throw const BridgeInUseException();
    }
    final again = libc.lstat(socketPath);
    if (again != null &&
        again.isSocket &&
        again.ino == existing.ino &&
        again.uid == libc.euid) {
      libc.unlinkIfPresent(socketPath);
    }
  }
  RawServerSocket server;
  try {
    server = await RawServerSocket.bind(
      InternetAddress(socketPath, type: InternetAddressType.unix),
      0,
    );
  } on SocketException catch (error) {
    final code = error.osError?.errorCode;
    final message = error.message.toLowerCase();
    if (code == 98 ||
        code == 48 ||
        message.contains('address already in use')) {
      throw const BridgeInUseException();
    }
    throw BridgeException('cannot bind endpoint socket: ${error.message}');
  }
  try {
    libc.chmodOrThrow(socketPath, 0x180);
    final bound = libc.lstat(socketPath);
    if (bound == null ||
        !bound.isSocket ||
        bound.uid != libc.euid ||
        bound.permissions != 0x180) {
      throw const BridgeException('endpoint socket is not private');
    }
    return PosixBridgeListener._(server, socketPath, bound.ino);
  } catch (_) {
    try {
      await server.close();
    } catch (_) {}
    try {
      libc.unlinkIfPresent(socketPath);
    } catch (_) {}
    rethrow;
  }
}

Future<bool> _socketAnswers(String socketPath) async {
  try {
    final socket = await RawSocket.connect(
      InternetAddress(socketPath, type: InternetAddressType.unix),
      0,
      timeout: const Duration(milliseconds: 500),
    ).timeout(const Duration(milliseconds: 500));
    try {
      await socket.close().timeout(const Duration(milliseconds: 200));
    } catch (_) {}
    return true;
  } on SocketException catch (error) {
    final code = error.osError?.errorCode;
    // Only a definite "no socket here" or "connection refused" is stale.
    if (code == 2 || code == 111 || code == 61) return false;
    return true;
  } on TimeoutException {
    // Somebody is there but slow: never remove.
    return true;
  }
}

Future<BridgeConnection?> connectPosix(String folder, String socketPath) async {
  checkSocketPathLength(socketPath);
  final libc = PosixLibc.instance;
  final folderInfo = libc.lstat(folder);
  if (folderInfo == null) return null;
  _validatePrivateFolder(folder, folderInfo);
  final socketInfo = libc.lstat(socketPath);
  if (socketInfo == null) return null;
  if (socketInfo.isLink) {
    throw BridgeException('endpoint socket path is a link: $socketPath');
  }
  if (!socketInfo.isSocket) {
    throw BridgeException(
      'endpoint path exists and is not a socket: $socketPath',
    );
  }
  if (socketInfo.uid != libc.euid) {
    throw BridgeException('endpoint socket belongs to another user');
  }
  if (socketInfo.permissions != 0x180) {
    // The app may be between bind and chmod; nobody is listening yet.
    return null;
  }
  RawSocket socket;
  try {
    socket = await RawSocket.connect(
      InternetAddress(socketPath, type: InternetAddressType.unix),
      0,
      timeout: const Duration(seconds: 2),
    ).timeout(const Duration(seconds: 2));
  } on SocketException catch (error) {
    final code = error.osError?.errorCode;
    // ENOENT and ECONNREFUSED mean a stale socket: nobody listens.
    if (code == 2 || code == 111 || code == 61) return null;
    throw BridgeException('cannot connect to endpoint: ${error.message}');
  } on TimeoutException {
    throw const BridgeException('connecting to the endpoint timed out');
  }
  try {
    if (PosixPeer.uidOf(socket) != libc.euid) {
      throw const BridgeException('endpoint belongs to another user');
    }
  } catch (_) {
    try {
      await socket.close();
    } catch (_) {}
    rethrow;
  }
  return PosixBridgeConnection.connected(socket);
}

class PosixBridgeListener implements BridgeListener {
  PosixBridgeListener._(this._server, this._socketPath, this._socketIno) {
    _subscription = _server.listen(
      _onSocket,
      onError: (_) {},
      onDone: () {},
      cancelOnError: false,
    );
  }

  final RawServerSocket _server;
  final String _socketPath;
  final int _socketIno;
  final StreamController<BridgeConnection> _connections =
      StreamController<BridgeConnection>();
  final Set<PosixBridgeConnection> _active = <PosixBridgeConnection>{};
  StreamSubscription<RawSocket>? _subscription;
  bool _closed = false;
  Future<void>? _closeFuture;

  void _onSocket(RawSocket raw) {
    if (_closed) {
      unawaited(raw.close().then((_) {}, onError: (_) {}));
      return;
    }
    int peer;
    try {
      peer = PosixPeer.uidOf(raw);
    } catch (_) {
      unawaited(raw.close().then((_) {}, onError: (_) {}));
      return;
    }
    if (peer != PosixLibc.instance.euid) {
      unawaited(raw.close().then((_) {}, onError: (_) {}));
      return;
    }
    late final PosixBridgeConnection connection;
    connection = PosixBridgeConnection.accepted(raw, () {
      _active.remove(connection);
    });
    _active.add(connection);
    if (!_connections.isClosed) _connections.add(connection);
  }

  @override
  Stream<BridgeConnection> get connections => _connections.stream;

  @override
  Future<void> close() => _closeFuture ??= _close();

  Future<void> _close() async {
    if (_closed) return;
    _closed = true;
    final sub = _subscription;
    _subscription = null;
    await sub?.cancel();
    try {
      await _server.close();
    } catch (_) {}
    final active = List<PosixBridgeConnection>.of(_active);
    await Future.wait(
      active.map((connection) async {
        try {
          await connection.close().timeout(const Duration(seconds: 2));
        } catch (_) {}
      }),
    );
    try {
      final info = PosixLibc.instance.lstat(_socketPath);
      if (info != null &&
          info.isSocket &&
          info.ino == _socketIno &&
          info.uid == PosixLibc.instance.euid) {
        PosixLibc.instance.unlinkIfPresent(_socketPath);
      }
    } catch (_) {}
    if (!_connections.isClosed) unawaited(_connections.close());
  }
}

class _PosixWrite {
  _PosixWrite(this.bytes);

  final Uint8List bytes;
  int offset = 0;
  final Completer<void> completer = Completer<void>();
}

class PosixBridgeConnection implements BridgeConnection {
  PosixBridgeConnection.accepted(RawSocket socket, [this._onClosed])
    : _socket = socket,
      _isServer = true,
      _incomingLimit = BridgeLimits.maxClientFrameBytes,
      _outgoingLimit = BridgeLimits.maxAppFrameBytes {
    _start();
  }

  PosixBridgeConnection.connected(RawSocket socket)
    : _socket = socket,
      _isServer = false,
      _incomingLimit = BridgeLimits.maxAppFrameBytes,
      _outgoingLimit = BridgeLimits.maxClientFrameBytes,
      _onClosed = null {
    _start();
  }

  final RawSocket _socket;
  final bool _isServer;
  final int _incomingLimit;
  final int _outgoingLimit;
  final void Function()? _onClosed;
  bool _readPaused = false;
  late final StreamController<Map<String, Object?>> _frames =
      StreamController<Map<String, Object?>>(
        onPause: () {
          _readPaused = true;
          try {
            _socket.readEventsEnabled = false;
          } catch (_) {}
        },
        onResume: () {
          _readPaused = false;
          try {
            _socket.readEventsEnabled = true;
          } catch (_) {}
          _drainRead();
        },
      );
  late final BridgeLineDecoder _decoder = BridgeLineDecoder(
    maxBytes: _incomingLimit,
  );
  final ClientSessionValidator _incomingClientValidator =
      ClientSessionValidator();
  final ClientSessionValidator _outgoingClientValidator =
      ClientSessionValidator();
  final List<_PosixWrite> _queue = <_PosixWrite>[];
  _PosixWrite? _current;
  StreamSubscription<RawSocketEvent>? _subscription;
  Completer<void>? _idle;
  bool _writeEventsArmed = false;
  bool _closed = false;
  bool _closing = false;
  bool _teardownWhenIdle = false;
  Future<void>? _closeFuture;

  void _start() {
    try {
      _socket.writeEventsEnabled = false;
    } catch (_) {}
    _subscription = _socket.listen(
      _onEvent,
      onError: (_) => unawaited(_teardown()),
      onDone: () => unawaited(_teardown()),
    );
  }

  void _onEvent(RawSocketEvent event) {
    if (_closed) return;
    if (event == RawSocketEvent.read) {
      _drainRead();
    } else if (event == RawSocketEvent.write) {
      _writeEventsArmed = false;
      _pumpWrites();
    } else if (event == RawSocketEvent.readClosed) {
      _onReadClosed();
    } else if (event == RawSocketEvent.closed) {
      unawaited(_teardown());
    }
  }

  void _drainRead() {
    while (!_closed && !_closing && !_readPaused) {
      if (_socket.available() <= 0) break;
      Uint8List? chunk;
      try {
        chunk = _socket.read();
      } catch (_) {
        unawaited(_teardown());
        return;
      }
      if (chunk == null) break;
      if (chunk.isEmpty) break;
      _feed(chunk);
    }
  }

  void _feed(List<int> chunk) {
    final List<Uint8List> lines;
    try {
      lines = _decoder.add(chunk);
    } on BridgeFrameException catch (error) {
      _failInbound(error);
      return;
    }
    for (final line in lines) {
      Map<String, Object?>? map;
      try {
        map = decodeFrameLine(line);
        if (_isServer) {
          _incomingClientValidator.accept(map);
        } else {
          AppFrame.parse(map);
        }
      } on BridgeFrameException catch (error) {
        _failInbound(error, id: frameIdOf(map));
        return;
      }
      _frames.add(map);
    }
  }

  void _onReadClosed() {
    if (_closed) return;
    if (_decoder.hasPartialFrame) {
      _failInbound(
        const BridgeFrameException('frame is incomplete at end of stream'),
      );
      return;
    }
    _closing = true;
    if (_current == null && _queue.isEmpty) {
      unawaited(_teardown());
    } else {
      _teardownWhenIdle = true;
    }
  }

  void _failInbound(BridgeFrameException error, {String? id}) {
    if (_closing || _closed) return;
    _closing = true;
    if (_isServer) {
      Uint8List bytes;
      try {
        bytes = encodeFrameLine(
          BridgeErrorFrame(
            id: id,
            code: error.code,
            message: error.message,
          ).toJson(),
          maxBytes: _outgoingLimit,
        );
      } catch (_) {
        unawaited(_teardown());
        return;
      }
      final op = _PosixWrite(bytes);
      _queue.add(op);
      _pumpWrites();
      unawaited(_finishAfterFlush(op.completer.future));
    } else {
      unawaited(_teardown());
    }
  }

  Future<void> _finishAfterFlush(Future<void> flushed) async {
    try {
      await flushed.timeout(const Duration(seconds: 2));
    } catch (_) {}
    await _teardown();
  }

  @override
  Stream<Map<String, Object?>> get frames => _frames.stream;

  @override
  Future<void> send(Map<String, Object?> frame) {
    if (_closing || _closed) {
      return Future<void>.error(StateError('bridge connection is closed'));
    }
    try {
      if (_isServer) {
        AppFrame.parse(frame);
      } else {
        final parsed = ClientFrame.parse(frame);
        _outgoingClientValidator.check(parsed);
      }
      final bytes = encodeFrameLine(frame, maxBytes: _outgoingLimit);
      final op = _PosixWrite(bytes);
      _queue.add(op);
      _pumpWrites();
      return op.completer.future;
    } on BridgeFrameException catch (error, stack) {
      return Future<void>.error(error, stack);
    }
  }

  void _armWriteEvent() {
    if (_writeEventsArmed || _closed) return;
    try {
      _socket.writeEventsEnabled = true;
      _writeEventsArmed = true;
    } catch (_) {}
  }

  void _pumpWrites() {
    if (_closed) return;
    while (_current != null || _queue.isNotEmpty) {
      _current ??= _queue.removeAt(0);
      final op = _current!;
      int written;
      try {
        written = _socket.write(op.bytes, op.offset);
      } catch (error, stack) {
        _current = null;
        if (!op.completer.isCompleted) {
          op.completer.completeError(error, stack);
        }
        unawaited(_teardown());
        return;
      }
      if (written <= 0) {
        _armWriteEvent();
        return;
      }
      op.offset += written;
      if (op.offset >= op.bytes.length) {
        _current = null;
        if (!op.completer.isCompleted) op.completer.complete();
      } else {
        _armWriteEvent();
        return;
      }
    }
    if (_writeEventsArmed) {
      _writeEventsArmed = false;
      try {
        _socket.writeEventsEnabled = false;
      } catch (_) {}
    }
    final idle = _idle;
    if (idle != null && !idle.isCompleted) idle.complete();
    if (_teardownWhenIdle) {
      unawaited(_teardown());
    }
  }

  @override
  Future<void> close() => _closeFuture ??= _doClose();

  Future<void> _doClose() async {
    if (_closed) return;
    _closing = true;
    if (_current != null || _queue.isNotEmpty) {
      final idle = Completer<void>();
      _idle = idle;
      try {
        await idle.future.timeout(const Duration(seconds: 5));
      } catch (_) {}
      if (identical(_idle, idle)) _idle = null;
    }
    await _teardown();
  }

  Future<void> _teardown() async {
    if (_closed) return;
    _closed = true;
    _closing = true;
    final sub = _subscription;
    _subscription = null;
    if (sub != null) {
      unawaited(sub.cancel());
    }
    final pending = <_PosixWrite>[];
    final current = _current;
    _current = null;
    if (current != null) pending.add(current);
    pending.addAll(_queue);
    _queue.clear();
    for (final op in pending) {
      if (!op.completer.isCompleted) {
        op.completer.completeError(StateError('bridge connection is closed'));
      }
    }
    final idle = _idle;
    if (idle != null && !idle.isCompleted) idle.complete();
    _onClosed?.call();
    try {
      await _socket.close().timeout(const Duration(seconds: 2));
    } catch (_) {}
    if (!_frames.isClosed) unawaited(_frames.close());
  }
}

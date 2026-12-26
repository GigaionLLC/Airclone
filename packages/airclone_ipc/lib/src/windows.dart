import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'bridge.dart';
import 'frames.dart';
import 'framing.dart';
import 'win32.dart';

const int _pipeAccessDuplex = 0x00000003;
const int _fileFlagFirstPipeInstance = 0x00080000;
const int _fileFlagOverlapped = 0x40000000;
const int _pipeRejectRemoteClients = 0x00000008;
const int _pipeUnlimitedInstances = 255;
const int _genericRead = 0x80000000;
const int _genericWrite = 0x40000000;
const int _openExisting = 3;
const int _openAlways = 4;
const int _fileAttributeNormal = 0x80;
const int _securitySqosPresent = 0x00100000;
const int _securityIdentification = 0x00010000;
const int _invalidHandle = -1;
const int _errorFileNotFound = 2;
const int _errorAccessDenied = 5;
const int _errorSharingViolation = 32;
const int _errorBrokenPipe = 109;
const int _errorNoData = 232;
const int _errorPipeBusy = 231;
const int _errorPipeNotConnected = 233;
const int _errorIoPending = 997;
const int _errorPipeConnected = 535;
const int _errorOperationAborted = 995;
const int _waitObject0 = 0;
const int _waitFailed = 0xFFFFFFFF;
const int _targetSlots = 4;
const String _lockFileName = 'bridge.lock';

bool _isPipeClosedError(int error) =>
    error == _errorBrokenPipe ||
    error == _errorNoData ||
    error == _errorPipeNotConnected;

/// Cancels one pending overlapped request and waits up to about one second
/// for the kernel to finish with its OVERLAPPED/buffer/event. Returns true
/// only when Windows confirmed the request ended.
bool _cancelAndWaitOverlapped(
  int handle,
  int event,
  Pointer<WinOverlapped> overlapped,
) {
  final w = Win32.instance;
  try {
    w.cancelIoEx(handle, overlapped);
  } catch (_) {}
  final wait = w.waitForSingleObject(event, 1000);
  if (wait != _waitObject0) return false;
  final count = calloc<Uint32>();
  try {
    w.getOverlappedResult(handle, overlapped, count, 0);
  } catch (_) {
  } finally {
    calloc.free(count);
  }
  return true;
}

void _resetOverlapped(Pointer<WinOverlapped> ov, int event) {
  final ref = ov.ref;
  ref.internalLow = 0;
  ref.internalHigh = 0;
  ref.offset = 0;
  ref.offsetHigh = 0;
  ref.hEvent = event;
}

String _newPipeName() {
  final random = Random.secure();
  final buffer = StringBuffer();
  for (var i = 0; i < 12; i++) {
    buffer.write(random.nextInt(16).toRadixString(16));
  }
  return '\\\\.\\pipe\\airclone-$buffer';
}

void _ensureWindowsFolder(String folder) {
  final type = FileSystemEntity.typeSync(folder, followLinks: false);
  if (type == FileSystemEntityType.link) {
    throw BridgeException('endpoint folder is a link: $folder');
  }
  if (type == FileSystemEntityType.directory) return;
  if (type != FileSystemEntityType.notFound) {
    throw BridgeException('endpoint folder is not a directory: $folder');
  }
  try {
    Directory(folder).createSync(recursive: true);
  } catch (error) {
    throw BridgeException('cannot create endpoint folder: $error');
  }
  final created = FileSystemEntity.typeSync(folder, followLinks: false);
  if (created == FileSystemEntityType.link) {
    try {
      Directory(folder).deleteSync();
    } catch (_) {}
    throw BridgeException('endpoint folder is a link: $folder');
  }
  if (created != FileSystemEntityType.directory) {
    throw BridgeException('endpoint folder is not a directory: $folder');
  }
}

({int handle, int error}) _createPipeInstance(
  UserSecurityDescriptor sd,
  String pipeName, {
  required bool first,
}) {
  final w = Win32.instance;
  final namePtr = pipeName.toNativeUtf16();
  try {
    final handle = w.createNamedPipeW(
      namePtr,
      _pipeAccessDuplex |
          _fileFlagOverlapped |
          (first ? _fileFlagFirstPipeInstance : 0),
      _pipeRejectRemoteClients,
      _pipeUnlimitedInstances,
      65536,
      65536,
      0,
      sd.attributes,
    );
    if (handle == _invalidHandle) {
      return (handle: _invalidHandle, error: w.lastError());
    }
    return (handle: handle, error: 0);
  } finally {
    malloc.free(namePtr);
  }
}

class _PipeSlot {
  _PipeSlot(
    this.handle,
    this.event,
    this.overlapped, {
    required this.ready,
    required this.pending,
  });

  int handle;
  int event;
  Pointer<WinOverlapped>? overlapped;
  bool ready;
  bool pending;

  int takeHandle() {
    final result = handle;
    handle = 0;
    pending = false;
    _freeAux();
    return result;
  }

  void dispose() {
    final w = Win32.instance;
    final ov = overlapped;
    if (pending && handle != 0 && handle != _invalidHandle && ov != null) {
      if (event == 0 || !_cancelAndWaitOverlapped(handle, event, ov)) {
        // Windows may still write into OVERLAPPED/event and still owns the
        // handle: leak them on purpose instead of freeing live memory.
        handle = 0;
        event = 0;
        overlapped = null;
        pending = false;
        return;
      }
    }
    if (handle != 0 && handle != _invalidHandle) {
      w.closeHandle(handle);
    }
    handle = 0;
    pending = false;
    _freeAux();
  }

  void _freeAux() {
    final w = Win32.instance;
    if (event != 0) {
      w.closeHandle(event);
      event = 0;
    }
    final ov = overlapped;
    if (ov != null) {
      overlapped = null;
      calloc.free(ov);
    }
    pending = false;
  }
}

_PipeSlot _newSlotUser(
  UserSecurityDescriptor sd,
  String pipeName, {
  int? existingHandle,
}) {
  final w = Win32.instance;
  for (var attempt = 0; attempt < 4; attempt++) {
    int handle;
    if (existingHandle != null && attempt == 0) {
      handle = existingHandle;
    } else {
      final created = _createPipeInstance(sd, pipeName, first: false);
      if (created.handle == _invalidHandle) {
        throw BridgeException(
          'cannot create named pipe instance: error ${created.error}',
        );
      }
      handle = created.handle;
    }
    final event = w.createEventW(nullptr, 1, 0, nullptr);
    if (event == 0) {
      w.closeHandle(handle);
      throw BridgeException('cannot create pipe event: error ${w.lastError()}');
    }
    final overlapped = calloc<WinOverlapped>();
    _resetOverlapped(overlapped, event);
    final ok = w.connectNamedPipe(handle, overlapped);
    if (ok != 0) {
      return _PipeSlot(handle, event, overlapped, ready: true, pending: false);
    }
    final error = w.lastError();
    if (error == _errorIoPending) {
      return _PipeSlot(handle, event, overlapped, ready: false, pending: true);
    }
    if (error == _errorPipeConnected) {
      return _PipeSlot(handle, event, overlapped, ready: true, pending: false);
    }
    w.closeHandle(handle);
    w.closeHandle(event);
    calloc.free(overlapped);
    if (error == _errorNoData && attempt < 3) continue;
    throw BridgeException('ConnectNamedPipe failed: error $error');
  }
  throw const BridgeException('ConnectNamedPipe failed');
}

Future<BridgeListener> listenWindows(String folder, String pipeFile) async {
  _ensureWindowsFolder(folder);
  final w = Win32.instance;
  final sd = UserSecurityDescriptor.forCurrentUser();
  var lockHandle = _invalidHandle;
  final slots = <_PipeSlot>[];
  var ownershipTransferred = false;
  try {
    final lockPath = '$folder\\$_lockFileName';
    final lockPtr = lockPath.toNativeUtf16();
    try {
      lockHandle = w.createFileW(
        lockPtr,
        _genericRead | _genericWrite,
        0,
        sd.attributes,
        _openAlways,
        _fileAttributeNormal,
        0,
      );
    } finally {
      malloc.free(lockPtr);
    }
    if (lockHandle == _invalidHandle) {
      final error = w.lastError();
      if (error == _errorSharingViolation) {
        throw const BridgeInUseException();
      }
      throw BridgeException('cannot lock the endpoint folder: error $error');
    }
    int? firstHandle;
    var firstError = 0;
    String? pipeName;
    for (var attempt = 0; attempt < 5; attempt++) {
      pipeName = _newPipeName();
      final created = _createPipeInstance(sd, pipeName, first: true);
      if (created.handle != _invalidHandle) {
        firstHandle = created.handle;
        break;
      }
      firstError = created.error;
      if (created.error != _errorAccessDenied) break;
    }
    if (firstHandle == null || pipeName == null) {
      throw BridgeException('cannot create the named pipe: error $firstError');
    }
    slots.add(_newSlotUser(sd, pipeName, existingHandle: firstHandle));
    while (slots.length < _targetSlots) {
      slots.add(_newSlotUser(sd, pipeName));
    }
    writeOwnerOnlyFile(sd, pipeFile, pipeName);
    final listener = _WindowsBridgeListener._(
      pipeName,
      pipeFile,
      sd,
      lockHandle,
      slots,
    );
    ownershipTransferred = true;
    return listener;
  } finally {
    if (!ownershipTransferred) {
      for (final slot in slots) {
        slot.dispose();
      }
      if (lockHandle != _invalidHandle && lockHandle != 0) {
        w.closeHandle(lockHandle);
      }
      sd.dispose();
    }
  }
}

class _WindowsBridgeListener implements BridgeListener {
  _WindowsBridgeListener._(
    this._pipeName,
    this._pipeFile,
    this._sd,
    this._lockHandle,
    this._slots,
  ) {
    _pollLoop = _runPoll();
  }

  final String _pipeName;
  final String _pipeFile;
  final UserSecurityDescriptor _sd;
  int _lockHandle;
  final List<_PipeSlot> _slots;
  final StreamController<BridgeConnection> _connections =
      StreamController<BridgeConnection>();
  final Set<_WindowsBridgeConnection> _active = <_WindowsBridgeConnection>{};
  Future<void> _pollLoop = Future<void>.value();
  bool _closed = false;
  Future<void>? _closeFuture;

  @override
  Stream<BridgeConnection> get connections => _connections.stream;

  Future<void> _runPoll() async {
    var idleMs = 1;
    while (!_closed) {
      var activity = false;
      try {
        activity = _pollOnce();
      } catch (_) {
        // Poll errors are handled per operation; keep the listener alive.
      }
      if (_closed) break;
      if (activity) {
        idleMs = 1;
      } else if (idleMs < 250) {
        idleMs = idleMs * 2 > 250 ? 250 : idleMs * 2;
      }
      await Future<void>.delayed(Duration(milliseconds: idleMs));
    }
  }

  bool _pollOnce() {
    final w = Win32.instance;
    var activity = false;
    if (!_closed && _slots.length < _targetSlots) {
      try {
        _slots.add(_newSlotUser(_sd, _pipeName));
        activity = true;
      } catch (_) {
        // Try to refill on a later tick.
      }
    }
    for (var i = _slots.length - 1; i >= 0; i--) {
      final slot = _slots[i];
      if (!slot.ready && !slot.pending) continue;
      var accepted = false;
      var failed = false;
      if (slot.ready) {
        accepted = true;
      } else {
        final wait = w.waitForSingleObject(slot.event, 0);
        if (wait == _waitObject0) {
          final ov = slot.overlapped;
          if (ov == null) {
            failed = true;
          } else {
            final result = calloc<Uint32>();
            try {
              final ok = w.getOverlappedResult(slot.handle, ov, result, 0);
              if (ok != 0) {
                accepted = true;
              } else {
                final error = w.lastError();
                if (error == _errorPipeConnected) {
                  accepted = true;
                } else {
                  failed = true;
                }
              }
            } finally {
              calloc.free(result);
            }
          }
        } else if (wait == _waitFailed) {
          failed = true;
        }
      }
      if (accepted) {
        activity = true;
        _slots.removeAt(i);
        final handle = slot.takeHandle();
        late final _WindowsBridgeConnection connection;
        connection = _WindowsBridgeConnection.accepted(
          handle,
          onClosed: () {
            _active.remove(connection);
          },
        );
        _active.add(connection);
        if (!_connections.isClosed) _connections.add(connection);
      } else if (failed) {
        activity = true;
        _slots.removeAt(i);
        slot.dispose();
      }
    }
    return activity;
  }

  @override
  Future<void> close() => _closeFuture ??= _close();

  Future<void> _close() async {
    if (_closed) return;
    _closed = true;
    try {
      await _pollLoop.timeout(const Duration(seconds: 1));
    } catch (_) {}
    final w = Win32.instance;
    for (final slot in _slots) {
      slot.dispose();
    }
    _slots.clear();
    try {
      final file = File(_pipeFile);
      if (file.existsSync() && file.readAsStringSync().trim() == _pipeName) {
        file.deleteSync();
      }
    } catch (_) {}
    final active = List<_WindowsBridgeConnection>.of(_active);
    await Future.wait(
      active.map((connection) async {
        try {
          await connection.close().timeout(const Duration(seconds: 2));
        } catch (_) {}
      }),
    );
    if (_lockHandle != _invalidHandle && _lockHandle != 0) {
      w.closeHandle(_lockHandle);
      _lockHandle = 0;
    }
    _sd.dispose();
    if (!_connections.isClosed) unawaited(_connections.close());
  }
}

Future<BridgeConnection?> connectWindows(String folder, String pipeFile) async {
  final folderType = FileSystemEntity.typeSync(folder, followLinks: false);
  if (folderType == FileSystemEntityType.notFound) return null;
  if (folderType == FileSystemEntityType.link) {
    throw BridgeException('endpoint folder is a link: $folder');
  }
  if (folderType != FileSystemEntityType.directory) {
    throw BridgeException('endpoint folder is not a directory: $folder');
  }
  final fileType = FileSystemEntity.typeSync(pipeFile, followLinks: false);
  if (fileType == FileSystemEntityType.notFound) return null;
  if (fileType == FileSystemEntityType.link) {
    throw BridgeException('endpoint pipe file is a link: $pipeFile');
  }
  if (fileType != FileSystemEntityType.file) {
    throw BridgeException('endpoint pipe path is not a file: $pipeFile');
  }
  final String pipeName;
  try {
    pipeName = File(pipeFile).readAsStringSync().trim();
  } catch (error) {
    throw BridgeException('cannot read endpoint pipe file: $error');
  }
  if (pipeName.isEmpty || !pipeName.startsWith('\\\\.\\pipe\\')) {
    throw const BridgeException('endpoint pipe file does not name a pipe');
  }
  final w = Win32.instance;
  final deadline = DateTime.now().add(const Duration(seconds: 3));
  var handle = _invalidHandle;
  var error = 0;
  while (true) {
    final namePtr = pipeName.toNativeUtf16();
    try {
      handle = w.createFileW(
        namePtr,
        _genericRead | _genericWrite,
        0,
        nullptr,
        _openExisting,
        _fileFlagOverlapped | _securitySqosPresent | _securityIdentification,
        0,
      );
    } finally {
      malloc.free(namePtr);
    }
    if (handle != _invalidHandle) break;
    error = w.lastError();
    if (error == _errorPipeBusy && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      continue;
    }
    break;
  }
  if (handle == _invalidHandle) {
    if (error == _errorFileNotFound || error == _errorPipeNotConnected) {
      return null;
    }
    if (error == _errorPipeBusy) {
      throw const BridgeException('the Airclone bridge is busy');
    }
    if (error == _errorAccessDenied) {
      throw const BridgeException(
        'the Airclone endpoint belongs to another user or is denied',
      );
    }
    throw BridgeException('cannot open the bridge pipe: error $error');
  }
  // After a crash the file still names the old pipe, and by then another user can
  // have made one with that name.
  try {
    if (pipeOwnerSid(handle) != UserSecurityDescriptor.currentUserSid()) {
      throw const BridgeException('the endpoint belongs to another user');
    }
  } catch (_) {
    w.closeHandle(handle);
    rethrow;
  }
  return _WindowsBridgeConnection.connected(handle);
}

class _WindowsWrite {
  _WindowsWrite(this.bytes);

  final Uint8List bytes;
  int offset = 0;
  final Completer<void> completer = Completer<void>();
}

class _WindowsBridgeConnection implements BridgeConnection {
  _WindowsBridgeConnection._(
    this._handle,
    this._onClosed, {
    required bool isServer,
  }) : _isServer = isServer,
       _incomingLimit = isServer
           ? BridgeLimits.maxClientFrameBytes
           : BridgeLimits.maxAppFrameBytes,
       _outgoingLimit = isServer
           ? BridgeLimits.maxAppFrameBytes
           : BridgeLimits.maxClientFrameBytes {
    final w = Win32.instance;
    _readEvent = w.createEventW(nullptr, 1, 0, nullptr);
    _writeEvent = w.createEventW(nullptr, 1, 0, nullptr);
    if (_readEvent == 0 || _writeEvent == 0) {
      final error = w.lastError();
      _freeNative();
      throw BridgeException('cannot create bridge pipe events: error $error');
    }
    _readOv = calloc<WinOverlapped>();
    _writeOv = calloc<WinOverlapped>();
    _readBuffer = calloc<Uint8>(_readBufferSize);
    _bytesRead = calloc<Uint32>();
    _writeResult = calloc<Uint32>();
    unawaited(_runPoll());
    _startRead();
  }

  factory _WindowsBridgeConnection.accepted(
    int handle, {
    void Function()? onClosed,
  }) => _WindowsBridgeConnection._(handle, onClosed, isServer: true);

  factory _WindowsBridgeConnection.connected(int handle) =>
      _WindowsBridgeConnection._(handle, null, isServer: false);

  static const int _readBufferSize = 65536;

  final int _handle;
  final bool _isServer;
  final int _incomingLimit;
  final int _outgoingLimit;
  final void Function()? _onClosed;
  bool _readPaused = false;
  late final StreamController<Map<String, Object?>> _frames =
      StreamController<Map<String, Object?>>(
        onPause: () => _readPaused = true,
        onResume: () {
          _readPaused = false;
          _startRead();
        },
      );
  late final BridgeLineDecoder _decoder = BridgeLineDecoder(
    maxBytes: _incomingLimit,
  );
  final ClientSessionValidator _incomingClientValidator =
      ClientSessionValidator();
  final ClientSessionValidator _outgoingClientValidator =
      ClientSessionValidator();
  int _readEvent = 0;
  int _writeEvent = 0;
  Pointer<WinOverlapped>? _readOv;
  Pointer<WinOverlapped>? _writeOv;
  Pointer<Uint8>? _readBuffer;
  Pointer<Uint32>? _bytesRead;
  Pointer<Uint32>? _writeResult;
  final List<_WindowsWrite> _queue = <_WindowsWrite>[];
  _WindowsWrite? _current;
  Pointer<Uint8>? _pendingWriteBuffer;
  _WindowsWrite? _pendingWriteOp;
  bool _readPending = false;
  bool _writePending = false;
  bool _writeCancelIssued = false;
  bool _readCancelIssued = false;
  bool _closing = false;
  bool _abortWrites = false;
  bool _finalized = false;
  DateTime? _closeDeadline;
  DateTime _lastIo = DateTime.now();
  Future<void>? _closeFuture;
  final Completer<void> _done = Completer<void>();

  @override
  Stream<Map<String, Object?>> get frames => _frames.stream;

  Future<void> _runPoll() async {
    var delayMs = 20;
    while (!_finalized) {
      var activity = false;
      try {
        activity = _pollOnce();
      } catch (_) {
        _requestClose(graceful: false);
      }
      if (_finalized) break;
      final deadline = _closeDeadline;
      if (_closing && deadline != null && DateTime.now().isAfter(deadline)) {
        _finalize();
        break;
      }
      final writeBusy = _writePending || _current != null || _queue.isNotEmpty;
      final recent =
          DateTime.now().difference(_lastIo) < const Duration(seconds: 2);
      if (activity || writeBusy || recent || _closing) {
        delayMs = 20;
      } else if (delayMs < 100) {
        delayMs = delayMs * 2 > 100 ? 100 : delayMs * 2;
      }
      await Future<void>.delayed(Duration(milliseconds: delayMs));
    }
  }

  bool _pollOnce() {
    final w = Win32.instance;
    var activity = false;
    if (_writePending) {
      if (w.waitForSingleObject(_writeEvent, 0) == _waitObject0) {
        _writePending = false;
        activity = true;
        final ov = _writeOv!;
        final resultPtr = _writeResult!;
        final ok = w.getOverlappedResult(_handle, ov, resultPtr, 0);
        final error = ok == 0 ? w.lastError() : 0;
        final buffer = _pendingWriteBuffer;
        final op = _pendingWriteOp;
        _pendingWriteBuffer = null;
        _pendingWriteOp = null;
        if (buffer != null) calloc.free(buffer);
        if (ok != 0) {
          final written = resultPtr.value;
          if (op != null) {
            if (written <= 0) {
              if (identical(_current, op)) _current = null;
              if (!op.completer.isCompleted) {
                op.completer.completeError(
                  StateError('bridge write made no progress'),
                );
              }
              _requestClose(graceful: false);
            } else {
              op.offset += written;
              if (op.offset >= op.bytes.length) {
                if (identical(_current, op)) _current = null;
                if (!op.completer.isCompleted) op.completer.complete();
              }
            }
          }
          if (!_abortWrites && !_finalized) _pumpWrites();
        } else {
          if (op != null && !op.completer.isCompleted) {
            op.completer.completeError(
              StateError('bridge write failed (error $error)'),
            );
          }
          if (op != null && identical(_current, op)) _current = null;
          if (error != _errorOperationAborted) {
            _abortWrites = true;
            if (!_closing) {
              _closing = true;
              _closeDeadline ??= DateTime.now().add(const Duration(seconds: 2));
            }
          }
        }
      }
    }
    if (_readPending) {
      if (w.waitForSingleObject(_readEvent, 0) == _waitObject0) {
        _readPending = false;
        activity = true;
        final ov = _readOv!;
        final resultPtr = _bytesRead!;
        final ok = w.getOverlappedResult(_handle, ov, resultPtr, 0);
        if (ok != 0) {
          _handleReadCompleted(resultPtr.value);
        } else {
          final error = w.lastError();
          if (error == _errorOperationAborted) {
            if (_closing) {
              _maybeAdvanceClose();
            } else {
              _requestClose(graceful: false);
            }
          } else if (_isPipeClosedError(error)) {
            _onPipeClosed();
          } else {
            _requestClose(graceful: false);
          }
        }
      }
    }
    if (_closing) _maybeAdvanceClose();
    return activity;
  }

  void _startRead() {
    if (_finalized || _closing || _readPending || _readPaused) return;
    final w = Win32.instance;
    w.resetEvent(_readEvent);
    final ov = _readOv!;
    _resetOverlapped(ov, _readEvent);
    final ok = w.readFile(
      _handle,
      _readBuffer!,
      _readBufferSize,
      _bytesRead!,
      ov,
    );
    if (ok != 0) {
      _handleReadCompleted(_bytesRead!.value);
      return;
    }
    final error = w.lastError();
    if (error == _errorIoPending) {
      _readPending = true;
      return;
    }
    if (_isPipeClosedError(error)) {
      _onPipeClosed();
    } else {
      _requestClose(graceful: false);
    }
  }

  void _handleReadCompleted(int count) {
    if (_finalized) return;
    if (count == 0) {
      _onPipeClosed();
      return;
    }
    _lastIo = DateTime.now();
    final chunk = Uint8List.fromList(_readBuffer!.asTypedList(count));
    _feed(chunk);
    if (!_finalized && !_closing) _startRead();
  }

  void _onPipeClosed() {
    _readPending = false;
    if (_finalized) return;
    if (!_closing) {
      _closing = true;
      _abortWrites = true;
      _closeDeadline ??= DateTime.now().add(const Duration(seconds: 2));
    }
    _maybeAdvanceClose();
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
      if (_closing || _finalized) return;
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
      if (!_frames.isClosed) _frames.add(map);
    }
  }

  void _failInbound(BridgeFrameException error, {String? id}) {
    if (_closing || _finalized) return;
    _closing = true;
    _closeDeadline ??= DateTime.now().add(const Duration(seconds: 5));
    if (_isServer) {
      try {
        final bytes = encodeFrameLine(
          BridgeErrorFrame(
            id: id,
            code: error.code,
            message: error.message,
          ).toJson(),
          maxBytes: _outgoingLimit,
        );
        _queue.add(_WindowsWrite(bytes));
        _pumpWrites();
      } catch (_) {
        _abortWrites = true;
      }
    } else {
      _abortWrites = true;
    }
    _maybeAdvanceClose();
  }

  @override
  Future<void> send(Map<String, Object?> frame) {
    if (_closing || _finalized) {
      return Future<void>.error(StateError('bridge connection is closed'));
    }
    try {
      if (_isServer) {
        AppFrame.parse(frame);
      } else {
        final parsed = ClientFrame.parse(frame);
        _outgoingClientValidator.check(parsed);
      }
      final line = encodeFrameLine(frame, maxBytes: _outgoingLimit);
      final op = _WindowsWrite(line);
      _queue.add(op);
      _lastIo = DateTime.now();
      _pumpWrites();
      return op.completer.future;
    } on BridgeFrameException catch (error, stack) {
      return Future<void>.error(error, stack);
    }
  }

  void _pumpWrites() {
    if (_finalized || _abortWrites) return;
    while (!_writePending) {
      if (_abortWrites) return;
      if (_current == null) {
        if (_queue.isEmpty) break;
        _current = _queue.removeAt(0);
      }
      final op = _current!;
      if (op.offset >= op.bytes.length) {
        _current = null;
        if (!op.completer.isCompleted) op.completer.complete();
        continue;
      }
      final before = op.offset;
      final pending = _issueWriteOnce(op);
      if (pending) break;
      if (_finalized) return;
      if (_current == op && op.offset == before && !op.completer.isCompleted) {
        _current = null;
        op.completer.completeError(StateError('bridge write failed'));
        _requestClose(graceful: false);
        break;
      }
    }
    if (_closing && !_writePending) _maybeAdvanceClose();
  }

  bool _issueWriteOnce(_WindowsWrite op) {
    final w = Win32.instance;
    final remaining = op.bytes.length - op.offset;
    final buffer = calloc<Uint8>(remaining);
    buffer.asTypedList(remaining).setRange(0, remaining, op.bytes, op.offset);
    final ov = _writeOv!;
    w.resetEvent(_writeEvent);
    _resetOverlapped(ov, _writeEvent);
    final ok = w.writeFile(_handle, buffer, remaining, _writeResult!, ov);
    if (ok != 0) {
      final written = _writeResult!.value;
      calloc.free(buffer);
      if (written <= 0) {
        if (identical(_current, op)) _current = null;
        if (!op.completer.isCompleted) {
          op.completer.completeError(
            StateError('bridge write made no progress'),
          );
        }
        _requestClose(graceful: false);
        return false;
      }
      op.offset += written;
      if (op.offset >= op.bytes.length) {
        if (identical(_current, op)) _current = null;
        if (!op.completer.isCompleted) op.completer.complete();
      }
      return false;
    }
    final error = w.lastError();
    if (error == _errorIoPending) {
      _writePending = true;
      _pendingWriteBuffer = buffer;
      _pendingWriteOp = op;
      return true;
    }
    calloc.free(buffer);
    if (identical(_current, op)) _current = null;
    if (!op.completer.isCompleted) {
      op.completer.completeError(
        StateError('bridge write failed (error $error)'),
      );
    }
    _requestClose(graceful: false);
    return false;
  }

  @override
  Future<void> close() {
    _requestClose(graceful: true);
    return _closeFuture ??= _done.future;
  }

  void _requestClose({required bool graceful}) {
    if (_finalized) return;
    if (!_closing) {
      _closing = true;
      _closeDeadline ??= DateTime.now().add(const Duration(seconds: 5));
    }
    if (!graceful) _abortWrites = true;
    _maybeAdvanceClose();
  }

  void _maybeAdvanceClose() {
    if (_finalized || !_closing) return;
    final w = Win32.instance;
    if (_abortWrites) {
      if (_queue.isNotEmpty) {
        final queued = List<_WindowsWrite>.of(_queue);
        _queue.clear();
        for (final op in queued) {
          if (!op.completer.isCompleted) {
            op.completer.completeError(
              StateError('bridge connection is closed'),
            );
          }
        }
      }
      if (_current != null && !_writePending) {
        final op = _current!;
        _current = null;
        if (!op.completer.isCompleted) {
          op.completer.completeError(StateError('bridge connection is closed'));
        }
      }
      if (_writePending) {
        if (!_writeCancelIssued) {
          _writeCancelIssued = true;
          try {
            w.cancelIoEx(_handle, _writeOv!);
          } catch (_) {}
        }
        return;
      }
    } else {
      if (_writePending) return;
      if (_current != null || _queue.isNotEmpty) {
        _pumpWrites();
        return;
      }
    }
    if (_readPending) {
      if (!_readCancelIssued) {
        _readCancelIssued = true;
        try {
          w.cancelIoEx(_handle, _readOv!);
        } catch (_) {}
      }
      return;
    }
    _finalize();
  }

  void _finalize() {
    if (_finalized) return;
    _finalized = true;
    final w = Win32.instance;

    var readEnded = true;
    if (_readPending) {
      final ov = _readOv;
      if (ov == null ||
          _handle == _invalidHandle ||
          _handle == 0 ||
          _readEvent == 0) {
        readEnded = false;
      } else {
        readEnded = _cancelAndWaitOverlapped(_handle, _readEvent, ov);
      }
    }
    var writeEnded = true;
    if (_writePending) {
      final ov = _writeOv;
      if (ov == null ||
          _handle == _invalidHandle ||
          _handle == 0 ||
          _writeEvent == 0) {
        writeEnded = false;
      } else {
        writeEnded = _cancelAndWaitOverlapped(_handle, _writeEvent, ov);
      }
    }
    _readPending = false;
    _writePending = false;
    final pending = <_WindowsWrite>[];
    final current = _current;
    _current = null;
    if (current != null) pending.add(current);
    pending.addAll(_queue);
    _queue.clear();
    _pendingWriteOp = null;
    for (final op in pending) {
      if (!op.completer.isCompleted) {
        op.completer.completeError(StateError('bridge connection is closed'));
      }
    }
    // Close and free only after Windows confirmed every cancelled/pending
    // request ended; otherwise leave the live memory (and handle) allocated
    // on purpose rather than let the kernel write into freed memory.
    if (readEnded && writeEnded) {
      if (_handle != _invalidHandle && _handle != 0) {
        w.closeHandle(_handle);
      }
    }
    if (readEnded) {
      _freeReadNative(w);
    } else {
      _readEvent = 0;
      _readOv = null;
      _readBuffer = null;
      _bytesRead = null;
    }
    if (writeEnded) {
      _freeWriteNative(w);
    } else {
      _writeEvent = 0;
      _writeOv = null;
      _writeResult = null;
      _pendingWriteBuffer = null;
    }
    _onClosed?.call();
    if (!_frames.isClosed) unawaited(_frames.close());
    if (!_done.isCompleted) _done.complete();
  }

  void _freeNative() {
    final w = Win32.instance;
    _freeReadNative(w);
    _freeWriteNative(w);
  }

  void _freeReadNative(Win32 w) {
    if (_readEvent != 0) {
      w.closeHandle(_readEvent);
      _readEvent = 0;
    }
    final readOv = _readOv;
    if (readOv != null) {
      _readOv = null;
      calloc.free(readOv);
    }
    final readBuffer = _readBuffer;
    if (readBuffer != null) {
      _readBuffer = null;
      calloc.free(readBuffer);
    }
    final bytesRead = _bytesRead;
    if (bytesRead != null) {
      _bytesRead = null;
      calloc.free(bytesRead);
    }
  }

  void _freeWriteNative(Win32 w) {
    final buffer = _pendingWriteBuffer;
    if (buffer != null) {
      _pendingWriteBuffer = null;
      calloc.free(buffer);
    }
    if (_writeEvent != 0) {
      w.closeHandle(_writeEvent);
      _writeEvent = 0;
    }
    final writeOv = _writeOv;
    if (writeOv != null) {
      _writeOv = null;
      calloc.free(writeOv);
    }
    final writeResult = _writeResult;
    if (writeResult != null) {
      _writeResult = null;
      calloc.free(writeResult);
    }
  }
}

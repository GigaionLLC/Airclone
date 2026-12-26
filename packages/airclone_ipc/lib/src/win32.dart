import 'dart:convert';
import 'dart:ffi';

import 'package:ffi/ffi.dart';

import 'bridge.dart';

/// `OVERLAPPED` (minwinbase.h). On 64-bit Windows this is 32 bytes; the Dart
/// Struct layout follows the ABI for both 32-bit and 64-bit.
final class WinOverlapped extends Struct {
  @UintPtr()
  external int internalLow;
  @UintPtr()
  external int internalHigh;
  @Uint32()
  external int offset;
  @Uint32()
  external int offsetHigh;
  @IntPtr()
  external int hEvent;
}

/// `SECURITY_ATTRIBUTES` (minwinbase.h).
final class WinSecurityAttributes extends Struct {
  @Uint32()
  external int nLength;
  external Pointer<Void> lpSecurityDescriptor;
  @Int32()
  external int bInheritHandle;
}

/// The Win32 calls the named-pipe endpoint needs, resolved lazily so importing
/// this package on Linux or macOS never loads kernel32/advapi32.
class Win32 {
  Win32._(this._kernel32, this._advapi32, this._ntdll) {
    // Look up and call these once now: the first use of each does work of its
    // own, and that must not happen between a failed call and its error.
    lastError();
    _statusToError(_lastStatus());
  }

  static Win32? _instance;

  static Win32 get instance => _instance ??= Win32._(
    DynamicLibrary.open('kernel32.dll'),
    DynamicLibrary.open('advapi32.dll'),
    DynamicLibrary.open('ntdll.dll'),
  );

  final DynamicLibrary _kernel32;
  final DynamicLibrary _advapi32;
  final DynamicLibrary _ntdll;

  late final int Function(
    Pointer<Utf16>,
    int,
    int,
    int,
    int,
    int,
    int,
    Pointer<WinSecurityAttributes>,
  )
  createNamedPipeW = _kernel32
      .lookupFunction<
        IntPtr Function(
          Pointer<Utf16>,
          Uint32,
          Uint32,
          Uint32,
          Uint32,
          Uint32,
          Uint32,
          Pointer<WinSecurityAttributes>,
        ),
        int Function(
          Pointer<Utf16>,
          int,
          int,
          int,
          int,
          int,
          int,
          Pointer<WinSecurityAttributes>,
        )
      >('CreateNamedPipeW', isLeaf: true);

  late final int Function(int, Pointer<WinOverlapped>) connectNamedPipe =
      _kernel32.lookupFunction<
        Int32 Function(IntPtr, Pointer<WinOverlapped>),
        int Function(int, Pointer<WinOverlapped>)
      >('ConnectNamedPipe', isLeaf: true);

  late final int Function(int) disconnectNamedPipe = _kernel32
      .lookupFunction<Int32 Function(IntPtr), int Function(int)>(
        'DisconnectNamedPipe',
      );

  late final int Function(
    Pointer<Utf16>,
    int,
    int,
    Pointer<WinSecurityAttributes>,
    int,
    int,
    int,
  )
  createFileW = _kernel32
      .lookupFunction<
        IntPtr Function(
          Pointer<Utf16>,
          Uint32,
          Uint32,
          Pointer<WinSecurityAttributes>,
          Uint32,
          Uint32,
          IntPtr,
        ),
        int Function(
          Pointer<Utf16>,
          int,
          int,
          Pointer<WinSecurityAttributes>,
          int,
          int,
          int,
        )
      >('CreateFileW', isLeaf: true);

  late final int Function(
    int,
    Pointer<Uint8>,
    int,
    Pointer<Uint32>,
    Pointer<WinOverlapped>,
  )
  readFile = _kernel32
      .lookupFunction<
        Int32 Function(
          IntPtr,
          Pointer<Uint8>,
          Uint32,
          Pointer<Uint32>,
          Pointer<WinOverlapped>,
        ),
        int Function(
          int,
          Pointer<Uint8>,
          int,
          Pointer<Uint32>,
          Pointer<WinOverlapped>,
        )
      >('ReadFile', isLeaf: true);

  late final int Function(
    int,
    Pointer<Uint8>,
    int,
    Pointer<Uint32>,
    Pointer<WinOverlapped>,
  )
  writeFile = _kernel32
      .lookupFunction<
        Int32 Function(
          IntPtr,
          Pointer<Uint8>,
          Uint32,
          Pointer<Uint32>,
          Pointer<WinOverlapped>,
        ),
        int Function(
          int,
          Pointer<Uint8>,
          int,
          Pointer<Uint32>,
          Pointer<WinOverlapped>,
        )
      >('WriteFile', isLeaf: true);

  late final int Function(int) closeHandle = _kernel32
      .lookupFunction<Int32 Function(IntPtr), int Function(int)>('CloseHandle');

  late final int Function(
    Pointer<WinSecurityAttributes>,
    int,
    int,
    Pointer<Utf16>,
  )
  createEventW = _kernel32
      .lookupFunction<
        IntPtr Function(
          Pointer<WinSecurityAttributes>,
          Int32,
          Int32,
          Pointer<Utf16>,
        ),
        int Function(Pointer<WinSecurityAttributes>, int, int, Pointer<Utf16>)
      >('CreateEventW', isLeaf: true);

  late final int Function(int) resetEvent = _kernel32
      .lookupFunction<Int32 Function(IntPtr), int Function(int)>('ResetEvent');

  late final int Function(int, Pointer<WinOverlapped>, Pointer<Uint32>, int)
  getOverlappedResult = _kernel32
      .lookupFunction<
        Int32 Function(IntPtr, Pointer<WinOverlapped>, Pointer<Uint32>, Int32),
        int Function(int, Pointer<WinOverlapped>, Pointer<Uint32>, int)
      >('GetOverlappedResult', isLeaf: true);

  late final int Function(int, Pointer<WinOverlapped>) cancelIoEx = _kernel32
      .lookupFunction<
        Int32 Function(IntPtr, Pointer<WinOverlapped>),
        int Function(int, Pointer<WinOverlapped>)
      >('CancelIoEx');

  late final int Function(int, int) waitForSingleObject = _kernel32
      .lookupFunction<Uint32 Function(IntPtr, Uint32), int Function(int, int)>(
        'WaitForSingleObject',
      );

  late final int Function() getLastError = _kernel32
      .lookupFunction<Uint32 Function(), int Function()>(
        'GetLastError',
        isLeaf: true,
      );

  late final int Function(int) localFree = _kernel32
      .lookupFunction<IntPtr Function(IntPtr), int Function(int)>('LocalFree');

  late final int Function() getCurrentProcess = _kernel32
      .lookupFunction<IntPtr Function(), int Function()>('GetCurrentProcess');

  late final int Function(int, int, Pointer<IntPtr>) openProcessToken =
      _advapi32.lookupFunction<
        Int32 Function(IntPtr, Uint32, Pointer<IntPtr>),
        int Function(int, int, Pointer<IntPtr>)
      >('OpenProcessToken');

  late final int Function(int, int, Pointer<Void>, int, Pointer<Uint32>)
  getTokenInformation = _advapi32
      .lookupFunction<
        Int32 Function(IntPtr, Int32, Pointer<Void>, Uint32, Pointer<Uint32>),
        int Function(int, int, Pointer<Void>, int, Pointer<Uint32>)
      >('GetTokenInformation');

  late final int Function(Pointer<Void>, Pointer<Pointer<Utf16>>)
  convertSidToStringSidW = _advapi32
      .lookupFunction<
        Int32 Function(Pointer<Void>, Pointer<Pointer<Utf16>>),
        int Function(Pointer<Void>, Pointer<Pointer<Utf16>>)
      >('ConvertSidToStringSidW');

  late final int Function(
    Pointer<Utf16>,
    int,
    Pointer<Pointer<Void>>,
    Pointer<Uint32>,
  )
  convertStringSecurityDescriptorToSecurityDescriptorW = _advapi32
      .lookupFunction<
        Int32 Function(
          Pointer<Utf16>,
          Uint32,
          Pointer<Pointer<Void>>,
          Pointer<Uint32>,
        ),
        int Function(
          Pointer<Utf16>,
          int,
          Pointer<Pointer<Void>>,
          Pointer<Uint32>,
        )
      >('ConvertStringSecurityDescriptorToSecurityDescriptorW');

  late final int Function(
    int,
    int,
    int,
    Pointer<Pointer<Void>>,
    Pointer<Void>,
    Pointer<Void>,
    Pointer<Void>,
    Pointer<Pointer<Void>>,
  )
  getSecurityInfo = _advapi32
      .lookupFunction<
        Uint32 Function(
          IntPtr,
          Int32,
          Uint32,
          Pointer<Pointer<Void>>,
          Pointer<Void>,
          Pointer<Void>,
          Pointer<Void>,
          Pointer<Pointer<Void>>,
        ),
        int Function(
          int,
          int,
          int,
          Pointer<Pointer<Void>>,
          Pointer<Void>,
          Pointer<Void>,
          Pointer<Void>,
          Pointer<Pointer<Void>>,
        )
      >('GetSecurityInfo');

  late final int Function() _lastStatus = _ntdll
      .lookupFunction<Int32 Function(), int Function()>(
        'RtlGetLastNtStatus',
        isLeaf: true,
      );

  late final int Function(int) _statusToError = _ntdll
      .lookupFunction<Uint32 Function(Int32), int Function(int)>(
        'RtlNtStatusToDosError',
        isLeaf: true,
      );

  /// Why the call just before this one failed. Only ask after a failure.
  ///
  /// The Dart runtime can call Windows between the two and set the error back
  /// to 0. The calls whose error matters are therefore leaf calls (nothing of
  /// the runtime runs around them), and when the error is gone all the same,
  /// the status the failed call left behind still names it. Taking a started
  /// read or write for a failed one would free memory Windows still uses.
  int lastError() {
    final error = getLastError();
    return error != 0 ? error : _statusToError(_lastStatus());
  }
}

/// A protected DACL that grants only the current user full access. Used for
/// the named-pipe instances, the pipe-name file and the listener lock file.
class UserSecurityDescriptor {
  UserSecurityDescriptor._(this._sd, this._sa);

  final Pointer<Void> _sd;
  final Pointer<WinSecurityAttributes> _sa;
  bool _disposed = false;

  /// The owner is named too: otherwise it is a group when the program runs as
  /// an administrator, and a client could not tell whose it is.
  static UserSecurityDescriptor forCurrentUser() {
    final sid = currentUserSid();
    return UserSecurityDescriptor.fromText('O:${sid}D:P(A;;GA;;;$sid)');
  }

  static UserSecurityDescriptor fromText(String sddl) {
    final w = Win32.instance;
    final sddlPtr = sddl.toNativeUtf16();
    final sdOut = calloc<Pointer<Void>>();
    try {
      final ok = w.convertStringSecurityDescriptorToSecurityDescriptorW(
        sddlPtr,
        1, // SDDL_REVISION_1
        sdOut,
        nullptr,
      );
      if (ok == 0) {
        throw BridgeException(
          'cannot build the current-user security descriptor: '
          'error ${w.lastError()}',
        );
      }
      final sd = sdOut.value;
      final sa = calloc<WinSecurityAttributes>();
      sa.ref.nLength = sizeOf<WinSecurityAttributes>();
      sa.ref.lpSecurityDescriptor = sd;
      sa.ref.bInheritHandle = 0;
      return UserSecurityDescriptor._(sd, sa);
    } finally {
      malloc.free(sddlPtr);
      calloc.free(sdOut);
    }
  }

  Pointer<WinSecurityAttributes> get attributes => _sa;

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    Win32.instance.localFree(_sd.address);
    calloc.free(_sa);
  }

  static String currentUserSid() {
    final w = Win32.instance;
    final token = calloc<IntPtr>();
    final size = calloc<Uint32>();
    Pointer<Uint8>? buffer;
    Pointer<Pointer<Utf16>>? sidString;
    try {
      final process = w.getCurrentProcess();
      if (w.openProcessToken(process, 0x0008 /* TOKEN_QUERY */, token) == 0) {
        throw BridgeException(
          'cannot read the current user token: error ${w.lastError()}',
        );
      }
      w.getTokenInformation(token.value, 1 /* TokenUser */, nullptr, 0, size);
      final needed = size.value;
      if (needed == 0) {
        throw const BridgeException('current user token has no user SID');
      }
      buffer = calloc<Uint8>(needed);
      if (w.getTokenInformation(
            token.value,
            1,
            buffer.cast<Void>(),
            needed,
            size,
          ) ==
          0) {
        throw BridgeException(
          'cannot read the current user SID: error ${w.lastError()}',
        );
      }
      final sid = buffer.cast<Pointer<Void>>().value;
      sidString = calloc<Pointer<Utf16>>();
      if (w.convertSidToStringSidW(sid, sidString) == 0) {
        throw BridgeException(
          'cannot format the current user SID: error ${w.lastError()}',
        );
      }
      final value = sidString.value.toDartString();
      w.localFree(sidString.value.address);
      return value;
    } finally {
      if (token.value != 0) Win32.instance.closeHandle(token.value);
      if (buffer != null) calloc.free(buffer);
      if (sidString != null) calloc.free(sidString);
      calloc.free(size);
      calloc.free(token);
    }
  }
}

/// The SID of the user that the pipe behind [handle] belongs to. Nobody can make
/// one that belongs to somebody else.
String pipeOwnerSid(int handle) {
  final w = Win32.instance;
  final owner = calloc<Pointer<Void>>();
  final descriptor = calloc<Pointer<Void>>();
  final text = calloc<Pointer<Utf16>>();
  try {
    final error = w.getSecurityInfo(
      handle,
      6, // SE_KERNEL_OBJECT
      1, // OWNER_SECURITY_INFORMATION
      owner,
      nullptr,
      nullptr,
      nullptr,
      descriptor,
    );
    if (error != 0) {
      throw BridgeException('cannot read who owns the pipe: error $error');
    }
    if (w.convertSidToStringSidW(owner.value, text) == 0) {
      throw BridgeException(
        'cannot format the owner of the pipe: error ${w.lastError()}',
      );
    }
    return text.value.toDartString();
  } finally {
    if (text.value != nullptr) w.localFree(text.value.address);
    if (descriptor.value != nullptr) w.localFree(descriptor.value.address);
    calloc.free(text);
    calloc.free(descriptor);
    calloc.free(owner);
  }
}

/// Writes a small file with the current-user-only DACL (CREATE_ALWAYS).
void writeOwnerOnlyFile(
  UserSecurityDescriptor sd,
  String path,
  String content,
) {
  final w = Win32.instance;
  final nativePath = path.toNativeUtf16();
  try {
    final handle = w.createFileW(
      nativePath,
      0x40000000, // GENERIC_WRITE
      0,
      sd.attributes,
      2, // CREATE_ALWAYS
      0x80, // FILE_ATTRIBUTE_NORMAL
      0,
    );
    if (handle == -1) {
      throw BridgeException(
        'cannot create endpoint file: error ${w.lastError()}',
      );
    }
    try {
      final bytes = utf8.encode(content);
      final buffer = calloc<Uint8>(bytes.isEmpty ? 1 : bytes.length);
      final written = calloc<Uint32>();
      try {
        if (bytes.isNotEmpty) {
          buffer.asTypedList(bytes.length).setAll(0, bytes);
        }
        final ok = w.writeFile(handle, buffer, bytes.length, written, nullptr);
        if (ok == 0 || written.value != bytes.length) {
          throw BridgeException(
            'cannot write endpoint file: error ${w.lastError()}',
          );
        }
      } finally {
        calloc.free(buffer);
        calloc.free(written);
      }
    } finally {
      w.closeHandle(handle);
    }
  } finally {
    malloc.free(nativePath);
  }
}

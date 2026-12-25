/// Reads the registry of Windows. Nothing here can change it.
library;

import 'dart:ffi';

import 'package:ffi/ffi.dart';

final _advapi = DynamicLibrary.open('advapi32.dll');
final _openKey = _advapi
    .lookupFunction<
      Int32 Function(IntPtr, Pointer<Utf16>, Uint32, Uint32, Pointer<IntPtr>),
      int Function(int, Pointer<Utf16>, int, int, Pointer<IntPtr>)
    >('RegOpenKeyExW');
final _closeKey = _advapi
    .lookupFunction<Int32 Function(IntPtr), int Function(int)>('RegCloseKey');
final _enumKey = _advapi
    .lookupFunction<
      Int32 Function(
        IntPtr,
        Uint32,
        Pointer<Utf16>,
        Pointer<Uint32>,
        Pointer<Void>,
        Pointer<Void>,
        Pointer<Void>,
        Pointer<Void>,
      ),
      int Function(
        int,
        int,
        Pointer<Utf16>,
        Pointer<Uint32>,
        Pointer<Void>,
        Pointer<Void>,
        Pointer<Void>,
        Pointer<Void>,
      )
    >('RegEnumKeyExW');
final _getValue = _advapi
    .lookupFunction<
      Int32 Function(
        IntPtr,
        Pointer<Utf16>,
        Pointer<Utf16>,
        Uint32,
        Pointer<Void>,
        Pointer<Void>,
        Pointer<Uint32>,
      ),
      int Function(
        int,
        Pointer<Utf16>,
        Pointer<Utf16>,
        int,
        Pointer<Void>,
        Pointer<Void>,
        Pointer<Uint32>,
      )
    >('RegGetValueW');

const registryClassesRoot = -0x80000000;
const registryCurrentUser = -0x7FFFFFFF;

/// The names of the keys directly in [path]; none when it is not there.
List<String> registryKeys(int root, String path) => using((a) {
  final key = a<IntPtr>();
  const read = 0x20019;
  if (_openKey(root, path.toNativeUtf16(allocator: a), 0, read, key) != 0) {
    return const [];
  }
  try {
    const most = 256;
    final name = a<Uint16>(most).cast<Utf16>();
    final length = a<Uint32>();
    final out = <String>[];
    while (true) {
      length.value = most;
      final got = _enumKey(
        key.value,
        out.length,
        name,
        length,
        nullptr,
        nullptr,
        nullptr,
        nullptr,
      );
      if (got != 0) return out;
      out.add(name.toDartString(length: length.value));
    }
  } finally {
    _closeKey(key.value);
  }
});

/// The text in [value], with `%USERPROFILE%` and the like filled in. The value
/// without a name is the empty text.
String? registryText(int root, String path, String value) => using((a) {
  const text = 0x2;
  final size = a<Uint32>();
  final at = path.toNativeUtf16(allocator: a);
  final name = value.toNativeUtf16(allocator: a);
  if (_getValue(root, at, name, text, nullptr, nullptr, size) != 0) return null;
  // What is filled in can be longer than Windows said.
  size.value += 1024;
  final data = a<Uint8>(size.value);
  if (_getValue(root, at, name, text, nullptr, data.cast(), size) != 0) {
    return null;
  }
  final found = data.cast<Utf16>().toDartString();
  return found.isEmpty ? null : found;
});

int? registryNumber(int root, String path, String value) => using((a) {
  const number = 0x10;
  final size = a<Uint32>()..value = 4;
  final data = a<Uint32>();
  final got = _getValue(
    root,
    path.toNativeUtf16(allocator: a),
    value.toNativeUtf16(allocator: a),
    number,
    nullptr,
    data.cast(),
    size,
  );
  return got == 0 ? data.value : null;
});

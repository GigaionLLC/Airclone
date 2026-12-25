/// The Windows side of `show_in_explorer.dart`.
library;

import 'dart:ffi';
import 'dart:isolate';

import 'package:ffi/ffi.dart';

/// Selects [path], a whole path with backslashes, in a window of Explorer.
/// False when there is nothing at [path] or Explorer refused.
///
/// This asks the shell itself. `explorer.exe /select,<path>` opened Documents
/// or the Desktop instead for each path with a space, a comma or a `=`: Dart
/// puts quotes around the whole argument, which Explorer does not understand,
/// and every other way to write that command failed for one of them (tried on
/// Windows Server 2025, 2026-12-24).
///
/// Away from the UI, because the shell looks at the disk and starts Explorer.
Future<bool> showInExplorer(String path) => Isolate.run(() => _show(path));

bool _show(String path) => using((a) {
  final ole = DynamicLibrary.open('ole32.dll');
  final shell = DynamicLibrary.open('shell32.dll');
  final start = ole
      .lookupFunction<
        Int32 Function(Pointer<Void>, Uint32),
        int Function(Pointer<Void>, int)
      >('CoInitializeEx');
  final stop = ole.lookupFunction<Void Function(), void Function()>(
    'CoUninitialize',
  );
  final itemOf = shell
      .lookupFunction<
        Pointer<Void> Function(Pointer<Utf16>),
        Pointer<Void> Function(Pointer<Utf16>)
      >('ILCreateFromPathW');
  final free = shell
      .lookupFunction<
        Void Function(Pointer<Void>),
        void Function(Pointer<Void>)
      >('ILFree');
  final select = shell
      .lookupFunction<
        Int32 Function(Pointer<Void>, Uint32, Pointer<Void>, Uint32),
        int Function(Pointer<Void>, int, Pointer<Void>, int)
      >('SHOpenFolderAndSelectItems');

  const apartment = 0x2;
  if (start(nullptr, apartment) < 0) return false;
  try {
    final item = itemOf(path.toNativeUtf16(allocator: a));
    if (item == nullptr) return false;
    try {
      // Without a list of files, the item itself is what gets selected.
      return select(item, 0, nullptr, 0) >= 0;
    } finally {
      free(item);
    }
  } finally {
    stop();
  }
});

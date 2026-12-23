/// The Windows Recycle Bin, through the same `IFileOperation` that Explorer uses.
///
/// Windows deletes for good, without a word, what its bin does not take: from a
/// stick, over the size limit, with the bin switched off. So each item is looked
/// at before ([windowsWhyNot]), and [_Sink] stops Windows at the last moment when
/// it is about to delete rather than recycle.
library;

import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;

import '../state/recycle_bin.dart';
import 'native_probes.dart' show windowsFileAttributes;

// ---- The disk ----

final _kernel = DynamicLibrary.open('kernel32.dll');
final _advapi = DynamicLibrary.open('advapi32.dll');
final _ole = DynamicLibrary.open('ole32.dll');
final _shell = DynamicLibrary.open('shell32.dll');

final _createFile = _kernel
    .lookupFunction<
      IntPtr Function(
        Pointer<Utf16>,
        Uint32,
        Uint32,
        Pointer<Void>,
        Uint32,
        Uint32,
        IntPtr,
      ),
      int Function(Pointer<Utf16>, int, int, Pointer<Void>, int, int, int)
    >('CreateFileW');
final _closeHandle = _kernel
    .lookupFunction<Int32 Function(IntPtr), int Function(int)>('CloseHandle');
final _findFirst = _kernel
    .lookupFunction<
      IntPtr Function(Pointer<Utf16>, Pointer<Uint32>),
      int Function(Pointer<Utf16>, Pointer<Uint32>)
    >('FindFirstFileW');
final _findClose = _kernel
    .lookupFunction<Int32 Function(IntPtr), int Function(int)>('FindClose');
final _finalPath = _kernel
    .lookupFunction<
      Uint32 Function(IntPtr, Pointer<Utf16>, Uint32, Uint32),
      int Function(int, Pointer<Utf16>, int, int)
    >('GetFinalPathNameByHandleW');
final _driveType = _kernel
    .lookupFunction<
      Uint32 Function(Pointer<Utf16>),
      int Function(Pointer<Utf16>)
    >('GetDriveTypeW');
final _freeSpace = _kernel
    .lookupFunction<
      Int32 Function(
        Pointer<Utf16>,
        Pointer<Uint64>,
        Pointer<Uint64>,
        Pointer<Uint64>,
      ),
      int Function(
        Pointer<Utf16>,
        Pointer<Uint64>,
        Pointer<Uint64>,
        Pointer<Uint64>,
      )
    >('GetDiskFreeSpaceExW');
final _regGetValue = _advapi
    .lookupFunction<
      Int32 Function(
        IntPtr,
        Pointer<Utf16>,
        Pointer<Utf16>,
        Uint32,
        Pointer<Void>,
        Pointer<Uint32>,
        Pointer<Uint32>,
      ),
      int Function(
        int,
        Pointer<Utf16>,
        Pointer<Utf16>,
        int,
        Pointer<Void>,
        Pointer<Uint32>,
        Pointer<Uint32>,
      )
    >('RegGetValueW');

/// What is at [path], itself rather than what it leads to when it is a link.
({bool there, bool isDir, bool isLink}) windowsKindOf(String path) {
  final bits = windowsFileAttributes(path);
  final there = bits != null && bits != 0xFFFFFFFF;
  return (
    there: there,
    isDir: there && bits & 0x10 != 0,
    // A link or junction, but not a file that is only online: that is a
    // reparse point too, without leading anywhere.
    isLink:
        there &&
        bits & 0x400 != 0 &&
        const {0xA000000C, 0xA0000003}.contains(_reparseTag(path)),
  );
}

/// What kind of reparse point [path] is. Not asked with `dart:io`, which takes a
/// name with a dot or space at the end for the one without.
int? _reparseTag(String path) {
  final name = path.toNativeUtf16();
  // WIN32_FIND_DATAW, with the tag in its tenth number.
  final data = malloc<Uint32>(148);
  try {
    final handle = _findFirst(name, data);
    if (handle == -1) return null;
    _findClose(handle);
    return data[9];
  } finally {
    malloc
      ..free(name)
      ..free(data);
  }
}

/// The path that the open [folder] really has: with [volume], from the number of
/// its volume, otherwise from its drive letter. Null for one that has none.
String? _realFolder(String folder, {bool volume = false}) {
  final name = folder.toNativeUtf16();
  // Reads nothing, keeps nobody out, opens what is there, and folders too.
  final handle = _createFile(name, 0, 7, nullptr, 3, 0x02000000, 0);
  malloc.free(name);
  if (handle == -1) return null;
  final out = malloc<Uint16>(32768).cast<Utf16>();
  try {
    final n = _finalPath(handle, out, 32768, volume ? 1 : 0);
    return n == 0 || n >= 32768 ? null : out.toDartString();
  } finally {
    malloc.free(out);
    _closeHandle(handle);
  }
}

({String folder, String name}) _split(String path) {
  final at = path.lastIndexOf(r'\') + 1;
  return (folder: path.substring(0, at), name: path.substring(at));
}

/// [path] without links in the folders above it. The last part stays as it is,
/// also when it is a link itself.
String? windowsRealPath(String path) {
  final (:folder, :name) = _split(path);
  final real = _realFolder(folder);
  if (real == null) return null;
  return real.endsWith(r'\') ? '$real$name' : '$real\\$name';
}

int? _regNumber(bool machine, String key, String value) {
  final k = key.toNativeUtf16();
  final v = value.toNativeUtf16();
  final data = malloc<Uint32>();
  final size = malloc<Uint32>()..value = 4;
  try {
    // HKEY_LOCAL_MACHINE or HKEY_CURRENT_USER; RRF_RT_REG_DWORD.
    final root = machine ? 0x80000002 : 0x80000001;
    final done = _regGetValue(root, k, v, 0x10, nullptr, data, size);
    return done == 0 ? data.value : null;
  } finally {
    malloc
      ..free(k)
      ..free(v)
      ..free(data)
      ..free(size);
  }
}

/// The bin for one folder: [why] there is none, or how many bytes it holds.
typedef WindowsBin = ({String? why, int capacity});

const _explorer = r'Software\Microsoft\Windows\CurrentVersion\Explorer';
const _policies =
    r'Software\Microsoft\Windows\CurrentVersion\Policies\Explorer';

WindowsBin windowsBinIn(String folder) {
  const none = 'This place has no Recycle Bin.';
  WindowsBin no(String why) => (why: why, capacity: 0);
  final real = _realFolder(folder, volume: true);
  // A network drive, or a drive that another program shows.
  final volume = RegExp(
    r'^\\\\\?\\Volume(\{[0-9a-fA-F-]+\})\\',
  ).firstMatch(real ?? '');
  if (volume == null || _realFolder(folder) == null) return no(none);
  final root = volume.group(0)!.toNativeUtf16();
  try {
    const fixed = 3;
    if (_driveType(root) != fixed) return no(none);
    final own = '$_explorer\\BitBucket\\Volume\\${volume.group(1)}';
    const all = '$_explorer\\BitBucket';
    final off =
        _regNumber(false, own, 'NukeOnDelete') == 1 ||
        _regNumber(false, all, 'UseGlobalSettings') == 1 &&
            _regNumber(false, all, 'NukeOnDelete') == 1 ||
        _regNumber(false, _policies, 'NoRecycleFiles') == 1 ||
        _regNumber(true, _policies, 'NoRecycleFiles') == 1;
    if (off) return no('The Recycle Bin is switched off here.');
    const mb = 1024 * 1024;
    if (_regNumber(false, own, 'MaxCapacity') case final max?) {
      return (why: null, capacity: max * mb);
    }
    // What Windows starts with: a tenth of the first 40 GB, a twentieth of the
    // rest.
    final total = calloc<Uint64>();
    try {
      if (_freeSpace(root, nullptr, total, nullptr) == 0) return no(none);
      const first = 40 * 1024 * mb;
      final size = total.value;
      return (
        why: null,
        capacity: size <= first
            ? size ~/ 10
            : first ~/ 10 + (size - first) ~/ 20,
      );
    } finally {
      calloc.free(total);
    }
  } finally {
    malloc.free(root);
  }
}

/// Why [path] cannot go to [bin], the one of its folder. Null when it can.
String? windowsWhyNot(String path, WindowsBin bin) {
  if (bin.why != null) return bin.why;
  return _isLargerThan(path, bin.capacity)
      ? 'It is too big for the Recycle Bin.'
      : null;
}

bool _isLargerThan(String path, int limit) {
  final kind = windowsKindOf(path);
  if (kind.isLink) return false;
  var size = 0;
  try {
    if (!kind.isDir) return File(path).lengthSync() > limit;
    final left = <Directory>[Directory(path)];
    while (left.isNotEmpty) {
      for (final e in left.removeLast().listSync(followLinks: false)) {
        if (e is Directory) left.add(e);
        if (e is File) size += e.lengthSync();
        if (size > limit) return true;
      }
    }
  } on FileSystemException {
    // Windows finds out by itself, and [_Sink] is there for its answer.
  }
  return false;
}

// ---- The shell ----

final class _Guid extends Struct {
  @Uint32()
  external int a;
  @Uint16()
  external int b;
  @Uint16()
  external int c;
  @Array(8)
  external Array<Uint8> d;
}

Pointer<_Guid> _guid(int a, int b, int c, List<int> d) {
  final g = calloc<_Guid>();
  g.ref
    ..a = a
    ..b = b
    ..c = c;
  for (var i = 0; i < 8; i++) {
    g.ref.d[i] = d[i];
  }
  return g;
}

typedef _Object = Pointer<Pointer<Pointer<Void>>>;

Pointer<NativeFunction<T>> _method<T extends Function>(_Object o, int at) =>
    o.value[at].cast<NativeFunction<T>>();

void _release(_Object o) => _method<Uint32 Function(_Object)>(
  o,
  2,
).asFunction<int Function(_Object)>()(o);

final _coInitialize = _ole
    .lookupFunction<
      Int32 Function(Pointer<Void>, Uint32),
      int Function(Pointer<Void>, int)
    >('CoInitializeEx');
final _coUninitialize = _ole.lookupFunction<Void Function(), void Function()>(
  'CoUninitialize',
);
final _coTaskFree = _ole
    .lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>(
      'CoTaskMemFree',
    );
final _coCreate = _ole
    .lookupFunction<
      Int32 Function(
        Pointer<_Guid>,
        Pointer<Void>,
        Uint32,
        Pointer<_Guid>,
        Pointer<_Object>,
      ),
      int Function(
        Pointer<_Guid>,
        Pointer<Void>,
        int,
        Pointer<_Guid>,
        Pointer<_Object>,
      )
    >('CoCreateInstance');
final _itemFromPath = _shell
    .lookupFunction<
      Int32 Function(
        Pointer<Utf16>,
        Pointer<Void>,
        Pointer<_Guid>,
        Pointer<_Object>,
      ),
      int Function(
        Pointer<Utf16>,
        Pointer<Void>,
        Pointer<_Guid>,
        Pointer<_Object>,
      )
    >('SHCreateItemFromParsingName');
final _itemFromName = _shell
    .lookupFunction<
      Int32 Function(
        _Object,
        Pointer<Utf16>,
        Pointer<Void>,
        Pointer<_Guid>,
        Pointer<_Object>,
      ),
      int Function(
        _Object,
        Pointer<Utf16>,
        Pointer<Void>,
        Pointer<_Guid>,
        Pointer<_Object>,
      )
    >('SHCreateItemFromRelativeName');

const _refused = BinRefused('The Recycle Bin did not take it.');

/// The name the shell has for [item] in its folder, with the extension.
String? _nameOf(_Object item) {
  final out = calloc<Pointer<Utf16>>();
  try {
    const parentRelativeParsing = 0x80018001;
    final got =
        _method<Int32 Function(_Object, Uint32, Pointer<Pointer<Utf16>>)>(
          item,
          5,
        ).asFunction<int Function(_Object, int, Pointer<Pointer<Utf16>>)>()(
          item,
          parentRelativeParsing,
          out,
        );
    if (got < 0 || out.value == nullptr) return null;
    final name = out.value.toDartString();
    _coTaskFree(out.value.cast());
    return name;
  } finally {
    calloc.free(out);
  }
}

/// The shell's item for [path], which starts with `\\?\C:\`. Name by name from
/// the drive: a whole path may not be longer than 260 characters there. A name
/// that the shell takes for another one, as it does with a dot or space at the
/// end, is refused.
_Object _itemOf(String path, Pointer<_Guid> shellItem) {
  final parts = path.substring(4).split(r'\');
  final out = calloc<_Object>();
  _Object? at;
  try {
    final drive = '${parts.first}\\'.toNativeUtf16();
    final got = _itemFromPath(drive, nullptr, shellItem, out);
    malloc.free(drive);
    if (got < 0) throw _refused;
    at = out.value;
    for (final (i, part) in parts.indexed.skip(1)) {
      final name = part.toNativeUtf16();
      final got = _itemFromName(at!, name, nullptr, shellItem, out);
      malloc.free(name);
      _release(at);
      at = null;
      if (got < 0) throw _refused;
      at = out.value;
      final its = _nameOf(at);
      final same = i == parts.length - 1
          ? its == part
          : its?.toLowerCase() == part.toLowerCase();
      if (!same) throw _refused;
    }
    final item = at!;
    at = null;
    return item;
  } finally {
    if (at != null) _release(at);
    calloc.free(out);
  }
}

/// Hears from Windows about each item just before and after it goes, and says no
/// when it would be deleted rather than recycled.
class _Sink {
  _Sink() {
    Pointer<Void> plain(NativeCallable c) {
      _calls.add(c);
      return c.nativeFunction.cast();
    }

    const ok = 0;
    final nothing = plain(
      NativeCallable<Int32 Function(Pointer<Void>)>.isolateLocal(
        (Pointer<Void> _) => ok,
        exceptionalReturn: ok,
      ),
    );
    final count = plain(
      NativeCallable<Uint32 Function(Pointer<Void>)>.isolateLocal(
        (Pointer<Void> _) => 1,
        exceptionalReturn: 1,
      ),
    );
    for (var i = 0; i < 19; i++) {
      _table[i] = nothing;
    }
    // The one who takes a reference to it is gone before it is freed.
    _table[0] = plain(
      NativeCallable<
        Int32 Function(_Object, Pointer<_Guid>, Pointer<_Object>)
      >.isolateLocal(_query, exceptionalReturn: _fail),
    );
    _table[1] = count;
    _table[2] = count;
    _table[11] = plain(
      NativeCallable<
        Int32 Function(Pointer<Void>, Uint32, Pointer<Void>)
      >.isolateLocal((Pointer<Void> _, int flags, Pointer<Void> _) {
        const recycles = 0x80; // TSF_DELETE_RECYCLE_IF_POSSIBLE
        if (flags & recycles != 0) return ok;
        stopped = true;
        return _abort;
      }, exceptionalReturn: _abort),
    );
    _table[12] = plain(
      NativeCallable<
        Int32 Function(
          Pointer<Void>,
          Uint32,
          Pointer<Void>,
          Int32,
          Pointer<Void>,
        )
      >.isolateLocal((
        Pointer<Void> _,
        int _,
        Pointer<Void> _,
        int done,
        Pointer<Void> _,
      ) {
        if (done < 0) error ??= done.toUnsigned(32);
        return ok;
      }, exceptionalReturn: ok),
    );
    object.value = _table;
  }

  static const _abort = -2147467260; // E_ABORT
  static const _fail = -2147467262; // E_NOINTERFACE

  final _Object object = calloc<Pointer<Pointer<Void>>>();
  final Pointer<Pointer<Void>> _table = calloc<Pointer<Void>>(19);
  final _calls = <NativeCallable>[];

  /// Windows was about to delete for good.
  bool stopped = false;
  int? error;

  static int _query(_Object self, Pointer<_Guid> id, Pointer<_Object> out) {
    final g = id.ref;
    final unknown = g.a == 0 && g.b == 0 && g.c == 0 && g.d[0] == 0xC0;
    final sink = g.a == 0x04b0f1a7 && g.b == 0x9490 && g.c == 0x44bc;
    out.value = unknown || sink ? self : nullptr;
    return unknown || sink ? 0 : _fail;
  }

  void free() {
    for (final c in _calls) {
      c.close();
    }
    calloc
      ..free(_table)
      ..free(object);
  }
}

/// Moves what is at [path], which starts with `\\?\`, to the Recycle Bin. A test
/// takes [recycles] away, as Windows itself does for what the bin cannot hold.
void windowsRecycle(String path, {@visibleForTesting bool recycles = true}) {
  final real = windowsRealPath(path);
  if (real == null || !RegExp(r'^\\\\\?\\[A-Za-z]:\\').hasMatch(real)) {
    throw const BinRefused('This place has no Recycle Bin.');
  }
  // The answer from before may be old by now.
  if (windowsWhyNot(real, windowsBinIn(_split(real).folder)) case final why?) {
    throw BinRefused(why);
  }
  const apartment = 0x2 | 0x4; // And no OLE1.
  if (_coInitialize(nullptr, apartment) < 0) throw _refused;
  final shellItem = _guid(0x43826d1e, 0xe718, 0x42ee, const [
    ...[0xbc, 0x55, 0xa1, 0xe2, 0x61, 0xc3, 0x7b, 0xfe],
  ]);
  final operationClass = _guid(0x3ad05575, 0x8857, 0x4850, const [
    ...[0x92, 0x77, 0x11, 0xb8, 0x5b, 0xdb, 0x8e, 0x09],
  ]);
  final operationId = _guid(0x947aab5f, 0x0a5c, 0x4c13, const [
    ...[0xb4, 0xd6, 0x4b, 0xf7, 0x83, 0x6f, 0xc9, 0xf8],
  ]);
  final out = calloc<_Object>();
  final sink = _Sink();
  _Object? item;
  _Object? operation;
  try {
    item = _itemOf(real, shellItem);
    const inProcess = 1;
    if (_coCreate(operationClass, nullptr, inProcess, operationId, out) < 0) {
      throw _refused;
    }
    final op = operation = out.value;
    // Nothing on screen, stop at the first error, only this item and not the
    // folder of pictures that belongs to a saved web page, and the bin.
    final flags =
        0x4 |
        0x10 |
        0x200 |
        0x400 |
        0x2000 |
        0x100000 |
        (recycles ? 0x80000 : 0);
    final set = _method<Int32 Function(_Object, Uint32)>(
      op,
      5,
    ).asFunction<int Function(_Object, int)>()(op, flags);
    final asked = set < 0
        ? set
        : _method<Int32 Function(_Object, _Object, _Object)>(
            op,
            18,
          ).asFunction<int Function(_Object, _Object, _Object)>()(
            op,
            item,
            sink.object,
          );
    if (asked < 0) throw _refused;
    final done = _method<Int32 Function(_Object)>(
      op,
      21,
    ).asFunction<int Function(_Object)>()(op);
    if (!windowsKindOf(real).there) return;
    if (sink.stopped) throw _refused;
    throw switch (sink.error ?? done.toUnsigned(32)) {
      0x80270021 ||
      0x80070005 ||
      0x80270002 ||
      0x8027003F => const BinFailed('You do not have permission to delete it.'),
      0x80270027 ||
      0x80070020 => const BinFailed('Another program is using it.'),
      0x80270023 => const BinFailed('It is not there any more.'),
      _ => _refused,
    };
  } finally {
    if (operation != null) _release(operation);
    if (item != null) _release(item);
    _coUninitialize();
    sink.free();
    calloc
      ..free(out)
      ..free(shellItem)
      ..free(operationClass)
      ..free(operationId);
  }
}

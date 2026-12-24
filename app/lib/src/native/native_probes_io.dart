/// Native build of the small probes — see `native_probes.dart` for why this
/// file exists.
///
/// Every function here is best-effort: each is wrapped, each has a defined
/// answer when the API is missing, and no caller branches on "it failed" as
/// distinct from the fallback. That is deliberate — a broken or unexpected
/// Windows build should degrade a link or a thumbnail, never the app.
library;

import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

/// `APPMODEL_ERROR_NO_PACKAGE` — returned by the App Model APIs when the caller
/// is NOT running from an MSIX package.
const int _appmodelErrorNoPackage = 15700;

/// `ERROR_INSUFFICIENT_BUFFER` — the expected first answer when sizing a buffer.
const int _errorInsufficientBuffer = 122;

/// Whether this process is running from a Windows MSIX package.
///
/// Used to decide whether the app may download and exec its own rclone engine
/// (a packaged app may not) and, separately, where "check for updates" is
/// allowed to point. False everywhere but Windows: no other platform is
/// Store-packaged in a way that constrains those today, and a future sandboxed
/// Mac App Store build must add its OWN check here before it may ship.
bool isWindowsPackagedApp() {
  if (!Platform.isWindows) return false;
  try {
    final getCurrentPackageFullName = DynamicLibrary.open('kernel32.dll')
        .lookupFunction<
          Int32 Function(Pointer<Uint32>, Pointer<Utf16>),
          int Function(Pointer<Uint32>, Pointer<Utf16>)
        >('GetCurrentPackageFullName');
    final length = malloc<Uint32>()..value = 0;
    try {
      // A null name buffer: unpackaged -> APPMODEL_ERROR_NO_PACKAGE; packaged ->
      // ERROR_INSUFFICIENT_BUFFER (122) or ERROR_SUCCESS (0).
      final rc = getCurrentPackageFullName(length, nullptr);
      return rc != _appmodelErrorNoPackage;
    } finally {
      malloc.free(length);
    }
  } catch (_) {
    // GetCurrentPackageFullName exists on Windows 8+ (we require 10), so this is
    // unexpected. Default to "not packaged": the common case is the unpackaged
    // installer/zip, and an MSIX resolves reliably via the API above.
    return false;
  }
}

/// This process's Windows package family name, or null when running unpackaged.
///
/// Read from the same App Model API that [isWindowsPackagedApp] uses, so the
/// link and the decision behind it can never disagree about which build this is.
String? windowsPackageFamilyName() {
  if (!Platform.isWindows) return null;
  try {
    final getCurrentPackageFamilyName = DynamicLibrary.open('kernel32.dll')
        .lookupFunction<
          Int32 Function(Pointer<Uint32>, Pointer<Utf16>),
          int Function(Pointer<Uint32>, Pointer<Utf16>)
        >('GetCurrentPackageFamilyName');
    final length = malloc<Uint32>()..value = 0;
    try {
      // First call sizes the buffer (in CHARACTERS, including the terminator).
      final probe = getCurrentPackageFamilyName(length, nullptr);
      if (probe != _errorInsufficientBuffer || length.value == 0) return null;
      final buffer = malloc<Uint16>(length.value).cast<Utf16>();
      try {
        if (getCurrentPackageFamilyName(length, buffer) != 0) return null;
        return buffer.toDartString();
      } finally {
        malloc.free(buffer);
      }
    } finally {
      malloc.free(length);
    }
  } catch (_) {
    // Unpackaged, or the API is unavailable — the caller falls back to the
    // Store's updates page, which needs no identity.
    return null;
  }
}

typedef _GetFileAttributesWC = Uint32 Function(Pointer<Utf16>);
typedef _GetFileAttributesWDart = int Function(Pointer<Utf16>);

/// Bound once. Null off Windows (or if kernel32 won't load), which makes
/// [windowsFileAttributes] a safe no-op there.
final _GetFileAttributesWDart? _getFileAttributesW = _bindGetFileAttributesW();

_GetFileAttributesWDart? _bindGetFileAttributesW() {
  if (!Platform.isWindows) return null;
  try {
    return DynamicLibrary.open(
      'kernel32.dll',
    ).lookupFunction<_GetFileAttributesWC, _GetFileAttributesWDart>(
      'GetFileAttributesW',
    );
  } catch (_) {
    return null;
  }
}

/// Raw `GetFileAttributesW` for [absolutePath], or null when it cannot be
/// asked — off Windows, on an empty path, or on any failure.
///
/// Returns the bare DWORD rather than an interpretation so the one caller that
/// cares (`state/cloud_placeholder.dart`) keeps the meaning of the bits, which
/// is where the fail-open reasoning lives.
int? windowsFileAttributes(String absolutePath) {
  final fn = _getFileAttributesW;
  if (fn == null || absolutePath.isEmpty) return null;
  Pointer<Utf16>? p;
  try {
    p = absolutePath.toNativeUtf16();
    return fn(p);
  } catch (_) {
    return null;
  } finally {
    if (p != null) malloc.free(p);
  }
}

/// Bound once, like [_getFileAttributesW].
final int Function()? _getLogicalDrives = _bindGetLogicalDrives();

int Function()? _bindGetLogicalDrives() {
  if (!Platform.isWindows) return null;
  try {
    return DynamicLibrary.open(
      'kernel32.dll',
    ).lookupFunction<Uint32 Function(), int Function()>('GetLogicalDrives');
  } catch (_) {
    return null;
  }
}

/// The drive letters in use, bit 0 for A, or null when that cannot be asked.
///
/// `GetLogicalDrives` reads a table Windows keeps and touches no disk, so it
/// answers at once, also with a network drive whose server is gone. It also
/// means that a letter is in use, not that a disk is ready: an empty card reader
/// has one.
int? windowsDriveLetters() {
  // Zero is how it says that it failed.
  final bits = _getLogicalDrives?.call() ?? 0;
  return bits == 0 ? null : bits;
}

// ── Hidden files on a Windows disk ──────────────────────────────────────────

typedef _FindFirstC =
    Pointer<Void> Function(
      Pointer<Utf16>,
      Int32,
      Pointer<Uint8>,
      Int32,
      Pointer<Void>,
      Uint32,
    );
typedef _FindFirstDart =
    Pointer<Void> Function(
      Pointer<Utf16>,
      int,
      Pointer<Uint8>,
      int,
      Pointer<Void>,
      int,
    );
typedef _FindNextC = Int32 Function(Pointer<Void>, Pointer<Uint8>);
typedef _FindNextDart = int Function(Pointer<Void>, Pointer<Uint8>);
typedef _FindCloseC = Int32 Function(Pointer<Void>);
typedef _FindCloseDart = int Function(Pointer<Void>);

/// Size of WIN32_FIND_DATAW, and where the name in it begins. The attributes
/// come first.
const int _findDataBytes = 592;
const int _findDataName = 44;

/// FILE_ATTRIBUTE_HIDDEN. Not FILE_ATTRIBUTE_SYSTEM, which folders with an icon
/// of their own have too: Windows lists a file that is only that.
const int _hiddenFlag = 0x2;

/// The names in each of [folders] (absolute paths) that Windows marks as hidden.
/// A folder that cannot be read is left out of the answer.
///
/// One listing per folder, never a question per file, which on a network drive
/// would be a round trip each. It still waits for the disk: not for the main
/// thread.
Map<String, Set<String>> windowsHiddenNames(List<String> folders) {
  if (!Platform.isWindows) return const {};
  final out = <String, Set<String>>{};
  Pointer<Uint8>? data;
  try {
    final kernel = DynamicLibrary.open('kernel32.dll');
    final first = kernel.lookupFunction<_FindFirstC, _FindFirstDart>(
      'FindFirstFileExW',
    );
    final next = kernel.lookupFunction<_FindNextC, _FindNextDart>(
      'FindNextFileW',
    );
    final close = kernel.lookupFunction<_FindCloseC, _FindCloseDart>(
      'FindClose',
    );
    final found = data = malloc<Uint8>(_findDataBytes);
    for (final folder in folders) {
      final pattern = _everythingIn(folder).toNativeUtf16();
      try {
        // Basic: without the short names. Large fetch: fewer round trips.
        final handle = first(pattern, 1, found, 0, nullptr, 2);
        if (handle.address == -1) continue;
        final names = <String>{};
        try {
          do {
            if (found.cast<Uint32>().value & _hiddenFlag != 0) {
              names.add((found + _findDataName).cast<Utf16>().toDartString());
            }
          } while (next(handle, found) != 0);
        } finally {
          close(handle);
        }
        out[folder] = names;
      } finally {
        malloc.free(pattern);
      }
    }
  } catch (_) {
    // What was read so far is right.
  } finally {
    if (data != null) malloc.free(data);
  }
  return out;
}

/// The pattern for all of [folder], in the form that has no limit on length.
String _everythingIn(String folder) {
  var p = folder.replaceAll('/', r'\');
  while (p.length > 1 && p.endsWith(r'\')) {
    p = p.substring(0, p.length - 1);
  }
  return p.startsWith(r'\\')
      ? '\\\\?\\UNC\\${p.substring(2)}\\*'
      : '\\\\?\\$p\\*';
}

/// The volume, the number and the time of making of the folder that
/// [absolutePath] leads to, through links as well. Null off Windows and when it
/// cannot be asked.
String? windowsFolderIdentity(String absolutePath) {
  if (!Platform.isWindows || absolutePath.isEmpty) return null;
  Pointer<Utf16>? path;
  Pointer<Uint32>? info;
  try {
    final kernel32 = DynamicLibrary.open('kernel32.dll');
    final open = kernel32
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
    final ask = kernel32
        .lookupFunction<
          Int32 Function(IntPtr, Pointer<Uint32>),
          int Function(int, Pointer<Uint32>)
        >('GetFileInformationByHandle');
    final close = kernel32
        .lookupFunction<Int32 Function(IntPtr), int Function(int)>(
          'CloseHandle',
        );
    path = absolutePath.replaceAll('/', r'\').toNativeUtf16();
    // Reads nothing, keeps nobody out, opens what is there, and folders too.
    final handle = open(path, 0, 7, nullptr, 3, 0x02000000, 0);
    if (handle == -1) return null;
    try {
      // BY_HANDLE_FILE_INFORMATION: 13 numbers of 32 bits.
      info = malloc<Uint32>(13);
      if (ask(handle, info) == 0) return null;
      return [
        info[7], // The volume.
        ...[info[11], info[12]], // The number.
        ...[info[1], info[2]], // When it was made.
      ].join(':');
    } finally {
      close(handle);
    }
  } catch (_) {
    return null;
  } finally {
    if (path != null) malloc.free(path);
    if (info != null) malloc.free(info);
  }
}

/// What is in the disk at [root], such as `E:/`: the number its volume was given
/// when it was formatted, null when that cannot be told, and whether Windows
/// says that the disk is made to be taken out, like a card or a stick.
///
/// It waits for the disk: not for the main thread.
({int? serial, bool removable}) windowsVolume(String root) {
  var removable = false;
  if (Platform.isWindows) {
    Pointer<Utf16>? path;
    try {
      final driveType = DynamicLibrary.open('kernel32.dll')
          .lookupFunction<
            Uint32 Function(Pointer<Utf16>),
            int Function(Pointer<Utf16>)
          >('GetDriveTypeW');
      path = root.replaceAll('/', r'\').toNativeUtf16();
      removable = driveType(path) == 2; // DRIVE_REMOVABLE
    } catch (_) {
      // Then it is looked at less often, and nothing else.
    } finally {
      if (path != null) malloc.free(path);
    }
  }
  final serial = int.tryParse(
    windowsFolderIdentity(root)?.split(':').first ?? '',
  );
  // Some file systems have none, and say zero.
  return (serial: serial == 0 ? null : serial, removable: removable);
}

/// The running ABI as rclone names architectures, e.g. `windows_x64`,
/// `macos_arm64`. Used to pick the right engine download.
String nativeAbiName() => Abi.current().toString();

// ── macOS dataless (online-only) files ───────────────────────────────────────

/// `SF_DATALESS` from `<sys/stat.h>`: the file's data is not resident and the
/// kernel will fetch it on read. macOS sets it on File Provider placeholders —
/// iCloud Drive, and third-party providers like Dropbox and OneDrive.
const int _sfDataless = 0x40000000;

/// Byte offsets into macOS `struct stat` (the 64-bit-inode layout, which is the
/// only one current macOS uses). Read back and VERIFIED at runtime rather than
/// trusted — see [macosFileFlags].
const int _statSizeOffset = 96; // off_t st_size
const int _statFlagsOffset = 116; // uint32 st_flags
const int _statStructBytes = 144;

typedef _StatC = Int32 Function(Pointer<Utf8>, Pointer<Uint8>);
typedef _StatDart = int Function(Pointer<Utf8>, Pointer<Uint8>);

final _StatDart? _stat = _bindStat();

_StatDart? _bindStat() {
  if (!Platform.isMacOS) return null;
  final process = DynamicLibrary.process();
  // `stat$INODE64` is the 64-bit-inode entry point on x86_64; on arm64 the
  // plain name already is it. Try the explicit one first so a Rosetta or older
  // x86_64 process does not silently bind the 32-bit-inode layout, whose field
  // offsets are different and would make every answer garbage.
  for (final symbol in const ['stat\$INODE64', 'stat']) {
    try {
      return process.lookupFunction<_StatC, _StatDart>(symbol);
    } catch (_) {
      continue;
    }
  }
  return null;
}

/// `st_flags` for [absolutePath], or null when it cannot be asked or cannot be
/// trusted.
///
/// **Self-verifying, deliberately.** This reads two fields out of a C struct by
/// byte offset, and a wrong offset does not fail loudly — it returns a
/// plausible number, which here would mean telling the user a local file is
/// online-only or the reverse. So it also reads `st_size` at its documented
/// offset and compares that against [expectedSize], which the caller already
/// knows from the directory listing. If they disagree, the layout is not what
/// this code believes and it answers null rather than guessing.
///
/// That check is what makes it safe to ship a struct offset that cannot be
/// tested from the machine it was written on.
int? macosFileFlags(String absolutePath, {required int expectedSize}) {
  final fn = _stat;
  if (fn == null || absolutePath.isEmpty) return null;
  Pointer<Utf8>? path;
  Pointer<Uint8>? buffer;
  try {
    path = absolutePath.toNativeUtf8();
    buffer = malloc.allocate<Uint8>(_statStructBytes);
    if (fn(path, buffer) != 0) return null;
    final size = (buffer.cast<Int8>() + _statSizeOffset).cast<Int64>().value;
    if (size != expectedSize) return null; // layout is not what we assumed
    return (buffer.cast<Int8>() + _statFlagsOffset).cast<Uint32>().value;
  } catch (_) {
    return null;
  } finally {
    if (path != null) malloc.free(path);
    if (buffer != null) malloc.free(buffer);
  }
}

/// True when macOS reports [absolutePath] as dataless — contents not on this
/// device, fetched on read.
///
/// Reads the expected size through `dart:io` rather than asking the caller for
/// it, so the verification in [macosFileFlags] costs the caller nothing and
/// cannot be skipped by forgetting to pass it. Both reads are metadata, which
/// is exactly what a placeholder answers for free.
bool macosIsDataless(String absolutePath) {
  if (!Platform.isMacOS) return false;
  final int expected;
  try {
    // FileStat, not File.lengthSync: a DIRECTORY can be dataless too, and
    // lengthSync throws on one, which would silently make every online-only
    // folder look local.
    expected = FileStat.statSync(absolutePath).size;
  } catch (_) {
    return false;
  }
  final flags = macosFileFlags(absolutePath, expectedSize: expected);
  return flags != null && (flags & _sfDataless) != 0;
}

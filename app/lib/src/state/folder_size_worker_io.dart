import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;

import '../native/native_probes.dart';
import 'bucket_folders.dart' show kFolderKeeper;
import 'folder_size_result.dart';

const _budget = Duration(seconds: 1);
const _entryLimit = 50000;

/// [macHome] turns on the rules for macOS; it is the home folder there, and a
/// test can name one of its own.
Future<FolderMeasure?> measureLocalFolder(
  String path,
  String parent,
  List<String> mounts, {
  required Future<void> stopped,
  String? macHome,
}) async {
  macHome ??= Platform.isMacOS ? Platform.environment['HOME'] ?? '/' : null;
  final answer = ReceivePort();
  final isolate = await Isolate.spawn(_measure, (
    answer.sendPort,
    path,
    parent,
    mounts,
    macHome,
  ), onError: answer.sendPort);
  try {
    final result = await Future.any([
      answer.first,
      stopped.then((_) => null),
    ]).timeout(_budget, onTimeout: () => null);
    return result is FolderMeasure ? result : null;
  } finally {
    isolate.kill(priority: Isolate.immediate);
    answer.close();
  }
}

void _measure((SendPort, String, String, List<String>, String?) input) async {
  final (port, path, parent, mounts, macHome) = input;
  try {
    port.send(await _walk(path, parent, mounts, macHome));
  } catch (_) {
    port.send(null);
  }
}

typedef _Mount = ({String path, bool local});

String _unescapeMount(String value) => value.replaceAllMapped(
  RegExp(r'\\([0-7]{3})'),
  (m) => String.fromCharCode(int.parse(m[1]!, radix: 8)),
);

List<_Mount> _linuxMounts() {
  const local = {
    'ext2',
    'ext3',
    'ext4',
    'btrfs',
    'xfs',
    'zfs',
    'f2fs',
    'bcachefs',
    'vfat',
    'exfat',
    'ntfs3',
    'tmpfs',
  };
  final mounts = <_Mount>[];
  for (final line in File('/proc/self/mountinfo').readAsLinesSync()) {
    final sep = line.indexOf(' - ');
    if (sep < 0) continue;
    final fields = line.substring(0, sep).split(' ');
    if (fields.length < 6) continue;
    final fs = line.substring(sep + 3).split(' ').first;
    mounts.add((path: _unescapeMount(fields[4]), local: local.contains(fs)));
  }
  return mounts;
}

// Darwin's 64-bit statfs ABI. getmntinfo_r_np returns a caller-owned buffer.
// Ask for cached mount information so disconnected network mounts do not block.
List<_Mount> _macMounts() {
  final call = DynamicLibrary.process()
      .lookupFunction<
        Int32 Function(Pointer<Pointer<Uint8>>, Int32),
        int Function(Pointer<Pointer<Uint8>>, int)
      >('getmntinfo_r_np');
  final output = calloc<Pointer<Uint8>>();
  try {
    final count = call(output, 2); // MNT_NOWAIT
    if (count <= 0 || count > 10000 || output.value == nullptr) return [];
    final mounts = <_Mount>[];
    for (var i = 0; i < count; i++) {
      final stat = output.value + i * 2168;
      final bytes = (stat + 88).asTypedList(1024);
      final end = bytes.indexOf(0);
      if (end < 1 || bytes.first != 47) return [];
      final path = (stat + 88).cast<Utf8>().toDartString(length: end);
      final fs = (stat + 72).asTypedList(16);
      final nul = fs.indexOf(0);
      if (nul < 1) return [];
      final localFlag = (stat + 64).cast<Uint32>().value & 0x1000 != 0;
      mounts.add((
        path: path,
        local:
            localFlag &&
            const {
              'apfs',
              'hfs',
              'msdos',
              'exfat',
              'ntfs',
            }.contains(String.fromCharCodes(fs.take(nul))),
      ));
    }
    return mounts.any((entry) => entry.path == '/') ? mounts : [];
  } finally {
    if (output.value != nullptr) calloc.free(output.value);
    calloc.free(output);
  }
}

bool _fixedDrive(String root) {
  final type = DynamicLibrary.open('kernel32.dll')
      .lookupFunction<
        Uint32 Function(Pointer<Utf16>),
        int Function(Pointer<Utf16>)
      >('GetDriveTypeW');
  final native = root.toNativeUtf16();
  try {
    return type(native) == 3; // DRIVE_FIXED
  } finally {
    malloc.free(native);
  }
}

/// A drive letter a mount sits on (`X:`) is the whole drive.
String _asRoot(String mount) =>
    Platform.isWindows && mount.length == 2 && mount.endsWith(':')
    ? '$mount\\'
    : mount;

/// A mounted cloud can pass for a fixed drive. Its file system does not carry
/// the name of one a disk is formatted with.
bool _diskFormat(String root) {
  final information = DynamicLibrary.open('kernel32.dll')
      .lookupFunction<
        Int32 Function(
          Pointer<Utf16>,
          Pointer<Utf16>,
          Uint32,
          Pointer<Uint32>,
          Pointer<Uint32>,
          Pointer<Uint32>,
          Pointer<Utf16>,
          Uint32,
        ),
        int Function(
          Pointer<Utf16>,
          Pointer<Utf16>,
          int,
          Pointer<Uint32>,
          Pointer<Uint32>,
          Pointer<Uint32>,
          Pointer<Utf16>,
          int,
        )
      >('GetVolumeInformationW');
  final drive = root.endsWith('\\') ? root : '$root\\';
  final native = drive.toNativeUtf16();
  final name = calloc<Uint16>(64).cast<Utf16>();
  try {
    final ok = information(
      native,
      nullptr,
      0,
      nullptr,
      nullptr,
      nullptr,
      name,
      64,
    );
    return ok != 0 &&
        const {
          'NTFS',
          'ReFS',
          'FAT',
          'FAT32',
          'exFAT',
        }.contains(name.toDartString());
  } finally {
    malloc.free(native);
    calloc.free(name);
  }
}

bool _onlineOrReparse(String path) {
  if (Platform.isWindows) {
    // Unknown, reparse points (including mounts), and files recalled on access.
    final attr = windowsFileAttributes(path);
    return attr == null || attr == 0xFFFFFFFF || attr & 0x441400 != 0;
  }
  if (Platform.isMacOS) {
    final size = FileStat.statSync(path).size;
    final flags = macosFileFlags(path, expectedSize: size);
    return flags == null || flags & 0x40000000 != 0;
  }
  return false;
}

bool _under(String root, String path) =>
    p.equals(root, path) || p.isWithin(root, path);

/// Folders of one program that macOS guards with a question of their own, or
/// that look like a single file.
const _macPackages = {
  '.app',
  '.photoslibrary',
  '.photolibrary',
  '.aplibrary',
  '.migratedphotolibrary',
  '.musiclibrary',
  '.tvlibrary',
  '.imovielibrary',
  '.theater',
};

/// Whether looking into [path] by ourselves could make macOS ask the user for a
/// permission: other apps' data, a library, or a disk that can be taken out.
bool _asksOnMac(String path, String home) =>
    _under(p.join(home, 'Library'), path) ||
    p.isWithin('/Volumes', path) ||
    p
        .split(path)
        .any((part) => _macPackages.contains(p.extension(part).toLowerCase()));

Future<FolderMeasure?> _walk(
  String input,
  String inputParent,
  List<String> mounts,
  String? macHome,
) async {
  final timer = Stopwatch()..start();
  final start = p.normalize(input);
  final parent = p.normalize(inputParent);
  if (!p.isAbsolute(start) ||
      input.startsWith(r'\\') ||
      input.startsWith('//') ||
      mounts.any(
        (mount) =>
            _under(_asRoot(mount), start) || _under(_asRoot(mount), parent),
      )) {
    return null;
  }
  // The folders of the home folder are Desktop, Documents, Downloads and their
  // like: merely having it open must not bring up one question after another.
  if (macHome != null &&
      (const ['/', '/Users'].contains(parent) ||
          p.equals(parent, macHome) ||
          _asksOnMac(parent, macHome) ||
          _asksOnMac(start, macHome))) {
    return null;
  }

  final table = Platform.isLinux
      ? _linuxMounts()
      : Platform.isMacOS
      ? _macMounts()
      : <_Mount>[];
  final root = p.rootPrefix(start);
  if (Platform.isWindows) {
    if (p.equals(root, parent) || !_fixedDrive(root) || !_diskFormat(root)) {
      return null;
    }
  } else {
    final possible = table.where((m) => _under(m.path, start)).toList()
      ..sort((a, b) => b.path.length.compareTo(a.path.length));
    final volume = possible.firstOrNull;
    if (volume == null ||
        !volume.local ||
        p.equals(volume.path, start) ||
        p.equals(volume.path, parent)) {
      return null;
    }
  }
  final boundaries = <String>{
    for (final mount in table)
      if (p.isWithin(start, mount.path)) mount.path,
    for (final mount in mounts)
      if (p.isWithin(start, mount)) mount,
  };
  // Reject link components before opening the root. On Windows this also
  // excludes directory reparse points and any cloud providers along the path.
  var part = start;
  while (!p.equals(part, root)) {
    if (FileSystemEntity.typeSync(part, followLinks: false) !=
            FileSystemEntityType.directory ||
        _onlineOrReparse(part)) {
      return null;
    }
    final above = p.dirname(part);
    if (part == above) return null;
    part = above;
  }
  var bytes = 0;
  var entries = 0;
  var incomplete = false;
  final todo = [start];
  while (todo.isNotEmpty) {
    if (timer.elapsed >= _budget) return null;
    final folder = todo.removeLast();
    if (_onlineOrReparse(folder) ||
        FileSystemEntity.typeSync(folder, followLinks: false) !=
            FileSystemEntityType.directory) {
      return null;
    }
    try {
      await for (final entry in Directory(folder).list(followLinks: false)) {
        if (++entries > _entryLimit || timer.elapsed >= _budget) return null;
        if (entry is Link) continue;
        if (boundaries.contains(entry.path) ||
            macHome != null &&
                entry is Directory &&
                _asksOnMac(entry.path, macHome) ||
            _onlineOrReparse(entry.path)) {
          return null;
        }
        if (entry is Directory) {
          todo.add(entry.path);
        } else if (entry is File && p.basename(entry.path) != kFolderKeeper) {
          final stat = entry.statSync();
          if (stat.type != FileSystemEntityType.file || stat.size < 0) {
            incomplete = true;
          } else {
            bytes += stat.size;
          }
        }
      }
    } on FileSystemException {
      incomplete = true;
    }
  }
  return (bytes: bytes, entries: entries, incomplete: incomplete);
}

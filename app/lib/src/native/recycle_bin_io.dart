/// The bin of the computer this runs on. See `state/recycle_bin.dart`.
library;

import 'dart:io';
import 'dart:isolate';

import 'package:flutter/services.dart';

import '../state/recycle_bin.dart';
import 'recycle_bin_linux.dart';
import 'recycle_bin_paths.dart';
import 'recycle_bin_windows.dart';

/// The bin of this system. Phones, tablets and televisions have none.
RecycleBin systemBin() =>
    Platform.isWindows || Platform.isMacOS || Platform.isLinux
    ? const HostBin()
    : const NoBin();

/// Asks the system itself, away from the main thread.
class HostBin implements RecycleBin {
  const HostBin();

  static String get _name => Platform.isWindows ? 'Recycle Bin' : 'Trash';

  @override
  Future<String?> nameFor(String fs, String folder) async {
    final at = await Isolate.run(() => _folderPath(fs, folder));
    if (at == null) return null;
    // The Mac is asked about an item, and looks at the folder that it is in.
    final why = !Platform.isMacOS
        ? await Isolate.run(() => _whyNotIn(at))
        : isInBin(at, windows: false)
        ? _inBin
        : await _macWhyNot('${at == '/' ? '' : at}/any');
    return why == null ? _name : null;
  }

  @override
  Future<List<BinCheck>> check(String fs, List<BinEntry> entries) async {
    final (:checks, :paths) = await Isolate.run(() => _checkAll(fs, entries));
    if (!Platform.isMacOS) return checks;
    return [
      for (final (i, c) in checks.indexed)
        if (c.verdict != BinVerdict.yes)
          c
        else if (await _macWhyNot(paths[i]!) case final why?)
          BinCheck.no(why)
        else
          c,
    ];
  }

  @override
  Future<void> put(String fs, BinEntry entry) async {
    if (!Platform.isMacOS) return Isolate.run(() => _put(fs, entry));
    final path = await Isolate.run(() => _pathToPut(fs, entry));
    try {
      await _mac.invokeMethod<void>('put', path);
    } on PlatformException catch (e) {
      final why = e.message ?? 'The Trash did not take it.';
      throw e.code == 'failed' ? BinFailed(why) : BinRefused(why);
    } on MissingPluginException {
      throw const BinRefused('The Trash cannot be reached.');
    }
  }

  /// `RecycleBinChannel.swift`.
  static const _mac = MethodChannel('airclone/bin');

  static Future<String?> _macWhyNot(String path) async {
    try {
      return await _mac.invokeMethod<String>('whyNot', path);
    } catch (_) {
      return 'The Trash cannot be reached.';
    }
  }
}

// What follows runs in an isolate of its own.

const _protected = 'The system needs this folder.';
const _inBin = 'It is in the bin already.';

Iterable<String> _namesIn(String folder) => [
  for (final e in Directory(folder).listSync(followLinks: false))
    // Not by the last part of a Uri or a normalized path: names can end in a
    // dot or a space.
    e.path.substring(e.path.lastIndexOf(Platform.pathSeparator) + 1),
];

String _exact(String fs, String path) =>
    exactPath(fs, path, windows: Platform.isWindows, namesIn: _namesIn);

String? _folderPath(String fs, String folder) {
  try {
    return folder.isEmpty
        ? binRoot(fs, windows: Platform.isWindows)
        : _exact(fs, folder);
  } catch (_) {
    return null;
  }
}

String? _whyNotIn(String folder) {
  if (isInBin(folder, windows: Platform.isWindows)) return _inBin;
  return Platform.isWindows
      ? windowsBinIn(folder).why
      : linuxWhyNoTrash(folder);
}

/// The path of [entry], after making sure that it is what was picked and that it
/// may be deleted.
String _pathToPut(String fs, BinEntry entry) {
  final path = _exact(fs, entry.path);
  final windows = Platform.isWindows;
  final (:there, :isDir, :isLink) = windows
      ? windowsKindOf(path)
      : _kindOf(path);
  if (!there) throw const BinFailed('It is not there any more.');
  if (!isLink && isDir != entry.isDir) {
    throw const BinFailed('It has changed. Refresh the folder and try again.');
  }
  // Through links in the folders above it, but never through itself.
  final real = windows
      ? windowsRealPath(path)
      : '${Directory(_parentOf(path)).resolveSymbolicLinksSync()}'
            '/${path.substring(path.lastIndexOf('/') + 1)}';
  final folders = protectedFolders(Platform.environment, windows: windows);
  for (final p in [path, ?real]) {
    if (isProtected(p, folders, windows: windows)) {
      throw const _Never(_protected);
    }
    if (isInBin(p, windows: windows)) throw const BinRefused(_inBin);
  }
  return path;
}

class _Never extends BinFailed {
  const _Never(super.why);
}

({bool there, bool isDir, bool isLink}) _kindOf(String path) {
  final type = FileSystemEntity.typeSync(path, followLinks: false);
  return (
    there: type != FileSystemEntityType.notFound,
    isDir: type == FileSystemEntityType.directory,
    isLink: type == FileSystemEntityType.link,
  );
}

String _parentOf(String path) {
  final end = path.lastIndexOf('/');
  return end <= 0 ? '/' : path.substring(0, end);
}

({List<BinCheck> checks, List<String?> paths}) _checkAll(
  String fs,
  List<BinEntry> entries,
) {
  final checks = <BinCheck>[];
  final paths = <String?>[];
  // Whether there is a bin is a question about the folder, asked once for each.
  final windowsBins = <String, WindowsBin>{};
  final linuxBins = <String, String?>{};
  for (final entry in entries) {
    String? path;
    BinCheck check;
    try {
      path = _pathToPut(fs, entry);
      final folder = path.substring(
        0,
        path.lastIndexOf(Platform.pathSeparator) + 1,
      );
      final why = switch (Platform.operatingSystem) {
        'windows' => windowsWhyNot(
          path,
          windowsBins[folder] ??= windowsBinIn(folder),
        ),
        'linux' => linuxBins.putIfAbsent(
          folder,
          () => linuxWhyNoTrash(folder, probe: path),
        ),
        _ => null,
      };
      check = why == null ? const BinCheck.yes() : BinCheck.no(why);
    } on _Never catch (e) {
      check = BinCheck.never(e.why);
    } on BinRefused catch (e) {
      check = BinCheck.no(e.why);
    } on BinFailed {
      // Moving it finds the same and says it, without a question before.
      check = const BinCheck.yes();
    } on FileSystemException {
      check = const BinCheck.no('Its folder cannot be read.');
    }
    checks.add(check);
    paths.add(path);
  }
  return (checks: checks, paths: paths);
}

void _put(String fs, BinEntry entry) {
  final String path;
  try {
    path = _pathToPut(fs, entry);
  } on FileSystemException {
    throw const BinFailed('Its folder cannot be read.');
  }
  if (Platform.isWindows) {
    windowsRecycle(path);
  } else {
    linuxTrash(path);
  }
}

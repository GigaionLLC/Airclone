import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../native/native_probes.dart';
import 'host_platform.dart';

typedef DiskIdentity = Future<String?> Function(String path);

final diskIdentityProvider = Provider<DiskIdentity>((_) => diskIdentity);

typedef RealPath = Future<String?> Function(String path);

final realPathProvider = Provider<RealPath>((_) => realPath);

typedef LinkCheck = Future<bool> Function(String path);

final linkCheckProvider = Provider<LinkCheck>((_) => isLinkAt);

/// Where [path] is once every link on the way is followed, with `/` between the
/// names. What is not there yet keeps its name. Null when it cannot be told, as
/// with a link that leads nowhere, and always in a browser.
Future<String?> realPath(String path) async {
  if (HostPlatform.isWeb) return null;
  final windows = HostPlatform.isWindows;
  var at = windows ? path.replaceAll(r'\', '/') : path;
  if (!at.startsWith('/') && !RegExp('^[A-Za-z]:/').hasMatch(at)) return null;
  final missing = <String>[];
  while (true) {
    try {
      final found = await File(at).resolveSymbolicLinks();
      final real = windows ? found.replaceAll(r'\', '/') : found;
      final whole = [
        real.endsWith('/') ? real.substring(0, real.length - 1) : real,
        ...missing.reversed,
      ].join('/');
      return whole.isEmpty ? '/' : whole;
    } on PathNotFoundException {
      while (at.endsWith('/')) {
        at = at.substring(0, at.length - 1);
      }
      final type = await FileSystemEntity.type(at, followLinks: false);
      final slash = at.lastIndexOf('/');
      if (type != FileSystemEntityType.notFound || slash < 0) return null;
      missing.add(at.substring(slash + 1));
      at = at.substring(0, slash + 1);
    } on FileSystemException {
      return null; // It is there, but not for us.
    }
  }
}

/// Whether [path] is a link itself, wherever it leads.
Future<bool> isLinkAt(String path) async {
  if (HostPlatform.isWeb) return false;
  try {
    return await FileSystemEntity.isLink(path);
  } on FileSystemException {
    return false;
  }
}

/// Whether the link at [path] is one that Windows itself has made for old
/// programs, as `My Music` in Documents. It is hidden, the system's, and nobody
/// may open it.
Future<bool> isWindowsOwnLink(String path) async {
  if (!HostPlatform.isWindows) return false;
  // Hidden, system and link. All bits are set when it cannot be asked.
  const its = 0x2 | 0x4 | 0x400;
  final bits = windowsFileAttributes(path.replaceAll('/', r'\'));
  if (bits == null || bits == 0xFFFFFFFF || bits & its != its) return false;
  try {
    await Directory(path).list().isEmpty;
    return false;
  } on FileSystemException catch (e) {
    return e.osError?.errorCode == 5; // Access is denied.
  }
}

/// Which folder of which disk [path] is, whatever leads there: another one when
/// another disk has the letter, a link leads elsewhere, something is mounted
/// there, or the folder was made anew. Null when that cannot be told.
Future<String?> diskIdentity(String path) async {
  if (HostPlatform.isWindows) return windowsFolderIdentity(path);
  if (!HostPlatform.isLinux &&
      !HostPlatform.isMacOS &&
      !HostPlatform.isAndroid) {
    return null;
  }
  try {
    // Two disks can have the same numbers, but were not made at one moment.
    final form = HostPlatform.isMacOS
        ? const ['-f', '%d:%i:%B']
        : const ['-c', '%d:%i:%W'];
    final said = await Process.run('stat', ['-L', ...form, '--', path]);
    final id = '${said.stdout}'.trim();
    return said.exitCode == 0 && RegExp(r'^\d+:\d+:[1-9]\d*$').hasMatch(id)
        ? id
        : null;
  } catch (_) {
    return null;
  }
}

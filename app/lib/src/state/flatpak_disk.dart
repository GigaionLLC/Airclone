/// How big the real disk is for "Computer" inside a Flatpak.
///
/// The sandbox mounts its own small tmpfs at "/", so rclone's `about` on "/"
/// reports the sandbox (about 7.5 GB here), not the computer's disk. Inside a
/// Flatpak that may reach all host files, the host root filesystem is read
/// through /run/host/etc (a bind mount of the host's /etc) so the number stays
/// right on a machine whose /home is a separate partition. With only some
/// folders allowed there is no honest single number, so no bar is shown.
library;

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../rclone/models/remote.dart';
import 'build_flavor.dart';
import 'host_platform.dart';

/// Host folders that a Flatpak bind-mounts from the host's root filesystem,
/// tried in order.
///
/// `/run/host` itself is a tmpfs and `/home` may be a separate partition, so
/// neither can stand for the computer's disk.
const List<String> flatpakHostDiskProbes = ['/run/host/etc', '/run/host/usr'];

/// Whether [flatpakInfo] grants access to all files on the host.
///
/// `[Context] filesystems=` lists the effective grants; `host` (also with a
/// `:ro` modifier) covers every file. `home` or a single folder is not that.
bool flatpakHostFilesAllowed(String flatpakInfo) {
  var section = '';
  for (final rawLine in flatpakInfo.split('\n')) {
    final line = rawLine.trim();
    if (line.isEmpty || line.startsWith('#') || line.startsWith(';')) continue;
    if (line.startsWith('[') && line.endsWith(']')) {
      section = line.substring(1, line.length - 1).trim();
      continue;
    }
    final eq = line.indexOf('=');
    if (eq <= 0) continue;
    if (section != 'Context') continue;
    if (line.substring(0, eq).trim() != 'filesystems') continue;
    for (final entry in line.substring(eq + 1).split(';')) {
      var value = entry.trim();
      if (value.startsWith('!')) continue; // an explicitly removed grant
      final colon = value.indexOf(':');
      if (colon >= 0) value = value.substring(0, colon);
      if (value == 'host' || value == '/') return true;
    }
  }
  return false;
}

/// The filesystem path `operations/about` should measure for [remote], or null
/// when there is no honest size to show.
///
/// Outside a Flatpak, and for every place except the local root, that is
/// [remote.fs] itself. Inside a Flatpak "/" is the sandbox's tmpfs: with all
/// host files granted the host disk is found through [hostProbes]; with only
/// some folders allowed null means show no bar.
String? diskAboutFsFor({
  required Remote remote,
  required Map<String, String> environment,
  required String flatpakInfo,
  required bool Function(String path) isDirectory,
  List<String> hostProbes = flatpakHostDiskProbes,
}) {
  if (!remote.isDisk || remote.fs != '/') return remote.fs;
  if (!runningInFlatpak(environment)) return remote.fs;
  if (!flatpakHostFilesAllowed(flatpakInfo)) return null;
  for (final path in hostProbes) {
    if (isDirectory(path)) return path;
  }
  return null;
}

/// The process environment, injectable in tests.
final flatpakEnvironmentProvider = Provider<Map<String, String>>(
  (_) => HostPlatform.environment,
);

/// What `/.flatpak-info` says for this process, empty outside a Flatpak or
/// when it cannot be read. Effective permissions cannot change during a run.
final flatpakInfoProvider = Provider<String>((ref) {
  if (HostPlatform.isWeb) return '';
  if (!runningInFlatpak(ref.read(flatpakEnvironmentProvider))) return '';
  try {
    return File('/.flatpak-info').readAsStringSync();
  } catch (_) {
    return '';
  }
});

/// Whether a folder is there, answered without throwing (the OS can refuse).
final flatpakDirectoryProbeProvider = Provider<bool Function(String)>(
  (_) => _directoryExists,
);

bool _directoryExists(String path) {
  try {
    return Directory(path).existsSync();
  } catch (_) {
    return false;
  }
}

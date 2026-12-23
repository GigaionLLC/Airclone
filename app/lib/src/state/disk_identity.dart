import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../native/native_probes.dart';
import 'host_platform.dart';

typedef DiskIdentity = Future<String?> Function(String path);

final diskIdentityProvider = Provider<DiskIdentity>((_) => diskIdentity);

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

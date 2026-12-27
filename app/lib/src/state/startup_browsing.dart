import 'dart:io';

import 'package:airclone_rc/airclone_rc.dart';

import '../rclone/models/remote.dart';
import 'cloud_placeholder.dart';
import 'host_platform.dart';

/// An unresolved saved cloud tab exposes neither the remote nor the path.
const startupCloudFolder = Remote(
  name: 'Cloud folder',
  type: 'startup',
  fs: ':airclone-pending:',
  temporary: true,
);

/// The local preview is for synthetic device locations only. Even a configured
/// rclone remote of type local requires the engine to resolve its backing root.
Future<List<RcloneFile>>? listBeforeEngine(Remote remote, String folder) {
  if (HostPlatform.isWeb ||
      !remote.isLocal ||
      remote.type != 'local' ||
      !isLocalFsRoot(remote.fs)) {
    return null;
  }
  final path = localAbsolutePath(remote, folder);
  return path != null && Directory(path).isAbsolute
      ? _listDirectory(path)
      : null;
}

/// How many entries are asked for at the same time.
const _listAtOnce = 32;

/// The rows rclone will show for the folder too: links are followed, as in
/// [Remote.listFs], and a dead link, a socket or a device is left out.
Future<List<RcloneFile>> _listDirectory(String path) async {
  final all = await Directory(path).list().toList();
  final entries = <RcloneFile>[];
  for (var i = 0; i < all.length; i += _listAtOnce) {
    final some = all.skip(i).take(_listAtOnce);
    entries.addAll((await Future.wait(some.map(_entry))).nonNulls);
  }
  return entries;
}

Future<RcloneFile?> _entry(FileSystemEntity entry) async {
  final stat = await entry.stat();
  final isDir = stat.type == FileSystemEntityType.directory;
  if (!isDir && stat.type != FileSystemEntityType.file) return null;
  final name = entry.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
  return RcloneFile(
    name: name,
    path: name,
    isDir: isDir,
    size: stat.size,
    modTime: stat.modified,
  );
}

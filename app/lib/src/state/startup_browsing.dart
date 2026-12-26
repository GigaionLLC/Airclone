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

Future<List<RcloneFile>> _listDirectory(String path) async {
  final entries = <RcloneFile>[];
  await for (final entry in Directory(path).list()) {
    final stat = await entry.stat();
    final isDir = stat.type == FileSystemEntityType.directory;
    if (!isDir && stat.type != FileSystemEntityType.file) continue;
    final name = entry.uri.pathSegments.lastWhere(
      (segment) => segment.isNotEmpty,
    );
    entries.add(
      RcloneFile(
        name: name,
        path: name,
        isDir: isDir,
        size: isDir ? -1 : stat.size,
        modTime: stat.modified,
      ),
    );
  }
  return entries;
}

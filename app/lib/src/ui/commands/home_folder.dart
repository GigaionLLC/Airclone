/// Places that are folders in the user's own one.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/models/remote.dart';
import '../../state/arranged_layout.dart';
import '../../state/browser_controller.dart';
import '../../state/hidden_files.dart' show isWindowsDisk;
import '../../state/local_locations.dart';
import '../layouts/layout_spec.dart';
import 'more_commands.dart';

/// Where Up goes from the top of a place that is a folder in the user's own one,
/// such as Documents: the folder it is in. Null anywhere else, and in a layout
/// that goes to its start page from there.
(Remote, String)? folderAround(WidgetRef ref, BrowserState s) {
  final remote = s.remote;
  if (remote == null || !remote.isLocal) return null;
  // The selection of the columns can be in the first one while another is open.
  if ((s.columns == null ? s.path : s.selectionFolder).isNotEmpty) return null;
  if (!layoutSpec(ref.read(arrangedLayoutProvider)).upToHomeFolder) {
    return null;
  }
  final home = MoreCommands.homeFolderOf([
    ...ref.read(drivesProvider),
    ...ref.read(userLocationsProvider),
  ]);
  if (home == null) return null;
  // Letters of either case are the same folder on a Windows disk.
  String same(String fs) => isWindowsDisk(remote) ? fs.toLowerCase() : fs;
  if (!home.fs.endsWith('/') ||
      !same(remote.fs).startsWith(same(home.fs)) ||
      remote.fs.length <= home.fs.length) {
    return null;
  }
  final below = remote.fs.substring(home.fs.length);
  final path = below.endsWith('/')
      ? below.substring(0, below.length - 1)
      : below;
  return path.isEmpty ? null : (home, parentOf(path));
}

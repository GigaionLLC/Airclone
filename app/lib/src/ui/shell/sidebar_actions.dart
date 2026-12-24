import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/models/job.dart';
import '../../rclone/models/remote.dart';
import '../../state/browser_controller.dart';
import '../../state/host_platform.dart';
import '../../state/local_locations.dart';
import '../../state/mac_bookmarks.dart';
import '../pane_drag.dart';
import '../paste_action.dart';

/// Opens the native folder picker and adds the chosen folder to Locations. In
/// the sandbox of the Mac App Store it opens at [startIn].
Future<void> addFolderViaPicker(WidgetRef ref, {String? startIn}) async {
  // A sandboxed build MUST take the native panel, not file_selector: the plugin
  // returns a bare path and discards the NSURL carrying the sandbox extension,
  // so there would be nothing left to make a bookmark from and the Location
  // would break at the next launch. See state/mac_bookmarks.dart.
  if (bookmarksRequired) {
    // The panel can stay open longer than the part that asked for it.
    final places = ref.read(userLocationsProvider.notifier);
    final grant = await grantFolder(initialPath: startIn);
    if (grant != null) {
      // Before it is in a list: a click there reads it at once. The Mac side
      // starts only what it has resolved.
      if (await resolveBookmark(grant.bookmark) != null) {
        await startAccess(grant.bookmark);
      }
      places.addFolder(grant.path, bookmark: grant.bookmark);
    }
    return;
  }
  // iOS has no folder picker to open: file_selector implements getDirectoryPath
  // on desktop and Android only, so calling it here throws. There is also
  // nothing for it to pick - the app's Documents directory IS local storage on
  // iOS, and it is already seeded. The + affordance is hidden there; this is the
  // matching guard, not a second line of defence.
  if (HostPlatform.isIOS) return;
  final dir = await getDirectoryPath();
  if (dir != null && dir.isNotEmpty) {
    ref.read(userLocationsProvider.notifier).addFolder(dir);
  }
}

/// Adds any dropped paths that are directories to Locations.
void addDroppedFolders(WidgetRef ref, List<String> paths) {
  // Drag-and-drop carries no grant a sandboxed build can bookmark: the drop
  // plugin hands Dart a Uri, not an NSURL with a sandbox extension. Rather than
  // add a Location that silently cannot be read, MAS takes the picker route
  // only - addFolder refuses a bookmark-less add there anyway, so this is the
  // honest early return rather than a second line of defence.
  if (bookmarksRequired) return;
  final notifier = ref.read(userLocationsProvider.notifier);
  for (final p in paths) {
    if (Directory(p).existsSync()) notifier.addFolder(p);
  }
}

/// Open [r] in the active pane, or clear the pane if it's already showing [r].
void openOrToggleRemote(WidgetRef ref, int active, Remote r) {
  final notifier = ref.read(paneProvider(active).notifier);
  if (ref.read(paneProvider(active)).remote == r) {
    notifier.clear();
  } else {
    notifier.open(r);
  }
}

/// Copies what was dropped on a sidebar row to the root of [dst].
Future<void> copyToRemoteRoot(
  BuildContext context,
  WidgetRef ref,
  PaneDragData data,
  Remote dst,
) async {
  // No-op: dropping a remote's own root items back onto that same remote.
  if (data.remote == dst && data.folders.every((g) => g.parentPath.isEmpty)) {
    return;
  }
  // Conflict-aware, like every other drop target: the core lists the remote
  // root (knownNames: null) to detect same-name collisions and prompt.
  await transferSourcesInto(
    context,
    ref,
    sources: [
      for (final s in dragSources(data))
        if (data.remote != dst || s.parentPath.isNotEmpty) s,
    ],
    destRemote: dst,
    destPath: '',
    type: JobType.copy,
  );
}

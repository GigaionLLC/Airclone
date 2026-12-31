import 'package:airclone_rc/airclone_rc.dart';
import '../rclone/models/remote.dart';
import '../state/browser_controller.dart';
import '../state/cloud_placeholder.dart';
import '../state/thumbnail_disk.dart' show kNotOnDisk;
import '../state/thumbnail_prefs.dart';
import '../state/thumbnail_rule.dart';
import '../state/thumbnail_service.dart';
import 'file_icon.dart';
import 'pane_drag.dart';

/// Builds the [ThumbRequest] for a single file, or null when it isn't
/// thumbnailable (a directory, an unsupported kind, or no engine/remote).
/// Shared by the per-tile builder and "Load all" so both derive the identical
/// URL + cache key. Whether it may be downloaded is for [ThumbRule] to say, which
/// the thumbnail service asks before it reads anything.
ThumbRequest? buildThumbRequest(
  BrowserState state,
  RcloneClient? client,
  RcloneFile f, {
  int size = kThumbPx,

  /// Paths the user has explicitly allowed to hydrate — see
  /// [thumbnailOptInProvider]. Passed in rather than read here so this stays a
  /// plain function the callers can test.
  Set<String> hydrationAllowed = const {},
}) {
  final remote = state.remote;
  if (remote == null || client == null || f.isDir || !isThumbnailable(f)) {
    return null;
  }
  final within = joinPath(state.path, f.name);
  final oref = client.objectRef(remote.fs, within);
  String key(int px) => thumbCacheKey(remote.fs, f.path, f.modTime, f.size, px);
  return ThumbRequest(
    url: oref.url,
    headers: oref.headers,
    cacheKey: key(size),
    twinKey: key(size == kThumbPx ? kLargeThumbPx : kThumbPx),
    cacheSecret: remote.temporary ? kNotOnDisk : remote.name,
    size: size,
    isVideo: isVideoThumbnailable(f),
    source: thumbSourceOf(
      remote,
      within,
      f,
      asked: hydrationAllowed.contains(
        ThumbnailOptIn.keyFor(remote.fs, within),
      ),
    ),
  );
}

/// What the rule needs to know about [f], which is at [path] in [remote].
///
/// Online-only matters most: fetching the bytes of a cloud placeholder silently
/// downloads the whole file from Proton/OneDrive/iCloud "Files On-Demand". See
/// cloud_placeholder.dart.
ThumbSource thumbSourceOf(
  Remote remote,
  String path,
  RcloneFile f, {
  bool asked = false,
}) => ThumbSource(
  place: thumbPlaceOf(remote),
  local: isOnThisMachine(remote),
  video: isVideoThumbnailable(f),
  kind: thumbKindOf(f),
  size: f.size,
  onlineOnly: wouldHydrateOnRead(remote, path, entry: f),
  asked: asked,
);


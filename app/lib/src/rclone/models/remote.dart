import 'package:flutter/foundation.dart';

/// At the end of the name of every remote that Quick Connect opened. It is not
/// seen, and rclone allows it in no name: so such a remote is never mixed up with
/// one of the config, whatever that is called and whenever it is added.
const kTemporaryMark = '\u200b';

/// Whether [fs], or the name of a remote, is one that is gone when Airclone closes.
/// Nothing about it may be written down.
bool isTemporaryFs(String fs) => fs.split(':').first.endsWith(kTemporaryMark);

/// A browsable location: a configured rclone remote, or a synthetic local-disk peer.
///
/// [fs] is the rclone "filesystem" prefix passed to RC calls:
///   - configured remote: `"gdrive:"`
///   - local disk:        an absolute path root like `"C:/"` or `"/"`.
/// Paths within the location are passed as the RC `remote` parameter.
@immutable
class Remote {
  const Remote({
    required this.name,
    required this.type,
    required this.fs,
    this.isLocal = false,
    this.sharesGoogleSignIn = false,
    this.service,
    this.folder = '',
    this.temporary = false,
  });

  /// Config name (no trailing colon), or a label for local disks.
  final String name;

  /// Backend type, e.g. `drive`, `s3`, `local`.
  final String type;

  /// rclone fs prefix (see class doc).
  final String fs;

  /// True for synthetic local-disk peers (not in `rclone.conf`).
  final bool isLocal;

  /// Signed in to Google with rclone's shared client id. Known only of a remote
  /// from `remotesProvider`, and no part of what makes two of them equal.
  final bool sharesGoogleSignIn;

  /// The service it leads to (`serviceIdOf`), for its logo. Known only of a remote
  /// from `remotesProvider` and of a folder that a program such as OneDrive keeps
  /// on this computer, and no part of what makes two of them equal.
  final String? service;

  /// The folder of the side bar it is in, such as `Work/Clients`, as written in the
  /// config (`cloud_folders.dart`). Empty for none, and no part of what makes two
  /// of them equal.
  final String folder;

  /// Opened with Quick Connect: it is in no config, and gone when Airclone closes.
  /// Whatever outlives that has to leave it out. No part of what makes two of them
  /// equal.
  final bool temporary;

  /// The `fs` to LIST this remote with, which is not always [fs] — see
  /// [listFsFor] for why a local listing needs a different one.
  String get listFs => listFsFor(fs: fs, type: type, isLocal: isLocal);

  /// Whether this is a folder of the disk as it is, set up or not. Its listing
  /// shows links as what they lead to.
  bool get isDisk => isLocal || type == 'local';

  /// The `fs` of a disk in which a link is a link, whatever the engine was
  /// started with.
  String get unlinkedFs => listFs.replaceFirst(_copyLinks, 'copy_links=false');

  /// The listing options a browse uses: modtimes yes (the browser shows them),
  /// hashes no (they cost a round trip per file on most backends).
  static const Map<String, Object?> listOpt = {
    'noModTime': false,
    'showHash': false,
  };

  /// The listing options for a check on which names are taken. Some backends
  /// (S3 among them) need a request per file for its time or type, so a check
  /// that asked for them would cost thousands in a big folder.
  static const Map<String, Object?> namesOpt = {
    'noModTime': true,
    'noMimeType': true,
    'showHash': false,
  };

  /// Builds an `operations/list` parameter map for [path] within this remote.
  ///
  /// Kept for callers that send the map themselves; typed callers pass
  /// [listFs] and [listOpt] to `RcApi.operations.list`. Both produce the same
  /// request, which is what the tests on this method check.
  Map<String, dynamic> listParams(String path) => {
    'fs': listFs,
    'remote': path,
    'opt': listOpt,
  };

  @override
  bool operator ==(Object other) =>
      other is Remote && other.name == name && other.fs == fs;

  @override
  int get hashCode => Object.hash(name, fs);
}

/// rclone's `--copy-links` / `-L`, as a backend parameter.
const String _copyLinks = 'copy_links=true';

/// The `fs` to list a location with, which for a local one is NOT [Remote.fs].
///
/// **Why this exists.** rclone's local backend treats any reparse point as a
/// symlink and SKIPS it. On Windows that is not an exotic case: OneDrive's
/// Known Folder Move turns `Desktop`, `Documents` and `Music` into reparse
/// points, and `OneDrive` and `iCloudDrive` are reparse points themselves. All
/// of them are therefore absent from a listing — with no error, no warning and
/// nothing to click, so the app simply appears not to have the folder that
/// Explorer is showing next to it. The same default hides a symlinked folder on
/// macOS and Linux.
///
/// `copy_links` makes the backend follow them, and it is applied to the LISTING
/// ONLY, for two reasons:
///
///  * It is the only call that needs it. Once the folder is visible, every
///    later operation addresses it directly rather than discovering it through
///    its parent, and rclone reads through a reparse point perfectly well when
///    the path points at or into it — verified against 1.75.1 for listing,
///    navigating and copying.
///  * A global `-L` would change what a sync DOES, not merely what a listing
///    shows: symlinks would be copied as their contents everywhere, on every
///    platform. Making a folder visible should not quietly rewrite transfer
///    semantics.
///
/// Returns [fs] unchanged for anything that is not local, and for an fs that
/// already carries parameters, so this cannot double-apply.
@visibleForTesting
String listFsFor({
  required String fs,
  required String type,
  required bool isLocal,
}) {
  if (!isLocal && type != 'local') return fs;
  if (fs.contains(_copyLinks)) return fs;

  // A synthetic local peer's fs is a PATH (`C:/`, `/`), not `name:`. Splitting
  // it on the first colon would take the drive letter for a remote name and
  // produce `C,copy_links=true:/`, so these get the anonymous-backend form.
  if (isLocal) return ':local,$_copyLinks:$fs';

  // A configured `local` remote is `name:` or `name:path`; the parameters go
  // between the name and the colon.
  final colon = fs.indexOf(':');
  if (colon <= 0) return fs;
  return '${fs.substring(0, colon)},$_copyLinks${fs.substring(colon)}';
}

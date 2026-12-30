import 'package:airclone_rc/airclone_rc.dart';

import '../rclone/models/remote.dart';
import 'browse_listing.dart';

/// What is in [folder] on [fs], as a pane asks for it.
///
/// With [remote] this uses the fast browse listing (no per-file metadata
/// request for dates/types on S3-like backends, and no 30-second RPC limit).
Future<List<RcloneFile>> listFolder(
  RcloneClient client,
  String fs,
  String folder, {
  Remote? remote,
}) {
  if (remote != null) {
    return FolderListJob(
      client: client,
      remote: remote,
      folder: folder,
      fs: usesServerDates(remote)
          ? withFsOverride(fs, 'override.use_server_modtime', 'true')
          : fs,
      opt: browseListOpt(),
    ).run();
  }
  return RcApi(client).operations.list(fs, folder, opt: Remote.listOpt);
}

/// The names in [folder] only, which some services tell much faster.
Future<List<RcloneFile>> listNames(
  RcloneClient client,
  String fs,
  String folder,
) => RcApi(client).operations.list(fs, folder, opt: Remote.namesOpt);

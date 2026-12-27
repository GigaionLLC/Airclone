import 'package:airclone_rc/airclone_rc.dart';

import '../rclone/models/remote.dart';

/// What is in [folder] on [fs], as a pane asks for it.
Future<List<RcloneFile>> listFolder(
  RcloneClient client,
  String fs,
  String folder,
) => RcApi(client).operations.list(fs, folder, opt: Remote.listOpt);

/// The names in [folder] only, which some services tell much faster.
Future<List<RcloneFile>> listNames(
  RcloneClient client,
  String fs,
  String folder,
) => RcApi(client).operations.list(fs, folder, opt: Remote.namesOpt);

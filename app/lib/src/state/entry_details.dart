import 'package:airclone_rc/airclone_rc.dart';

import 'remote_about.dart';

/// [features] are the engine's names for what the remote can do.
typedef EntryDetails = ({
  RcloneFile entry,
  List<String> features,
  RemoteAbout? quota,
});

/// What is known of [path] on [fs], or null when there is nothing. The top of a
/// remote is a folder without a name. [withQuota] asks how full it is too, which
/// is one more question to the service.
Future<EntryDetails?> detailsOf(
  RcloneClient client,
  String fs,
  String path, {
  bool withQuota = false,
}) async {
  final ops = RcApi(client).operations;
  final entry = path.isEmpty
      ? const RcloneFile(name: '', path: '', isDir: true)
      : await ops.stat(fs, path);
  if (entry == null) return null;
  final can = (await ops.fsInfo(fs))['Features'];
  RemoteAbout? quota;
  if (withQuota && can is Map && can['About'] == true) {
    try {
      final said = await ops.about(fs);
      int? n(String key) =>
          said[key] is num ? (said[key] as num).toInt() : null;
      quota = RemoteAbout(total: n('total'), used: n('used'), free: n('free'));
    } on RcloneException {
      // It does not say.
    }
  }
  return (
    entry: entry,
    features: [
      if (can is Map)
        for (final e in can.entries)
          if (e.value == true) '${e.key}',
    ]..sort(),
    quota: quota,
  );
}

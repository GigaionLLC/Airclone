/// Copies kept by builds whose names carried no time (`report.replaced.pdf`).
///
/// A Sync that keeps replaced files finds them in the destination only, takes
/// them for files to delete, and renames them once more. They are then no longer
/// known as versions of their file. So each of them is left out by its path.
library;

import 'package:airclone_rc/airclone_rc.dart';

import 'backup_retention.dart';
import 'transfer_options.dart';

/// [filter] of a run of [o] from [src] to [dst], which also leaves alone the old
/// copies in [dst]. A file the source has too is not one: somebody gave it that
/// name, and it is synced.
Future<Map<String, dynamic>?> sparingOldCopies(
  RcloneClient client,
  TransferOptions o,
  String src,
  String dst,
  Map<String, dynamic>? filter,
) async {
  if (o.mode != TransferMode.sync || !o.keepReplaced) return filter;
  Future<List<String>> marked(String fs) async {
    final out = await client.rpc('operations/list', {
      'fs': fs,
      'remote': '',
      'opt': {
        'recurse': true,
        'filesOnly': true,
        'noModTime': true,
        'noMimeType': true,
      },
      '_filter': {
        'IncludeRule': ['*.replaced', '*.replaced.*'],
      },
    });
    return [
      for (final e in (out['list'] as List<Object?>).whereType<Map>())
        e['Path'] as String,
    ];
  }

  final List<String> there;
  try {
    there = await marked(dst);
  } on RcloneException catch (e) {
    // Nothing was ever kept in a folder that is not there.
    if (e.message.contains('directory not found')) return filter;
    rethrow;
  }
  final old = [
    for (final path in there)
      if (isReplacedVersion(path.split('/').last) &&
          replacedAt(path.split('/').last) == null)
        path,
  ];
  if (old.isEmpty) return filter;
  // Whatever the case: a destination may not tell two cases apart.
  final ofSource = {for (final p in await marked(src)) p.toLowerCase()};
  return filterLeavingOutFiles(filter, [
    for (final path in old)
      if (!ofSource.contains(path.toLowerCase())) path,
  ]);
}

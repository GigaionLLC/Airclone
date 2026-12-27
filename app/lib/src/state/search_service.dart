import 'package:airclone_rc/airclone_rc.dart';

import 'pane_search.dart';

/// [hits] are the best ones first. [truncated] says that not everything was
/// looked at.
typedef SearchAnswer = ({List<SearchHit> hits, int scanned, bool truncated});

/// The search of a pane in all folders below [folder], without a pane. Null when
/// [job] was cancelled.
Future<SearchAnswer?> searchBelow(
  RcloneClient client,
  String fs,
  String folder,
  String query, {
  required SearchJob job,
  int cap = kSearchScanCap,
}) async {
  final files = await scanRecursive(client, fs, folder, job: job);
  if (files == null) return null;
  final (all, missing) = hitsFromListing(files, folder, cap: cap);
  return (hits: matchHits(all, query), scanned: all.length, truncated: missing);
}

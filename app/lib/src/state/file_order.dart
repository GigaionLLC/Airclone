/// The order of files in the views that all have to agree on it, such as a list
/// and the columns of the same folder.
library;

import 'package:airclone_rc/airclone_rc.dart';

import '../ui/column_header.dart' show SortKey;
import 'explorer_view.dart' show explorerOrder;

/// [files] in order: folders first, and names the way people count. What is not
/// known, a date or a size, comes last whichever way it runs.
List<RcloneFile> fileOrder(
  List<RcloneFile> files, {
  required SortKey key,
  required bool ascending,
  int? Function(RcloneFile)? folderBytes,
}) {
  final rows = explorerOrder(
    files,
    key: key,
    ascending: ascending,
    byType: key == SortKey.type ? ascending : null,
    folderBytes: folderBytes,
  );
  if (key != SortKey.size) return rows;
  bool unknown(RcloneFile f) => !f.isDir && f.size < 0;
  return [...rows.where((f) => !unknown(f)), ...rows.where(unknown)];
}

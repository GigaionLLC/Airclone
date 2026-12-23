import 'package:airclone_rc/airclone_rc.dart';

import 'format.dart';

/// The total size of a set of items, which knows when it is incomplete.
///
/// Listings give folders no size, and some files have none either (an online
/// document has no length until it is exported). Adding those up as zero shows
/// a total that is quietly too small, or "0 B" for a selection of folders, so
/// every total the user reads goes through here instead of a bare sum.
class SizeTotal {
  const SizeTotal({
    this.bytes = 0,
    this.unknownFiles = 0,
    this.unknownFolders = 0,
  });

  /// The total of [entries]. A folder always counts as unknown: whatever size
  /// a listing puts on one is not the size of what is inside it.
  factory SizeTotal.ofFiles(Iterable<RcloneFile> entries) {
    var bytes = 0, files = 0, folders = 0;
    for (final e in entries) {
      if (e.isDir) {
        folders++;
      } else if (e.size < 0) {
        files++;
      } else {
        bytes += e.size;
      }
    }
    return SizeTotal(
      bytes: bytes,
      unknownFiles: files,
      unknownFolders: folders,
    );
  }

  /// The total of file [sizes], where a negative size means unknown.
  factory SizeTotal.ofSizes(Iterable<int> sizes) {
    var bytes = 0, files = 0;
    for (final s in sizes) {
      s < 0 ? files++ : bytes += s;
    }
    return SizeTotal(bytes: bytes, unknownFiles: files);
  }

  /// One folder after it was measured: [sizeless] files in it had no size, and
  /// negative [bytes] means the engine could not measure it at all.
  factory SizeTotal.measured(int bytes, {int sizeless = 0}) => bytes < 0
      ? const SizeTotal(unknownFolders: 1)
      : SizeTotal(bytes: bytes, unknownFiles: sizeless);

  /// Several totals added together.
  factory SizeTotal.sum(Iterable<SizeTotal> totals) => totals.fold(
    const SizeTotal(),
    (a, b) => SizeTotal(
      bytes: a.bytes + b.bytes,
      unknownFiles: a.unknownFiles + b.unknownFiles,
      unknownFolders: a.unknownFolders + b.unknownFolders,
    ),
  );

  /// What the items with a known size add up to.
  final int bytes;
  final int unknownFiles;
  final int unknownFolders;

  bool get isComplete => unknownFiles == 0 && unknownFolders == 0;

  /// "12 MB", "at least 12 MB" when something is missing from it, or null when
  /// nothing useful is known (never a misleading "0 B").
  String? get label {
    if (isComplete) return humanSize(bytes);
    return bytes > 0 ? 'at least ${humanSize(bytes)}' : null;
  }

  /// What [label] leaves out, such as "Not counting 2 folders and 1 file of
  /// unknown size"; null when nothing is left out.
  String? get missing {
    if (isComplete) return null;
    return 'Not counting ${[if (unknownFolders > 0) unknownFolders == 1 ? '1 folder' : '$unknownFolders folders', if (unknownFiles > 0) unknownFiles == 1 ? '1 file of unknown size' : '$unknownFiles files of unknown size'].join(' and ')}';
  }
}

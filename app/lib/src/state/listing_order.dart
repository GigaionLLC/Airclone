/// The order a pane keeps the files of a folder in. The rows on screen, a range
/// of them, Select all and the file after a deleted one all follow it, so there
/// is one place that decides it.
library;

import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../ui/column_header.dart' show SortKey, compareRcloneFiles;
import '../ui/file_icon.dart' show isGalleryMedia;
import 'app_layout.dart';
import 'arranged_layout.dart';
import 'explorer_view.dart' show explorerOrder;
import 'linux_options.dart';

/// What the order of a layout is made of, beside the column sorted by.
@immutable
class ListingOrder {
  const ListingOrder({this.foldersFirst = true}) : _own = true;

  /// The one of every layout that says nothing else: folders first, then the
  /// column. Explorer's files are put in its own order when they are drawn.
  const ListingOrder.classic() : foldersFirst = true, _own = false;

  final bool foldersFirst;

  /// Names the way people count, hidden items last, and so is what the remote
  /// does not say.
  final bool _own;

  /// [files] in this order, and [files] itself when they are in it already:
  /// what goes by the list then has nothing to do again.
  List<RcloneFile> of(
    List<RcloneFile> files, {
    required SortKey key,
    required bool ascending,
    required bool Function(RcloneFile file) isHidden,
    int? Function(RcloneFile)? folderBytes,
  }) {
    final rows = _sorted(
      files,
      key: key,
      ascending: ascending,
      isHidden: isHidden,
      folderBytes: folderBytes,
    );
    for (var i = 0; i < rows.length; i++) {
      if (!identical(rows[i], files[i])) return rows;
    }
    return files;
  }

  List<RcloneFile> _sorted(
    List<RcloneFile> files, {
    required SortKey key,
    required bool ascending,
    required bool Function(RcloneFile file) isHidden,
    int? Function(RcloneFile)? folderBytes,
  }) => _own
      ? explorerOrder(
          files,
          key: key,
          ascending: ascending,
          foldersFirst: foldersFirst,
          unknownLast: true,
          isLast: isHidden,
          folderBytes: folderBytes,
        )
      : ([...files]..sort(
          (a, b) => compareRcloneFiles(
            a,
            b,
            key,
            ascending,
            folderBytes: folderBytes,
          ),
        ));

  @override
  bool operator ==(Object other) =>
      other is ListingOrder &&
      other.foldersFirst == foldersFirst &&
      other._own == _own;

  @override
  int get hashCode => Object.hash(foldersFirst, _own);
}

/// The photos and videos among [files] as the media gallery shows them: by the
/// day they were changed, newest day first and an unknown one last. Within a day
/// they keep the order of [files].
List<({DateTime? day, List<RcloneFile> files})> galleryDays(
  Iterable<RcloneFile> files,
) {
  final days = <DateTime, List<RcloneFile>>{};
  final unknown = <RcloneFile>[];
  for (final f in files.where(isGalleryMedia)) {
    final t = f.modTime?.toLocal();
    (t == null ? unknown : days[DateTime(t.year, t.month, t.day)] ??= []).add(
      f,
    );
  }
  return [
    for (final day in days.keys.toList()..sort((a, b) => b.compareTo(a)))
      (day: day, files: days[day]!),
    if (unknown.isNotEmpty) (day: null, files: unknown),
  ];
}

/// [galleryDays] in one list, for stepping from one to the next.
List<RcloneFile> galleryOrder(Iterable<RcloneFile> files) => [
  for (final d in galleryDays(files)) ...d.files,
];

final listingOrderProvider = Provider<ListingOrder>(
  (ref) => ref.watch(arrangedLayoutProvider) == AppLayout.linux
      ? ListingOrder(
          foldersFirst: ref.watch(
            linuxOptionsProvider.select((o) => o.foldersFirst),
          ),
        )
      : const ListingOrder.classic(),
);

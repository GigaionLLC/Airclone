/// The clouds of a side bar in their folders, as rows from the top down. Every
/// style draws the same rows.
library;

import '../../state/display_name.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/models/remote.dart';
import '../../state/cloud_folders.dart';
import '../../state/remotes_provider.dart';
import '../../state/side_bar_order.dart';
import 'places.dart';
import 'side_list.dart' show KitGap, kitGapAt;

/// A cloud, or a folder with clouds in it.
@immutable
class CloudRow {
  const CloudRow({
    this.place,
    this.folder = '',
    required this.parent,
    required this.depth,
    this.clouds = const [],
    this.empty = false,
    this.open = false,
    this.above,
    this.below,
  });

  /// Null for a folder.
  final KitPlace? place;

  /// The folder that this is; empty for a cloud.
  final String folder;

  /// The folder it is in; empty at the top.
  final String parent;

  /// 0 at the top.
  final int depth;

  /// The clouds in this folder and the ones below it.
  final List<KitPlace> clouds;

  /// There is nothing in this folder, not even another one.
  final bool empty;
  final bool open;

  /// Where something dropped at its edges goes.
  final KitGap? above;
  final KitGap? below;

  bool get isFolder => place == null;
  String get name => place?.label ?? cloudFolderName(folder);

  /// Whether the folder at [address] (`placeKey`) is out of sight in this folder.
  bool hides(String address) =>
      isFolder && !open && clouds.any((p) => placeIsWithin(address, p.address));

  /// `3 clouds`, for below its name.
  String get says => switch (clouds.length) {
    0 => 'Empty',
    1 => '1 cloud',
    final n => '$n clouds',
  };

  String get key => place?.address ?? cloudFolderKey(folder);
}

/// [clouds] in the [folders] they are in. Until the user moved something the
/// folders come first, by name. [unfolded]: as if none were folded; [forNow]:
/// as if these were not.
List<CloudRow> cloudRowsOf(
  List<KitPlace> clouds,
  CloudFolders folders,
  SideBarOrder order, {
  bool unfolded = false,
  Set<String> forNow = const {},
}) {
  String of(KitPlace p) => folders.of(p.remote.name, p.remote.folder);
  final all = {
    for (final f in folders.made) ...cloudFolderPath(f),
    for (final p in clouds) ...cloudFolderPath(of(p)),
  }.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

  final rows = <CloudRow>[];
  void add(String parent, int depth) {
    final here = order.sort<(String, KitPlace?)>(SideBarList.clouds, [
      for (final f in all)
        if (cloudFolderAbove(f) == parent) (cloudFolderKey(f), null),
      for (final p in clouds)
        if (of(p) == parent) (p.address, p),
    ], (e) => e.$1);
    KitGap gap(int at) => (
      list: SideBarList.clouds,
      before: at < here.length ? here[at].$1 : null,
      into: parent,
    );
    for (final (i, (key, place)) in here.indexed) {
      if (place != null) {
        rows.add(
          CloudRow(
            place: place,
            parent: parent,
            depth: depth,
            above: gap(i),
            below: gap(i + 1),
          ),
        );
        continue;
      }
      final folder = key.substring('folder:'.length);
      final open =
          unfolded ||
          forNow.contains(folder) ||
          !folders.folded.contains(folder);
      final at = rows.length;
      if (open) add(folder, depth + 1);
      rows.insert(
        at,
        CloudRow(
          folder: folder,
          parent: parent,
          depth: depth,
          clouds: [
            for (final p in clouds)
              if (cloudFolderWithin(of(p), folder)) p,
          ],
          empty:
              !all.any((f) => cloudFolderAbove(f) == folder) &&
              !clouds.any((p) => of(p) == folder),
          open: open,
          above: gap(i),
          // Under an open one is what is in it.
          below: open && rows.length > at ? rows[at].above : gap(i + 1),
        ),
      );
    }
  }

  add('', 0);
  return rows;
}

/// [places] without folders, for a list that has none. Without a [list] they
/// have no order of their own.
List<CloudRow> placeRowsOf(SideBarList? list, List<KitPlace> places) => [
  for (final (i, p) in places.indexed)
    CloudRow(
      place: p,
      parent: '',
      depth: 0,
      above: list == null ? null : kitGapAt(list, places, i),
      below: list == null ? null : kitGapAt(list, places, i + 1),
    ),
];

/// The servers of Quick Connect, above the others: they are in no folder and have no
/// order of their own.
List<CloudRow> quickRows(List<Remote> remotes) => placeRowsOf(null, [
  for (final r in remotes)
    if (r.temporary)
      KitPlace(
        kind: KitPlaceKind.remote,
        remote: r,
        label: displayName(r.name),
      ),
]);

/// Folds [row], or unfolds it.
void foldCloudRow(WidgetRef ref, CloudRow row, {bool? open}) {
  ref
      .read(cloudFoldersOpenForNowProvider.notifier)
      .update((all) => all.difference({row.folder}));
  ref
      .read(cloudFoldersProvider.notifier)
      .fold(row.folder, !(open ?? !row.open));
}

/// All rows there are now, also those in folded folders.
List<CloudRow> cloudRowsRead(WidgetRef ref) => cloudRowsOf(
  [
    for (final r in savedOnly(ref.read(remotesProvider).valueOrNull))
      if (!r.isLocal)
        KitPlace(
          kind: KitPlaceKind.remote,
          remote: r,
          label: displayName(r.name),
        ),
  ],
  ref.read(cloudFoldersProvider),
  ref.read(sideBarOrderProvider),
  unfolded: true,
);

/// Every folder there is, from the top down.
List<String> cloudFolders(WidgetRef ref) => [
  for (final r in cloudRowsRead(ref))
    if (r.isFolder) r.folder,
];

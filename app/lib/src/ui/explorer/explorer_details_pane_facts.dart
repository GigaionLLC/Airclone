/// What the details pane says, worked out without any widgets.
library;

import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart'
    show AsyncValue, AsyncValueX;

import '../../rclone/models/remote.dart';
import '../../state/browser_controller.dart';
import '../../state/file_type_label.dart';
import '../../state/remote_about.dart';
import '../commands/entry_target.dart';
import '../file_icon.dart' show FileKind, kindOf;
import '../format.dart';
import '../size_total.dart';
import 'explorer_icons.dart' show explorerServiceName;
import 'explorer_nav_pane_place.dart' show ExplorerPlace, ExplorerPlaceKind;
import 'explorer_nav_row_path.dart';

/// [isPath]: may lose its middle, and shows whole in a tooltip.
@immutable
class ExplorerFact {
  const ExplorerFact(this.label, this.value, {this.isPath = false, this.note});
  final String label;
  final String value;
  final bool isPath;

  /// A line under the value, such as what a total leaves out.
  final String? note;

  @override
  String toString() => '$label: $value${note == null ? '' : ' ($note)'}';
}

/// Items of one kind in a selection, with one of them for the icon.
typedef ExplorerKindCount = ({String label, RcloneFile sample, int count});

@immutable
class ExplorerDetails {
  const ExplorerDetails({
    required this.title,
    this.facts = const [],
    this.kinds = const [],
    this.art = const [],
    this.place,
    this.measures,
  });

  final String title;
  final List<ExplorerFact> facts;

  /// What a mixed selection is made of, the most common kind first.
  final List<ExplorerKindCount> kinds;

  /// What the picture shows: one entry, or the first few of several. Empty for
  /// a place and for This PC.
  final List<EntryLoc> art;

  /// The drive, remote or pinned folder this is about.
  final ExplorerPlace? place;

  /// The one folder this is about, whose size can be asked for.
  final ({Remote remote, String path})? measures;
}

/// `12,345`.
String explorerGrouped(int n) =>
    '$n'.replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',');

String explorerCount(int n, String one) =>
    '${explorerGrouped(n)} ${n == 1 ? one : '${one}s'}';

String _kindLabel(FileKind kind) => switch (kind) {
  FileKind.folder => 'Folders',
  FileKind.image => 'Pictures',
  FileKind.video => 'Videos',
  FileKind.audio => 'Music',
  FileKind.pdf || FileKind.document => 'Documents',
  FileKind.archive => 'Archives',
  FileKind.code => 'Code',
  FileKind.generic => 'Other files',
};

/// The remote something is on, and what kind of remote that is.
ExplorerFact _storedOn(Remote remote) {
  if (remote.isLocal) return const ExplorerFact('Stored on', 'This PC');
  final service = explorerServiceName(remote.type);
  return ExplorerFact(
    'Stored on',
    service == remote.name ? service : '${remote.name} ($service)',
  );
}

ExplorerFact _location(Remote remote, String path) =>
    ExplorerFact('Location', explorerAddress(remote, path), isPath: true);

/// How full a drive or remote is, as far as it says.
List<ExplorerFact> explorerSpaceFacts(AsyncValue<RemoteAbout?> about) {
  if (!about.hasValue && about.isLoading) {
    return const [ExplorerFact('Space', 'Checking...')];
  }
  final a = about.valueOrNull;
  final total = a?.total;
  final free =
      a?.free ?? (total != null && a?.used != null ? total - a!.used! : null);
  final used = a?.used ?? (total != null && free != null ? total - free : null);
  final share = total != null && total > 0 && used != null
      ? ' (${(used * 100 / total).round().clamp(0, 100)}%)'
      : '';
  final facts = [
    if (used != null && used >= 0)
      ExplorerFact('Space used', '${humanSize(used)}$share'),
    if (free != null && free >= 0) ExplorerFact('Space free', humanSize(free)),
    if (total != null && total > 0)
      ExplorerFact('Total size', humanSize(total)),
  ];
  return facts.isEmpty ? const [ExplorerFact('Space', 'Not reported')] : facts;
}

/// A drive, remote or folder that is selected on This PC.
ExplorerDetails explorerPlaceDetails(
  ExplorerPlace place, {
  required AsyncValue<RemoteAbout?> about,
}) {
  final whole =
      place.kind == ExplorerPlaceKind.drive ||
      place.kind == ExplorerPlaceKind.remote;
  return ExplorerDetails(
    title: place.label,
    place: place,
    facts: [
      ExplorerFact('Type', switch (place.kind) {
        ExplorerPlaceKind.drive => 'Local disk',
        ExplorerPlaceKind.remote => explorerServiceName(place.remote.type),
        _ => 'File folder',
      }),
      if (whole) ...explorerSpaceFacts(about),
      if (!whole || place.remote.isLocal) _location(place.remote, place.path),
      if (place.kind != ExplorerPlaceKind.remote) _storedOn(place.remote),
    ],
    measures: whole ? null : (remote: place.remote, path: place.path),
  );
}

/// This PC with nothing selected.
ExplorerDetails explorerPcDetails({
  required int folders,
  required int drives,
  required int? remotes,
}) => ExplorerDetails(
  title: kExplorerHome,
  facts: [
    ExplorerFact('Folders', '$folders'),
    ExplorerFact('Drives', '$drives'),
    if (remotes != null) ExplorerFact('Remotes', '$remotes'),
  ],
);

/// What [picked] are, or the open folder of [s] when nothing is.
///
/// [date] writes a date, [onlineOnly] says whether the content of an entry is not
/// on this device, and [about] is how full the remote is, for its top level.
ExplorerDetails explorerFolderDetails(
  BrowserState s,
  List<EntryLoc> picked, {
  required String Function(DateTime) date,
  required bool Function(EntryLoc) onlineOnly,
  required AsyncValue<RemoteAbout?>? about,
  ExplorerPlace? place,
}) {
  final remote = s.remote!;
  if (picked case [final one]) {
    final f = one.file;
    return ExplorerDetails(
      title: f.name,
      art: picked,
      measures: f.isDir ? (remote: remote, path: one.path) : null,
      facts: [
        ExplorerFact('Type', fileTypeLabel(f)),
        if (!f.isDir)
          ExplorerFact('Size', f.size < 0 ? 'Unknown' : humanSize(f.size)),
        ExplorerFact(
          'Date modified',
          f.modTime == null ? 'Unknown' : date(f.modTime!),
        ),
        _location(remote, one.parentPath),
        _storedOn(remote),
        if (onlineOnly(one)) const ExplorerFact('Available', 'Online only'),
      ],
    );
  }
  if (picked.isNotEmpty) return _several(remote, picked);

  final top = s.path.isEmpty;
  // Without rows it is not known what is in there.
  final waiting = s.entries.isNotEmpty
      ? null
      : s.loading
      ? 'Loading...'
      : s.error != null
      ? 'Not loaded'
      : null;
  final folders = s.entries.where((e) => e.isDir).length;
  final all = s.entries.length;
  return ExplorerDetails(
    title: top ? remote.name : s.path.split('/').last,
    place: top ? place : null,
    measures: waiting == 'Not loaded' ? null : (remote: remote, path: s.path),
    facts: [
      ExplorerFact(
        'Type',
        !top || place?.kind == ExplorerPlaceKind.location
            ? 'File folder'
            : remote.isLocal
            ? 'Local disk'
            : explorerServiceName(remote.type),
      ),
      ExplorerFact(
        'Items',
        waiting ?? explorerGrouped(all),
        note: s.hiddenUndecryptable > 0
            ? 'Not counting ${explorerCount(s.hiddenUndecryptable, 'name')} '
                  'that could not be decrypted'
            : s.isStale
            ? 'May be out of date'
            : null,
      ),
      if (folders > 0 && folders < all) ...[
        ExplorerFact('Folders', explorerGrouped(folders)),
        ExplorerFact('Files', explorerGrouped(all - folders)),
      ],
      if (about != null) ...explorerSpaceFacts(about),
      if (!top)
        _location(remote, parentOf(s.path))
      else if (remote.isLocal)
        _location(remote, ''),
      if (!top || remote.isLocal) _storedOn(remote),
    ],
  );
}

ExplorerDetails _several(Remote remote, List<EntryLoc> picked) {
  final files = [for (final p in picked) p.file];
  final counts = <String, (RcloneFile, int)>{};
  for (final f in files) {
    final label = _kindLabel(kindOf(f));
    final (sample, n) = counts[label] ?? (f, 0);
    counts[label] = (sample, n + 1);
  }
  final kinds = [
    for (final MapEntry(:key, value: (sample, count)) in counts.entries)
      (label: key, sample: sample, count: count),
  ]..sort((a, b) => b.count.compareTo(a.count));
  final total = SizeTotal.ofFiles(files);
  final parents = {for (final p in picked) p.parentPath};
  return ExplorerDetails(
    title: '${explorerCount(files.length, 'item')} selected',
    art: picked.take(3).toList(),
    kinds: kinds,
    facts: [
      ExplorerFact('Total size', total.label ?? 'Unknown', note: total.missing),
      if (parents.length == 1)
        _location(remote, parents.single)
      else
        ExplorerFact('Location', explorerCount(parents.length, 'folder')),
      _storedOn(remote),
    ],
  );
}

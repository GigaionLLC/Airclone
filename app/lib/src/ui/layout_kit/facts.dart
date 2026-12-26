/// What is known of a selection, a folder or a place, as lines for a details
/// pane or an info window. Worked out without any widgets.
library;

import '../../state/display_name.dart';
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
import 'address.dart';
import 'places.dart' show KitPlace, KitPlaceKind;
import 'service_name.dart';

/// [isPath]: may lose its middle, and shows whole in a tooltip.
@immutable
class KitFact {
  const KitFact(this.label, this.value, {this.isPath = false, this.note});
  final String label;
  final String value;
  final bool isPath;

  /// A line under the value, such as what a total leaves out.
  final String? note;

  @override
  String toString() => '$label: $value${note == null ? '' : ' ($note)'}';
}

/// Items of one kind in a selection, with one of them for the icon.
typedef KitKindCount = ({String label, RcloneFile sample, int count});

@immutable
class KitDetails {
  const KitDetails({
    required this.title,
    this.facts = const [],
    this.kinds = const [],
    this.art = const [],
    this.place,
    this.measures,
  });

  final String title;
  final List<KitFact> facts;

  /// What a mixed selection is made of, the most common kind first.
  final List<KitKindCount> kinds;

  /// What the picture shows: one entry, or the first few of several. Empty for
  /// a place and for the start page.
  final List<EntryLoc> art;

  /// The drive, remote or pinned folder this is about.
  final KitPlace? place;

  /// The one folder this is about, whose size can be asked for.
  final ({Remote remote, String path})? measures;
}

/// `12,345`.
String groupDigits(int n) =>
    '$n'.replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',');

String countOf(int n, String one) =>
    '${groupDigits(n)} ${n == 1 ? one : '${one}s'}';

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

/// The remote something is on, and what kind of remote that is. [home] is what
/// the layout calls this computer.
KitFact _storedOn(Remote remote, String home) {
  if (remote.isLocal) return KitFact('Stored on', home);
  final service = serviceName(remote.type);
  return KitFact(
    'Stored on',
    service == remote.name ? service : '${displayName(remote.name)} ($service)',
  );
}

KitFact _location(Remote remote, String path) =>
    KitFact('Location', addressOf(remote, path), isPath: true);

/// How full a drive or remote is, as far as it says.
List<KitFact> spaceFacts(AsyncValue<RemoteAbout?> about) {
  if (!about.hasValue && about.isLoading) {
    return const [KitFact('Space', 'Checking...')];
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
      KitFact('Space used', '${humanSize(used)}$share'),
    if (free != null && free >= 0) KitFact('Space free', humanSize(free)),
    if (total != null && total > 0) KitFact('Total size', humanSize(total)),
  ];
  return facts.isEmpty ? const [KitFact('Space', 'Not reported')] : facts;
}

/// A drive, remote or folder that is selected on the start page.
KitDetails placeDetails(
  KitPlace place, {
  required AsyncValue<RemoteAbout?> about,
  required String home,
}) {
  final whole =
      place.kind == KitPlaceKind.drive || place.kind == KitPlaceKind.remote;
  return KitDetails(
    title: place.label,
    place: place,
    facts: [
      KitFact('Type', switch (place.kind) {
        KitPlaceKind.drive => 'Local disk',
        KitPlaceKind.remote => serviceName(place.remote.type),
        _ => 'File folder',
      }),
      if (whole) ...spaceFacts(about),
      if (!whole || place.remote.isLocal) _location(place.remote, place.path),
      if (place.kind != KitPlaceKind.remote) _storedOn(place.remote, home),
    ],
    measures: whole ? null : (remote: place.remote, path: place.path),
  );
}

/// The start page, which the layout calls [home], with nothing selected.
KitDetails homeDetails(
  String home, {
  required int folders,
  required int drives,
  required int? remotes,
}) => KitDetails(
  title: home,
  facts: [
    KitFact('Folders', '$folders'),
    KitFact('Drives', '$drives'),
    if (remotes != null) KitFact('Remotes', '$remotes'),
  ],
);

/// What [picked] are, or the open folder of [s] when nothing is.
///
/// [date] writes a date, [onlineOnly] says whether the content of an entry is not
/// on this device, and [about] is how full the remote is, for its top level.
/// [name] is what the layout shows of a name, which is all of it when null.
KitDetails folderDetails(
  BrowserState s,
  List<EntryLoc> picked, {
  required String Function(DateTime) date,
  required bool Function(EntryLoc) onlineOnly,
  required AsyncValue<RemoteAbout?>? about,
  required String home,
  KitPlace? place,
  String Function(RcloneFile file)? name,
}) {
  final remote = s.remote!;
  if (picked case [final one]) {
    final f = one.file;
    return KitDetails(
      title: displayName(name?.call(f) ?? f.name),
      art: picked,
      measures: f.isDir ? (remote: remote, path: one.path) : null,
      facts: [
        KitFact('Type', fileTypeLabel(f)),
        if (!f.isDir)
          KitFact('Size', f.size < 0 ? 'Unknown' : humanSize(f.size)),
        KitFact(
          'Date modified',
          f.modTime == null ? 'Unknown' : date(f.modTime!),
        ),
        _location(remote, one.parentPath),
        _storedOn(remote, home),
        if (onlineOnly(one)) const KitFact('Available', 'Online only'),
      ],
    );
  }
  if (picked.isNotEmpty) return _several(remote, picked, home);

  final at = s.openFolder;
  final top = at.isEmpty;
  // Without rows it is not known what is in there.
  final waiting = s.openEntries.isNotEmpty
      ? null
      : s.openLoading
      ? 'Loading...'
      : s.openError != null
      ? 'Not loaded'
      : null;
  final shown = s.shownIn(at, s.openEntries);
  final hidden = s.leftOutIn(at);
  final folders = shown.where((e) => e.isDir).length;
  final all = shown.length;
  return KitDetails(
    title: top ? remote.name : at.split('/').last,
    place: top ? place : null,
    measures: waiting == 'Not loaded' ? null : (remote: remote, path: at),
    facts: [
      KitFact(
        'Type',
        !top || place?.kind == KitPlaceKind.location
            ? 'File folder'
            : remote.isLocal
            ? 'Local disk'
            : serviceName(remote.type),
      ),
      KitFact(
        'Items',
        waiting ??
            (hidden == 0
                ? groupDigits(all)
                : '${groupDigits(all)} (${groupDigits(hidden)} hidden)'),
        note: s.hiddenUndecryptable > 0 && at == s.path
            ? 'Not counting ${countOf(s.hiddenUndecryptable, 'name')} '
                  'that could not be decrypted'
            : s.openError != null && all > 0
            ? 'May be out of date'
            : null,
      ),
      if (folders > 0 && folders < all) ...[
        KitFact('Folders', groupDigits(folders)),
        KitFact('Files', groupDigits(all - folders)),
      ],
      if (about != null) ...spaceFacts(about),
      if (!top)
        _location(remote, parentOf(at))
      else if (remote.isLocal)
        _location(remote, ''),
      if (!top || remote.isLocal) _storedOn(remote, home),
    ],
  );
}

KitDetails _several(Remote remote, List<EntryLoc> picked, String home) {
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
  return KitDetails(
    title: '${countOf(files.length, 'item')} selected',
    art: picked.take(3).toList(),
    kinds: kinds,
    facts: [
      KitFact('Total size', total.label ?? 'Unknown', note: total.missing),
      if (parents.length == 1)
        _location(remote, parents.single)
      else
        KitFact('Location', countOf(parents.length, 'folder')),
      _storedOn(remote, home),
    ],
  );
}

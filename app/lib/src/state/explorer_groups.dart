/// Puts the files of a folder into groups: by first letter, by age, by type or
/// by size.
library;

import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/foundation.dart';

import 'explorer_view.dart' show ExplorerGroupBy;
import 'file_type_label.dart';
import 'name_order.dart';
import 'text_fold.dart';

/// Files under one heading, in the order the folder has them.
@immutable
class ExplorerGroup {
  const ExplorerGroup(this.title, this.files);

  /// Also what tells the groups of a folder apart.
  final String title;
  final List<RcloneFile> files;
}

/// [files], already in order, as groups. The groups themselves always come in
/// the same order, whichever way the files are sorted; one without files is left
/// out. [firstWeekday] is 0 for Sunday, as `MaterialLocalizations` has it.
List<ExplorerGroup> explorerGroups(
  List<RcloneFile> files,
  ExplorerGroupBy by, {
  required DateTime now,
  int firstWeekday = 0,
}) {
  if (by == ExplorerGroupBy.none) return const [];
  final ages = by == ExplorerGroupBy.modified
      ? ExplorerAges(now, firstWeekday: firstWeekday)
      : null;
  final found = <String, List<RcloneFile>>{};
  for (final f in files) {
    final title = switch (by) {
      ExplorerGroupBy.modified => ages!.of(f.modTime),
      ExplorerGroupBy.type => fileTypeLabel(f),
      ExplorerGroupBy.size => explorerSizeBand(f),
      _ => explorerNameBand(f.name),
    };
    (found[title] ??= []).add(f);
  }
  final titles = switch (by) {
    ExplorerGroupBy.modified => ExplorerAges.all,
    ExplorerGroupBy.size => _sizes,
    ExplorerGroupBy.type => [
      // Folders first, as in the list itself.
      for (final folders in [true, false])
        ...sortedByName([
          for (final MapEntry(:key, :value) in found.entries)
            if (value.first.isDir == folders) key,
        ], (t) => t),
    ],
    _ => _names,
  };
  return [
    for (final t in titles)
      if (found[t] case final files?) ExplorerGroup(t, files),
  ];
}

const _names = ['0 - 9', 'A - H', 'I - P', 'Q - Z', 'Other'];

/// Goes by the first letter or digit, whatever is before it, and an accent does
/// not matter.
String explorerNameBand(String name) {
  final first = _letterOrDigit.firstMatch(foldName(name))?[0];
  if (first == null || first.length != 1) return _names[4];
  final c = first.codeUnitAt(0);
  if (c >= 0x30 && c <= 0x39) return _names[0];
  if (c < 0x61 || c > 0x7a) return _names[4];
  return c <= 0x68
      ? _names[1]
      : c <= 0x70
      ? _names[2]
      : _names[3];
}

final _letterOrDigit = RegExp(r'[\p{L}\p{N}]', unicode: true);

const _sizes = [
  'Folders',
  'Empty (0 KB)',
  'Tiny (0 - 16 KB)',
  'Small (16 KB - 1 MB)',
  'Medium (1 - 128 MB)',
  'Large (128 MB - 1 GB)',
  'Huge (1 - 4 GB)',
  'Gigantic (> 4 GB)',
  'Unknown size',
];

/// A size that ends one band is still in it.
String explorerSizeBand(RcloneFile f) {
  if (f.isDir) return _sizes[0];
  const kb = 1024, mb = 1024 * kb, gb = 1024 * mb;
  return switch (f.size) {
    < 0 => _sizes[8],
    0 => _sizes[1],
    <= 16 * kb => _sizes[2],
    <= mb => _sizes[3],
    <= 128 * mb => _sizes[4],
    <= gb => _sizes[5],
    <= 4 * gb => _sizes[6],
    _ => _sizes[7],
  };
}

/// How long ago something was, in the calendar of this computer: "Yesterday"
/// begins at midnight, not 24 hours ago.
class ExplorerAges {
  ExplorerAges(DateTime now, {int firstWeekday = 0})
    : this._(now.toLocal(), firstWeekday);

  ExplorerAges._(DateTime now, int firstWeekday)
    : _today = _day(now, 0),
      // DateTime has Monday as 1 and Sunday as 7.
      _week = _day(now, -((now.weekday - firstWeekday) % 7)),
      _month = DateTime(now.year, now.month),
      _year = DateTime(now.year);

  final DateTime _today;
  final DateTime _week;
  final DateTime _month;
  final DateTime _year;

  /// By the calendar: a day with a clock change does not have 24 hours.
  static DateTime _day(DateTime d, int days) =>
      DateTime(d.year, d.month, d.day + days);

  /// Newest first.
  static const all = [
    'In the future',
    'Later this year',
    'Next month',
    'Later this month',
    'Next week',
    'Later this week',
    'Tomorrow',
    'Today',
    'Yesterday',
    'Earlier this week',
    'Last week',
    'Earlier this month',
    'Last month',
    'Earlier this year',
    'A long time ago',
    'Unknown date',
  ];

  String of(DateTime? time) {
    if (time == null) return 'Unknown date';
    final at = time.toLocal();
    bool before(DateTime end) => at.isBefore(end);
    if (!before(_day(_today, 1))) {
      if (before(_day(_today, 2))) return 'Tomorrow';
      if (before(_day(_week, 7))) return 'Later this week';
      if (before(_day(_week, 14))) return 'Next week';
      if (before(DateTime(_month.year, _month.month + 1))) {
        return 'Later this month';
      }
      if (before(DateTime(_month.year, _month.month + 2))) return 'Next month';
      return before(DateTime(_year.year + 1))
          ? 'Later this year'
          : 'In the future';
    }
    if (!before(_today)) return 'Today';
    if (!before(_day(_today, -1))) return 'Yesterday';
    if (!before(_week)) return 'Earlier this week';
    if (!before(_day(_week, -7))) return 'Last week';
    if (!before(_month)) return 'Earlier this month';
    if (!before(DateTime(_month.year, _month.month - 1))) return 'Last month';
    return before(_year) ? 'A long time ago' : 'Earlier this year';
  }
}

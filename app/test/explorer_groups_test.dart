import 'package:airclone/src/state/explorer_groups.dart';
import 'package:airclone/src/state/explorer_view.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_test/flutter_test.dart';

RcloneFile _file(
  String name, {
  int size = 1,
  bool dir = false,
  DateTime? time,
}) => RcloneFile.fromJson({
  'Name': name,
  'Path': name,
  'IsDir': dir,
  'Size': size,
  'ModTime': ?time?.toUtc().toIso8601String(),
});

void main() {
  test('names go by their first letter or digit', () {
    const bands = {
      '0 - 9': ['0', '9 lives', '(7) x', '_1'],
      'A - H': ['a', 'H', 'Ärger', '.git', '__h'],
      'I - P': ['i', 'P', 'Ñandu'],
      'Q - Z': ['q', 'z', 'Übung'],
      'Other': ['...', '', '日本', 'Жук', '🎉'],
    };
    bands.forEach((band, names) {
      for (final n in names) {
        expect(explorerNameBand(n), band, reason: '"$n"');
      }
    });
  });

  test('sizes: the end of a band is still in it', () {
    const kb = 1024, mb = 1024 * kb, gb = 1024 * mb;
    const bands = {
      -1: 'Unknown size',
      0: 'Empty (0 KB)',
      1: 'Tiny (0 - 16 KB)',
      16 * kb: 'Tiny (0 - 16 KB)',
      16 * kb + 1: 'Small (16 KB - 1 MB)',
      mb: 'Small (16 KB - 1 MB)',
      mb + 1: 'Medium (1 - 128 MB)',
      128 * mb: 'Medium (1 - 128 MB)',
      128 * mb + 1: 'Large (128 MB - 1 GB)',
      gb: 'Large (128 MB - 1 GB)',
      gb + 1: 'Huge (1 - 4 GB)',
      4 * gb: 'Huge (1 - 4 GB)',
      4 * gb + 1: 'Gigantic (> 4 GB)',
    };
    bands.forEach((size, band) {
      expect(explorerSizeBand(_file('x', size: size)), band, reason: '$size');
    });
    expect(explorerSizeBand(_file('x', dir: true, size: 0)), 'Folders');
  });

  group('dates', () {
    // A Wednesday.
    final now = DateTime(2026, 7, 15, 14, 30);

    test('each band and its edges', () {
      final ages = ExplorerAges(now);
      final bands = {
        DateTime(2027): 'In the future',
        DateTime(2026, 12, 31, 23, 59): 'Later this year',
        DateTime(2026, 9): 'Later this year',
        DateTime(2026, 8, 31, 23, 59): 'Next month',
        DateTime(2026, 8): 'Next month',
        DateTime(2026, 7, 31, 23, 59): 'Later this month',
        DateTime(2026, 7, 26): 'Later this month',
        DateTime(2026, 7, 25, 23, 59): 'Next week',
        DateTime(2026, 7, 19): 'Next week',
        DateTime(2026, 7, 18, 23, 59): 'Later this week',
        DateTime(2026, 7, 17): 'Later this week',
        DateTime(2026, 7, 16, 23, 59): 'Tomorrow',
        DateTime(2026, 7, 16): 'Tomorrow',
        DateTime(2026, 7, 15, 23, 59): 'Today',
        DateTime(2026, 7, 15): 'Today',
        DateTime(2026, 7, 14, 23, 59): 'Yesterday',
        DateTime(2026, 7, 14): 'Yesterday',
        DateTime(2026, 7, 13, 23, 59): 'Earlier this week',
        DateTime(2026, 7, 12): 'Earlier this week',
        DateTime(2026, 7, 11, 23, 59): 'Last week',
        DateTime(2026, 7, 5): 'Last week',
        DateTime(2026, 7, 4, 23, 59): 'Earlier this month',
        DateTime(2026, 7): 'Earlier this month',
        DateTime(2026, 6, 30, 23, 59): 'Last month',
        DateTime(2026, 6): 'Last month',
        DateTime(2026, 5, 31, 23, 59): 'Earlier this year',
        DateTime(2026): 'Earlier this year',
        DateTime(2025, 12, 31, 23, 59): 'A long time ago',
      };
      bands.forEach((at, band) => expect(ages.of(at), band, reason: '$at'));
      expect(ages.of(null), 'Unknown date');
      expect(ages.of(DateTime(2026, 7, 15).toUtc()), 'Today');
      expect(bands.values.toSet().length + 1, ExplorerAges.all.length);
    });

    test('a week begins where the region says', () {
      final sunday = DateTime(2026, 7, 12);
      expect(ExplorerAges(now).of(sunday), 'Earlier this week');
      expect(ExplorerAges(now, firstWeekday: 1).of(sunday), 'Last week');
      // On the first day itself nothing is earlier this week.
      final onSunday = ExplorerAges(sunday);
      expect(onSunday.of(DateTime(2026, 7, 10)), 'Last week');
    });

    test('around New Year', () {
      final ages = ExplorerAges(DateTime(2026, 1, 1, 9));
      expect(ages.of(DateTime(2025, 12, 31)), 'Yesterday');
      expect(ages.of(DateTime(2025, 12, 1)), 'Last month');
      expect(ages.of(DateTime(2025, 11, 30)), 'A long time ago');
    });
  });

  test('groups keep the order of the files, and have one of their own', () {
    final files = [
      _file('z', dir: true),
      _file('b.txt', size: 9),
      _file('c.pdf', size: 0),
      _file('a.txt', size: 20000),
    ];
    Map<String, String> of(ExplorerGroupBy by) => {
      for (final g in explorerGroups(files, by, now: DateTime(2026)))
        g.title: [for (final f in g.files) f.name].join(' '),
    };
    expect(of(ExplorerGroupBy.none), isEmpty);
    expect(
      of(ExplorerGroupBy.name).toString(),
      '{A - H: b.txt c.pdf a.txt, Q - Z: z}',
    );
    expect(
      of(ExplorerGroupBy.type).toString(),
      '{File folder: z, PDF document: c.pdf, Text document: b.txt a.txt}',
    );
    expect(
      of(ExplorerGroupBy.size).toString(),
      '{Folders: z, Empty (0 KB): c.pdf, Tiny (0 - 16 KB): b.txt, '
      'Small (16 KB - 1 MB): a.txt}',
    );
    expect(
      of(ExplorerGroupBy.modified).toString(),
      '{Unknown date: z b.txt c.pdf a.txt}',
    );
  });
}

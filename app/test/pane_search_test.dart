import 'package:airclone_rc/airclone_rc.dart';
import 'package:airclone/src/state/pane_search.dart';
import 'package:flutter_test/flutter_test.dart';

RcloneFile _f(String rel, {bool dir = false}) =>
    RcloneFile(name: rel.split('/').last, path: rel, isDir: dir, size: 1);

void main() {
  group('matchesName (This folder)', () {
    test('every word must appear in the name, any case, any order', () {
      expect(matchesName('Holiday Video 2024.mp4', 'holiday'), isTrue);
      expect(matchesName('Holiday Video 2024.mp4', '2024 HOLIDAY'), isTrue);
      expect(matchesName('Holiday Video 2024.mp4', 'holiday 2023'), isFalse);
    });

    test('an empty or blank query matches everything', () {
      expect(matchesName('a.txt', ''), isTrue);
      expect(matchesName('a.txt', '   '), isTrue);
    });
  });

  group('hitsFromListing', () {
    // Checked with rclone 1.75.1: a listing of Media in `work:` answers with
    // Media/a.txt, not with a.txt.
    test('takes rclone\'s paths, which start at the top of the remote', () {
      final (hits, truncated) = hitsFromListing([
        _f('Media/a.txt'),
        _f('Media/Photos', dir: true),
        _f('Media/Photos/2024/beach.jpg'),
      ], 'Media');
      expect(truncated, isFalse);
      expect(hits.map((h) => h.absPath), [
        'Media/a.txt',
        'Media/Photos',
        'Media/Photos/2024/beach.jpg',
      ]);
      expect(hits.map((h) => h.relParent), ['', '', 'Photos/2024']);
      expect(hits.last.parentPath, 'Media/Photos/2024');
    });

    test('at the remote root the paths stay as rclone gave them', () {
      final (hits, _) = hitsFromListing([_f('x/y.txt')], '');
      expect(hits.single.absPath, 'x/y.txt');
      expect(hits.single.parentPath, 'x');
    });

    test('a folder in a folder of the same name is itself', () {
      final (hits, _) = hitsFromListing([
        _f('Holiday/IMG_1002.jpg'),
        _f('Holiday/Holiday/IMG_1002.jpg'),
      ], 'Holiday');
      expect(hits.map((h) => h.absPath), [
        'Holiday/IMG_1002.jpg',
        'Holiday/Holiday/IMG_1002.jpg',
      ]);
      expect(hits.map((h) => h.relParent), ['', 'Holiday']);
    });

    test('leaves out what is not in the folder, and says that some are '
        'missing', () {
      final (hits, missing) = hitsFromListing([
        _f('a.txt'),
        _f('Holidays/b.txt'),
        _f('Holiday/c.txt'),
      ], 'Holiday');
      expect(hits.map((h) => h.absPath), ['Holiday/c.txt']);
      expect(missing, isTrue);
    });

    test('stops at the cap and says so', () {
      final (hits, truncated) = hitsFromListing(
        [for (var i = 0; i < 5; i++) _f('f$i.txt')],
        '',
        cap: 3,
      );
      expect(hits, hasLength(3));
      expect(truncated, isTrue);
    });
  });

  group('matchHits (Subfolders)', () {
    final (all, _) = hitsFromListing([
      _f('notes/holiday plan.txt'),
      _f('holiday', dir: true),
      _f('holiday/beach.jpg'),
      _f('archive/old-holiday.zip'),
      _f('2024/holiday/sea.mp4'),
      _f('work/report.pdf'),
    ], '');

    test('an empty query lists nothing', () {
      expect(matchHits(all, ''), isEmpty);
      expect(matchHits(all, '  '), isEmpty);
    });

    test('ranks name-starts-with, then name-contains, then path-only; '
        'folders first within a rank', () {
      expect(matchHits(all, 'holiday').map((h) => h.absPath), [
        'holiday', // folder, name starts with
        'notes/holiday plan.txt', // file, name starts with
        'archive/old-holiday.zip', // name contains
        '2024/holiday/sea.mp4', // only the path matches
        'holiday/beach.jpg',
      ]);
    });

    test('words may match across the folder path and the name', () {
      expect(matchHits(all, '2024 sea').map((h) => h.absPath), [
        '2024/holiday/sea.mp4',
      ]);
      expect(matchHits(all, 'report beach'), isEmpty);
    });

    test('numbers in names count, as in a folder', () {
      final (hits, _) = hitsFromListing([
        for (final n in [10, 2, 11, 3]) _f('B/notes $n.txt'),
        _f('A/notes 12.txt'),
      ], '');
      expect(matchHits(hits, 'notes').map((h) => h.absPath), [
        'A/notes 12.txt',
        for (final n in [2, 3, 10, 11]) 'B/notes $n.txt',
      ]);
    });

    test('the search root itself is not part of what is matched', () {
      final (hits, _) = hitsFromListing([_f('a.txt')], 'Holiday');
      expect(matchHits(hits, 'holiday'), isEmpty);
    });
  });

  test('siblingsIn returns a folder\'s entries from the scan', () {
    final (all, _) = hitsFromListing([
      _f('root/A/x.txt'),
      _f('root/A/y.txt'),
      _f('root/B/x.txt'),
    ], 'root');
    expect(siblingsIn(all, 'root/A').map((f) => f.name), ['x.txt', 'y.txt']);
    expect(siblingsIn(all, 'root/C'), isEmpty);
  });

  test('results go in the order of a column', () {
    SearchHit hit(String path, int size, {bool dir = false}) {
      final slash = path.lastIndexOf('/');
      final parent = slash < 0 ? '' : path.substring(0, slash);
      return SearchHit(
        entry: RcloneFile(
          name: path.substring(slash + 1),
          path: path,
          isDir: dir,
          size: size,
        ),
        parentPath: parent,
        relParent: parent,
      );
    }

    final hits = [
      hit('b/r10.txt', 5),
      hit('a/r2.pdf', 9),
      hit('r1.txt', 7),
      hit('c/r', -1, dir: true),
    ];
    List<String> by(HitColumn column, {bool up = true}) => [
      for (final h in orderHits(hits, (by: column, up: up))) h.absPath,
    ];
    expect(orderHits(hits, null), hits, reason: 'the best first');
    expect(by(HitColumn.name), ['c/r', 'r1.txt', 'a/r2.pdf', 'b/r10.txt']);
    expect(by(HitColumn.name, up: false), [
      'c/r',
      'b/r10.txt',
      'a/r2.pdf',
      'r1.txt',
    ]);
    expect(by(HitColumn.folder), ['c/r', 'r1.txt', 'a/r2.pdf', 'b/r10.txt']);
    expect(by(HitColumn.size), ['c/r', 'b/r10.txt', 'r1.txt', 'a/r2.pdf']);
    expect(by(HitColumn.type).last, 'b/r10.txt');
  });
}

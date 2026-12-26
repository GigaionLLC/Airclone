import 'package:airclone/src/state/archive_inventory.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('archive path validation rejects paths outside the destination', () {
    for (final label in [
      '../outside.txt',
      r'..\outside.txt',
      '/absolute.txt',
      r'C:\absolute.txt',
      r'\\example\share\absolute.txt',
    ]) {
      final inventory = ArchiveInventory()..read('5 $label');
      expect(
        inventory.problem,
        contains('Nothing was extracted.'),
        reason: label,
      );
      expect(inventory.paths, isEmpty);
    }
  });

  test('archive inventory reads the "./" of an ordinary tarball', () {
    final inventory = ArchiveInventory()
      ..read('0 ./')
      ..read('0 ./sub/')
      ..read('3 ./sub/b.txt')
      ..read('3 ./a.txt');
    expect(inventory.checkNames(), isNull);
    expect(inventory.paths, {'sub/', 'sub/b.txt', 'a.txt'});
    inventory.read('3 a.txt');
    expect(inventory.problem, contains('more than once'));

    for (final label in ['./../outside.txt', './/absolute.txt', 'a/./b']) {
      final hostile = ArchiveInventory()..read('5 $label');
      expect(hostile.problem, contains('Nothing was extracted.'));
    }
  });

  test('a name with a colon is not a drive', () {
    final inventory = ArchiveInventory()..read('5 a:notes.txt');
    expect(inventory.problem, isNull);
  });

  test('archive inventory checks repeated files and implied folders', () {
    final duplicate = ArchiveInventory()
      ..read('0 notes/')
      ..read('3 notes/a.txt')
      ..read('4 notes/a.txt');
    expect(duplicate.problem, contains('more than once'));

    final fileAsFolder = ArchiveInventory()
      ..read('3 report.txt')
      ..read('4 report.txt/extra.txt');
    expect(fileAsFolder.checkNames(), contains('as a file and a folder'));

    final caseTwins = ArchiveInventory()
      ..read('3 A.txt')
      ..read('4 a.txt');
    expect(caseTwins.checkNames(), isNull);
    expect(caseTwins.checkNames(ignoreCase: true), contains('same place'));

    final spellings = ArchiveInventory()
      ..read('3 caf\u00E9/a.txt')
      ..read('4 cafe\u0301/b.txt');
    expect(spellings.checkNames(), contains('same place'));
  });

  test('archive inventory sums bytes and does not refuse unreadable sizes', () {
    final inventory = ArchiveInventory(freeBytes: 10)
      ..read('     4 a.txt')
      ..read('     6 b.txt');
    expect(inventory.bytes, 10);
    expect(inventory.problem, isNull);
    inventory.read('     1 c.txt');
    expect(inventory.problem, contains('not enough free space'));

    for (final line in [
      '-1 broken.txt',
      'unknown broken.txt',
      '9007199254740992 broken.txt',
    ]) {
      final invalid = ArchiveInventory()..read(line);
      expect(invalid.problem, isNull);
      expect(invalid.unreadable, isTrue);
    }
  });

  test(
    'archive inventory preserves names whose hidden signs are shown by the UI',
    () {
      final inventory = ArchiveInventory()..read('7 file\u202Ename.txt');
      expect(inventory.problem, isNull);
      expect(inventory.paths.single, 'file\u202Ename.txt');
    },
  );
}

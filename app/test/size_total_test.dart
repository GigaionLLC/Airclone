import 'package:airclone/src/ui/size_total.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_test/flutter_test.dart';

RcloneFile _file(int size) =>
    RcloneFile(name: 'f', path: 'f', isDir: false, size: size);
RcloneFile _folder([int size = -1]) =>
    RcloneFile(name: 'd', path: 'd', isDir: true, size: size);

void main() {
  test('every size known: the plain total', () {
    final t = SizeTotal.ofFiles([_file(1024), _file(2048)]);
    expect(t.label, '3.0 KB');
    expect(t.missing, isNull);
  });

  test('empty files really are 0 B', () {
    expect(SizeTotal.ofFiles([_file(0), _file(0)]).label, '0 B');
  });

  test('some unknown: at least the known part, and what is left out', () {
    final t = SizeTotal.ofFiles([_file(2048), _file(-1), _folder(), _folder()]);
    expect(t.label, 'at least 2.0 KB');
    expect(t.missing, 'Not counting 2 folders and 1 file of unknown size');
  });

  test('wording for one kind of unknown', () {
    expect(
      SizeTotal.ofFiles([_file(1), _folder()]).missing,
      'Not counting 1 folder',
    );
    expect(
      SizeTotal.ofSizes([1, -1, -1]).missing,
      'Not counting 2 files of unknown size',
    );
  });

  test('nothing known: no number at all', () {
    expect(SizeTotal.ofFiles([_folder(), _file(-1)]).label, isNull);
    // "at least 0 B" would say nothing either.
    expect(SizeTotal.ofFiles([_folder(), _file(0)]).label, isNull);
  });

  test('a size listed on a folder is not the size of its contents', () {
    expect(
      SizeTotal.ofFiles([_file(1024), _folder(4096)]).label,
      'at least 1.0 KB',
    );
  });

  test('measured folders, and their sum', () {
    expect(SizeTotal.measured(1024).label, '1.0 KB');
    expect(SizeTotal.measured(1024, sizeless: 2).label, 'at least 1.0 KB');
    expect(SizeTotal.measured(-1).label, isNull);
    final sum = SizeTotal.sum([
      SizeTotal.measured(1024),
      SizeTotal.measured(-1),
      SizeTotal.measured(1024, sizeless: 1),
    ]);
    expect(sum.label, 'at least 2.0 KB');
    expect(sum.missing, 'Not counting 1 folder and 1 file of unknown size');
    expect(SizeTotal.sum(const []).label, '0 B');
  });
}

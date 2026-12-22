import 'package:airclone/src/ui/delete_action.dart';
import 'package:airclone/src/ui/file_op_dialogs.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_test/flutter_test.dart';

RcloneFile _f(String name) => RcloneFile(name: name, path: name, isDir: false);
RcloneFile _d(String name) => RcloneFile(name: name, path: name, isDir: true);

void main() {
  test('every delete that includes a folder says its contents go too', () {
    for (final files in [
      [_d('a')],
      [_d('a'), _d('b')],
      [_d('a'), _f('b')],
      [_f('a'), _f('b'), _d('c'), _d('d')],
    ]) {
      expect(deleteWarning(files).warning, contains('everything inside'));
    }
    for (final files in [
      [_f('a')],
      [_f('a'), _f('b')],
    ]) {
      expect(deleteWarning(files).warning, isNot(contains('folder')));
    }
  });

  test('the wording counts files and folders', () {
    expect(deleteWarning([_f('a.txt')]).title, 'Delete "a.txt"?');
    expect(deleteWarning([_d('a'), _d('b')]).title, 'Delete 2 folders?');
    final mixed = deleteWarning([_f('a'), _f('b'), _d('c')]);
    expect(mixed.title, 'Delete 3 items?');
    expect(
      mixed.warning,
      'This permanently deletes 2 files, and 1 folder with everything inside '
      'it. This cannot be undone.',
    );
  });

  test('a file inside a folder being deleted is not deleted twice', () {
    final kept = withoutNested([
      (parentPath: 'top/Photos/2026', file: _f('a.jpg')),
      (parentPath: 'top', file: _d('Photos')),
      (parentPath: 'top', file: _f('Photos.txt')),
      (parentPath: 'top/Photos2', file: _f('b.jpg')),
    ]);
    expect(
      [for (final k in kept) k.file.name],
      ['Photos', 'Photos.txt', 'b.jpg'],
    );
  });

  test('failures are named, and long lists are shortened', () {
    final e = RcloneException('operations/deletefile', 'permission denied');
    expect(
      deleteFailureText(['a.txt'], 1, e),
      "Couldn't delete a.txt: permission denied",
    );
    expect(
      deleteFailureText(['a', 'b', 'c', 'd', 'e'], 9, e),
      "Couldn't delete a, b, c and 2 more (5 of 9): permission denied",
    );
  });
}

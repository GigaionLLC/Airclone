// The Trash of a Mac through the app's own Swift code, which `flutter test` alone
// cannot reach. Leaves a few tiny files called "airclone-test-..." in the Trash,
// so run it on a runner or a Mac of your own:
//
//   flutter test integration_test/recycle_bin_test.dart -d macos
import 'dart:io';

import 'package:airclone/src/native/recycle_bin_io.dart';
import 'package:airclone/src/state/recycle_bin.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const bin = HostBin();
  late Directory dir;
  late String fs;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('airclone-test-dir-');
    dir = Directory(dir.resolveSymbolicLinksSync());
    fs = '${dir.path}/';
  });
  tearDown(() => dir.deleteSync(recursive: true));

  void make(String path) => File('${dir.path}/$path')
    ..parent.createSync(recursive: true)
    ..writeAsStringSync('airclone');
  bool there(String path) =>
      FileSystemEntity.typeSync('${dir.path}/$path', followLinks: false) !=
      FileSystemEntityType.notFound;
  Future<void> put(String path, {bool isDir = false}) =>
      bin.put(fs, (path: path, isDir: isDir));

  final skip = !Platform.isMacOS;

  testWidgets('files and folders go to the Trash, and only those', (t) async {
    const odd = [
      'airclone-test-plain.txt',
      'airclone-test-*',
      'airclone-test-?[a]',
      'airclone-test-ünï 日本 🎈. ',
    ];
    for (final name in [...odd, 'stays.txt', 'airclone-test-folder/in.txt']) {
      make(name);
    }
    expect(await bin.nameFor(fs, ''), 'Trash');
    expect(
      await bin.check(fs, [for (final n in odd) (path: n, isDir: false)]),
      [for (final _ in odd) const BinCheck.yes()],
    );
    for (final name in odd) {
      await put(name);
      expect(there(name), isFalse, reason: name);
    }
    await put('airclone-test-folder', isDir: true);
    expect(there('airclone-test-folder'), isFalse);
    expect(there('stays.txt'), isTrue);
  }, skip: skip);

  testWidgets('a link goes, never what it leads to', (t) async {
    make('target/precious.txt');
    Link('${dir.path}/airclone-test-link').createSync('${dir.path}/target');
    await put('airclone-test-link', isDir: true);
    expect(there('airclone-test-link'), isFalse);
    expect(there('target/precious.txt'), isTrue);
  }, skip: skip);

  testWidgets('nothing happens to what cannot go', (t) async {
    make('sub/file.txt');
    await expectLater(put('gone.txt'), throwsA(isA<BinFailed>()));
    await expectLater(put('sub/..'), throwsA(isA<BinFailed>()));
    await expectLater(put('*'), throwsA(isA<BinFailed>()));
    expect(there('sub/file.txt'), isTrue);
    final home = Platform.environment['HOME']!;
    final at = home.lastIndexOf('/');
    final answer = await bin.check(home.substring(0, at + 1), [
      (path: home.substring(at + 1), isDir: true),
    ]);
    expect(answer.single.verdict, BinVerdict.never);
  }, skip: skip);
}

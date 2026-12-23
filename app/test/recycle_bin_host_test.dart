// The real bin of this computer. It leaves a few tiny files called
// "airclone-test-..." in it, so it only runs when asked:
//
//   AIRCLONE_BIN_TEST=1 flutter test test/recycle_bin_host_test.dart
@TestOn('windows || linux')
library;

import 'dart:io';

import 'package:airclone/src/native/recycle_bin_io.dart';
import 'package:airclone/src/native/recycle_bin_windows.dart';
import 'package:airclone/src/state/recycle_bin.dart';
import 'package:flutter_test/flutter_test.dart';

final _windows = Platform.isWindows;

void main() {
  final skip = Platform.environment['AIRCLONE_BIN_TEST'] == '1'
      ? false
      : 'puts files in the real bin';
  // On Linux, a folder on another disk can be given.
  final base =
      Platform.environment['AIRCLONE_BIN_DIR'] ?? Directory.systemTemp.path;
  const bin = HostBin();
  late Directory dir;
  late String fs;

  /// In the form without a limit on length or names.
  String raw(String path) => _windows
      ? '\\\\?\\${dir.path}\\${path.replaceAll('/', r'\')}'
      : '${dir.path}/$path';
  void make(String path) => File(raw(path))
    ..parent.createSync(recursive: true)
    ..writeAsStringSync('airclone');
  bool there(String path) =>
      FileSystemEntity.typeSync(raw(path), followLinks: false) !=
      FileSystemEntityType.notFound;
  Future<void> put(String path, {bool isDir = false}) =>
      bin.put(fs, (path: path, isDir: isDir));
  Future<BinCheck> check(String path, {bool isDir = false}) async =>
      (await bin.check(fs, [(path: path, isDir: isDir)])).single;

  setUp(() {
    dir = Directory(base).createTempSync('airclone-test-dir-');
    // Without short names or links in it.
    dir = Directory(dir.resolveSymbolicLinksSync());
    fs = '${dir.path.replaceAll(r'\', '/')}/';
  });
  tearDown(() {
    if (!_windows) return dir.deleteSync(recursive: true);
    // Dart takes "dot." for "dot".
    Process.runSync('cmd', ['/c', 'rd', '/s', '/q', '\\\\?\\${dir.path}']);
    expect(dir.existsSync(), isFalse);
  });

  test('a file goes, and only that one', () async {
    make('airclone-test-plain.txt');
    make('airclone-test-plain.txt.keep');
    expect(await bin.nameFor(fs, ''), _windows ? 'Recycle Bin' : 'Trash');
    expect(await check('airclone-test-plain.txt'), const BinCheck.yes());
    await put('airclone-test-plain.txt');
    expect(there('airclone-test-plain.txt'), isFalse);
    expect(there('airclone-test-plain.txt.keep'), isTrue);
  }, skip: skip);

  test('a long path and other letters', () async {
    final deep = [
      for (var i = 0; i < 6; i++) 'folder $i ${'x' * 50}',
    ].join('/');
    final path = '$deep/airclone-test-ünï 日本 🎈.txt';
    make(path);
    expect(raw(path).length, greaterThan(300));
    expect(await check(path), const BinCheck.yes());
    await put(path);
    expect(there(path), isFalse);
    expect(there(deep), isTrue);
  }, skip: skip);

  test('a link goes, never what it leads to', () async {
    make('target/precious.txt');
    if (_windows) {
      final made = Process.runSync('cmd', [
        ...['/c', 'mklink', '/J', '${dir.path}\\airclone-test-link'],
        '${dir.path}\\target',
      ]);
      expect(made.exitCode, 0, reason: '${made.stderr}');
    } else {
      Link(raw('airclone-test-link')).createSync(raw('target'));
    }
    // The engine lists a link as what it leads to.
    await put('airclone-test-link', isDir: true);
    expect(there('airclone-test-link'), isFalse);
    expect(File(raw('target/precious.txt')).readAsStringSync(), 'airclone');
  }, skip: skip);

  test('a folder goes with what is in it', () async {
    make('airclone-test-folder/in it.txt');
    await put('airclone-test-folder', isDir: true);
    expect(there('airclone-test-folder'), isFalse);
  }, skip: skip);

  test('a name the engine shows with other signs', () async {
    // Windows stores a look-alike for a question mark.
    make('airclone-test-what\uFF1F.txt');
    make('airclone-test-whatX.txt');
    await put('airclone-test-what?.txt');
    expect(there('airclone-test-what\uFF1F.txt'), isFalse);
    expect(there('airclone-test-whatX.txt'), isTrue);
  }, skip: _windows ? skip : 'for Windows');

  test('nothing happens to what cannot go', () async {
    make('sub/file.txt');
    make('airclone-test-open.txt');
    await expectLater(put('gone.txt'), throwsA(isA<BinFailed>()));
    await expectLater(put('sub'), throwsA(isA<BinFailed>()), reason: 'a file');
    await expectLater(put('sub/..'), throwsA(isA<BinFailed>()));
    await expectLater(put('../${dir.path}'), throwsA(isA<BinFailed>()));
    await expectLater(put('*.txt'), throwsA(isA<BinFailed>()));
    expect(there('sub/file.txt'), isTrue);
    expect(there('airclone-test-open.txt'), isTrue);
    final home = Platform.environment[_windows ? 'USERPROFILE' : 'HOME']!
        .replaceAll(r'\', '/');
    final at = home.lastIndexOf('/');
    final answer = await bin.check(home.substring(0, at + 1), [
      (path: home.substring(at + 1), isDir: true),
    ]);
    expect(answer.single.verdict, BinVerdict.never);
    if (_windows) {
      // Windows takes these for "dot" and "space", which are there too.
      final names = ['dot', 'dot.', 'space', 'space '];
      for (final name in names) {
        final made = Process.runSync('powershell', [
          ...['-NoProfile', '-Command'],
          "[IO.File]::WriteAllText('${raw(name)}', '$name')",
        ]);
        expect(made.exitCode, 0, reason: '${made.stderr}');
      }
      final before = {for (final e in dir.listSync()) e.path};
      expect(before.length, names.length + 2);
      await expectLater(put('dot.'), throwsA(isA<BinRefused>()));
      await expectLater(put('space '), throwsA(isA<BinRefused>()));
      expect({for (final e in dir.listSync()) e.path}, before);
      final open = File(
        raw('airclone-test-open.txt'),
      ).openSync(mode: FileMode.append);
      try {
        await expectLater(
          put('airclone-test-open.txt'),
          throwsA(
            isA<BinFailed>().having((e) => e.why, 'why', contains('using it')),
          ),
        );
      } finally {
        open.closeSync();
      }
      expect(there('airclone-test-open.txt'), isTrue);
    }
  }, skip: skip);

  test('Windows is stopped when it would delete for good', () async {
    for (final path in ['airclone-test-stop.txt', 'folder/in it.txt']) {
      make(path);
    }
    for (final name in ['airclone-test-stop.txt', 'folder']) {
      expect(
        () => windowsRecycle(raw(name), recycles: false),
        throwsA(isA<BinRefused>()),
        reason: name,
      );
    }
    expect(there('airclone-test-stop.txt'), isTrue);
    expect(there('folder/in it.txt'), isTrue);
    // Over the limit, and a bin that says no.
    final path = raw('folder');
    expect(windowsWhyNot(path, (why: null, capacity: 8)), isNull);
    expect(
      windowsWhyNot(path, (why: null, capacity: 7)),
      'It is too big for the Recycle Bin.',
    );
    expect(windowsWhyNot(path, (why: 'Off.', capacity: 9)), 'Off.');
  }, skip: _windows ? skip : 'for Windows');

  test('names that are patterns elsewhere, and twins in case', () async {
    const odd = ['airclone-test-*', 'airclone-test-?', 'airclone-test-[a]'];
    const stay = ['airclone-test-a', 'airclone-test-b', 'airclone-test-A'];
    for (final name in [
      ...odd,
      ...stay,
      'airclone-test-dot. ',
      '-rf',
      r'a\b',
    ]) {
      make(name);
    }
    for (final name in [...odd, 'airclone-test-dot. ', '-rf', r'a\b']) {
      await put(name);
      expect(there(name), isFalse, reason: name);
    }
    await put('airclone-test-A');
    expect(there('airclone-test-A'), isFalse);
    expect(['airclone-test-a', 'airclone-test-b'].every(there), isTrue);
  }, skip: _windows ? 'for Linux' : skip);
}

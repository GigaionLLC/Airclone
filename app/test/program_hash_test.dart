import 'dart:async';
import 'dart:io';

import 'package:airclone/src/rclone/program_hash.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory home;
  late File file;
  var reads = 0;

  setUp(() {
    home = Directory.systemTemp.createTempSync('hash ');
    file = File('${home.path}/a program')..writeAsStringSync('abc');
    ProgramHashes.forget();
    reads = 0;
    final real = ProgramHashes.read;
    addTearDown(() => ProgramHashes.read = real);
    ProgramHashes.read = (path) {
      reads++;
      return real(path);
    };
  });
  tearDown(() => home.deleteSync(recursive: true));

  const abc =
      'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad';

  test('the system and Dart agree', () async {
    expect(await ProgramHashes.inDart(file.path), abc);
    expect(await ProgramHashes.system(file.path), abc);
  });

  test('a file is read once, also when two ask at once', () async {
    final both = await Future.wait([
      ProgramHashes.of(file.path),
      ProgramHashes.of(file.path),
    ]);
    expect(both, [abc, abc]);
    expect(await ProgramHashes.of(file.path), abc);
    expect(reads, 1);
  });

  test('a changed file is read again', () async {
    expect(await ProgramHashes.of(file.path), abc);
    // Same size and same modified time: only the inode or the change time tell.
    final modified = file.lastModifiedSync();
    final other = File('${home.path}/other')
      ..writeAsStringSync('abd')
      ..setLastModifiedSync(modified);
    other.renameSync(file.path);
    expect(await ProgramHashes.of(file.path), isNot(abc));
    file.writeAsStringSync('abc');
    file.setLastModifiedSync(modified);
    expect(await ProgramHashes.of(file.path), abc);
    expect(reads, 3);
  });

  test('a file that is not there', () async {
    expect(await ProgramHashes.of('${home.path}/none'), isNull);
    expect(reads, 0);
  });

  test('what certutil prints', () {
    final spaced = [
      for (var i = 0; i < 64; i += 2) abc.substring(i, i + 2),
    ].join(' ');
    expect(
      ProgramHashes.parse(
        'SHA256 hash of C:\\x:\r\n$spaced\r\nCertUtil: done\r\n',
        windows: true,
      ),
      abc,
    );
    expect(ProgramHashes.parse('\\$abc  a\\\\b\n', windows: false), abc);
    expect(ProgramHashes.parse('no', windows: false), isNull);
  });

  // The numbers for the report: AIRCLONE_RCLONE is an engine of real size.
  final exe = Platform.environment['AIRCLONE_RCLONE'] ?? '';
  test('an engine: how long, and the app goes on meanwhile', () async {
    Future<void> timed(String name, Future<String?> Function() hash) async {
      var last = DateTime.now();
      var gap = Duration.zero;
      final beat = Timer.periodic(const Duration(milliseconds: 5), (_) {
        final now = DateTime.now();
        if (now.difference(last) > gap) gap = now.difference(last);
        last = now;
      });
      final watch = Stopwatch()..start();
      expect(await hash(), hasLength(64));
      beat.cancel();
      // ignore: avoid_print
      print(
        '$name: ${watch.elapsedMilliseconds} ms, '
        'longest pause ${gap.inMilliseconds} ms',
      );
      expect(gap, lessThan(const Duration(milliseconds: 250)));
    }

    await timed('in Dart', () => ProgramHashes.inDart(exe));
    ProgramHashes.forget();
    await timed('first check', () => ProgramHashes.of(exe));
    await timed('next check', () => ProgramHashes.of(exe));
  }, skip: exe.isEmpty ? 'AIRCLONE_RCLONE' : false);
}

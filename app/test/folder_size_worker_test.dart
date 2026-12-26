import 'dart:async';
import 'dart:io';

import 'package:airclone/src/state/folder_size_worker.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('background folder sizes', skip: !Platform.isLinux, () {
    late Directory home, root;

    setUp(() {
      home = Directory.systemTemp.createTempSync('folder-size-worker');
      root = Directory('${home.path}/files')..createSync();
      addTearDown(() => home.deleteSync(recursive: true));
    });

    test('counts files, skips links and refuses a mounted subtree', () async {
      final sub = Directory('${root.path}/sub')..createSync();
      File('${root.path}/small').writeAsStringSync('123');
      File('${sub.path}/larger').writeAsStringSync('12345');
      File('${home.path}/elsewhere').writeAsStringSync('outside');
      Link('${root.path}/link').createSync('${home.path}/elsewhere');
      Link('${sub.path}/cycle').createSync(root.path);
      final stopped = Completer<void>();
      final counted = await measureLocalFolder(
        root.path,
        home.path,
        [],
        stopped: stopped.future,
      );
      expect(counted?.bytes, 8);
      expect(counted?.incomplete, isFalse);
      expect(
        await measureLocalFolder(root.path, home.path, [
          sub.path,
        ], stopped: stopped.future),
        isNull,
      );
    });

    test('a stop never produces a partial total', () async {
      for (var i = 0; i < 50; i++) {
        File('${root.path}/f$i').writeAsStringSync('123');
      }
      final result = measureLocalFolder(
        root.path,
        home.path,
        [],
        stopped: Future.value(),
      );
      expect(await result, isNull);
    });

    Future<Object?> count(String path, String parent) => measureLocalFolder(
      path,
      parent,
      const [],
      stopped: Completer<void>().future,
    );

    test('refuses the top of a disk, a network path and a link', () async {
      expect(await count('/', '/'), isNull);
      expect(await count('//server/share/folder', '//server/share'), isNull);
      final link = Link('${home.path}/link')..createSync(root.path);
      expect(await count(link.path, home.path), isNull);
    });

    test('gives no number beyond the budget', () async {
      for (var i = 0; i <= 50000; i++) {
        File('${root.path}/f$i').createSync();
      }
      expect(await count(root.path, home.path), isNull);
    });

    test('marks a total with an unreadable folder as not complete', () async {
      File('${root.path}/seen').writeAsStringSync('123');
      final closed = Directory('${root.path}/closed')..createSync();
      Process.runSync('chmod', ['000', closed.path]);
      addTearDown(() => Process.runSync('chmod', ['700', closed.path]));
      final counted = await count(root.path, home.path);
      expect((counted! as ({int bytes, int entries, bool incomplete})), (
        bytes: 3,
        entries: 2,
        incomplete: true,
      ));
    });

    test(
      'on macOS, never looks by itself where a question would come',
      () async {
        // A home of our own; the rules are the same on the machine that tests.
        Future<Object?> look(String folder) {
          Directory('${home.path}/$folder').createSync(recursive: true);
          File('${home.path}/$folder/x').writeAsStringSync('1');
          final path = '${home.path}/$folder';
          return measureLocalFolder(
            path,
            path.substring(0, path.lastIndexOf('/')),
            const [],
            stopped: Completer<void>().future,
            macHome: home.path,
          );
        }

        // With the home folder open.
        for (final name in ['Desktop', 'Documents', 'Downloads', 'Library']) {
          expect(await look(name), isNull, reason: name);
        }
        expect(await look('Library/Mail/box'), isNull);
        expect(await look('Pictures/Photos Library.photoslibrary'), isNull);
        expect(await look('work/Tool.app'), isNull);
        expect(await look('work/Songs.musiclibrary/inside'), isNull);
        // A package further down stops the count of what holds it.
        expect(await look('work/holds'), isNotNull);
        Directory('${home.path}/work/holds/Some.app').createSync();
        expect(await look('work/holds'), isNull);
        // An ordinary folder further in is counted.
        expect(await look('work/plain'), isNotNull);
      },
    );
  });
}

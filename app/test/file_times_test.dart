import 'dart:io';

import 'package:airclone/src/state/file_times.dart';
import 'package:airclone/src/state/transfer_options.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory root;
  late String phone;
  late String storage;

  setUp(() {
    root = Directory.systemTemp.createTempSync('airclone-times');
    phone = (Directory('${root.path}/phone')..createSync()).path;
    storage = (Directory('${root.path}/storage')..createSync()).path;
    Directory('$storage/1A2B-3C4D').createSync();
    Directory('$storage/emulated').createSync();
  });
  tearDown(() => root.deleteSync(recursive: true));

  Future<void> refuse(File f, DateTime t) async =>
      throw const FileSystemException('Operation not permitted');

  test('kept where every storage takes a time, and nothing stays', () async {
    expect(await probeFileTimes(phone, storage: storage), FileTimes.kept);
    expect(Directory(phone).listSync(), isEmpty);
    expect(Directory('$storage/1A2B-3C4D').listSync(), isEmpty);
  });

  test('refused when the phone refuses it, or only says it did', () async {
    expect(
      await probeFileTimes(phone, storage: storage, setTime: refuse),
      FileTimes.refused,
    );
    expect(
      await probeFileTimes(phone, storage: storage, setTime: (_, _) async {}),
      FileTimes.refused,
    );
    expect(Directory(phone).listSync(), isEmpty);
  });

  test('a memory card that refuses counts, one of its own', () async {
    expect(
      await probeFileTimes(
        phone,
        storage: storage,
        setTime: (f, t) =>
            f.path.contains('1A2B') ? refuse(f, t) : f.setLastModified(t),
      ),
      FileTimes.refused,
    );
  });

  test('unknown where no file can be made', () async {
    expect(
      await probeFileTimes('$phone/not-there', storage: storage),
      FileTimes.unknown,
    );
  });

  test('which two-way tasks need their first sync again', () {
    const old = TransferOptions(
      mode: TransferMode.bisync,
      baselineEstablished: true,
    );
    bool asked(
      TransferOptions o,
      FileTimes? times, {
      String a = '/storage/emulated/0/DCIM',
      String b = 'cloud:photos',
    }) => needsFirstSyncAgain(o, a, b, times);

    expect(asked(old, FileTimes.kept), isTrue);
    expect(asked(old, FileTimes.kept, a: 'cloud:a', b: '/data/x'), isTrue);
    // Nothing changed for these.
    expect(asked(old, null), isFalse);
    expect(asked(old, FileTimes.refused), isFalse);
    expect(asked(old, FileTimes.unknown), isFalse);
    expect(asked(old, FileTimes.kept, a: 'cloud:a'), isFalse);
    expect(asked(const TransferOptions(), FileTimes.kept), isFalse);
    expect(
      asked(old.copyWith(baselineHasTimes: true), FileTimes.kept),
      isFalse,
    );
    // A storage that no longer takes them: the listings have the other name.
    expect(
      asked(old.copyWith(baselineHasTimes: true), FileTimes.refused),
      isTrue,
    );
    // It stays with the task.
    final saved = TransferOptions.fromJson(
      old
          .copyWith(baselineHasTimes: true, keptFolders: ["Airclone kept x"])
          .toJson(),
    );
    expect(saved.baselineHasTimes, isTrue);
    expect(saved.keptFolders, ["Airclone kept x"]);
  });

  test('what a one-way run adds for the times', () {
    Map<String, Object> add(
      String a,
      String b,
      FileTimes? t, {
      bool byTimes = true,
    }) => timesConfig(a, b, t, byTimes: byTimes);
    expect(add('/sd/a', 'c:b', FileTimes.kept), {'NoUpdateModTime': true});
    expect(add('c:a', '/sd/b', FileTimes.kept), isEmpty);
    expect(add('/sd/a', '/sd/b', FileTimes.kept), isEmpty);
    expect(add('c:a', '/sd/b', FileTimes.refused), {'CheckSum': true});
    expect(add('/sd/a', 'c:b', FileTimes.unknown), {'CheckSum': true});
    expect(add('c:a', 'c:b', FileTimes.refused), isEmpty);
    expect(add('/sd/a', 'c:b', FileTimes.refused, byTimes: false), isEmpty);
    expect(add('/sd/a', 'c:b', null), isEmpty);
  });

  test('the console compares as the app does', () {
    List<String> add(String line, FileTimes? t) {
      final words = line.split(' ');
      return consoleTimes(words.first, words.sublist(1), t).add;
    }

    const k = FileTimes.kept, r = FileTimes.refused;
    expect(add('sync /sd/a c:b -v', k), ['--no-update-modtime']);
    expect(add('sync c:a /sd/b', k), isEmpty);
    expect(add('bisync /sd/a c:b', k), isEmpty);
    expect(add('copy c:a /sd/b', r), ['--checksum']);
    expect(add('copy c:a /sd/b --size-only', r), isEmpty);
    expect(add('ls /sd/a', r), isEmpty);
    expect(add('copy c:a /sd/b', null), isEmpty);
    expect(consoleTimes('bisync', ['/sd/a', 'c:b'], r).add, isEmpty);
    expect(consoleTimes('bisync', ['/sd/a', 'c:b'], r).note, isNotNull);
  });
}

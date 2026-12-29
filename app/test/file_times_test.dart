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
      old.copyWith(baselineHasTimes: true, leavesOutKept: true).toJson(),
    );
    expect(saved.baselineHasTimes, isTrue);
    expect(saved.leavesOutKept, isTrue);
  });
}

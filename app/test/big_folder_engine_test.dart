/// Big S3 folders with the real engine and a local fake S3.
/// Opt-in: set AIRCLONE_RCLONE to an rclone executable.
library;

import 'dart:convert';
import 'dart:io';

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/browse_listing.dart';
import 'package:airclone/src/state/folder_lister.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_s3.dart';

const _s3Remote = Remote(name: 'F', type: 's3', fs: 'F:');

Future<void> _waitJob(RcloneClient client, int id) async {
  final api = RcApi(client);
  for (var i = 0; i < 600; i++) {
    final st = await api.job.status(id);
    if (st['finished'] == true) {
      if (st['success'] != true) {
        fail('job $id failed: ${st['error']}');
      }
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
  fail('job $id did not finish');
}

Future<void> _sync(RcloneClient client, String src, String dst) async {
  final job = await RcApi(client).sync.copy(srcFs: src, dstFs: dst);
  await _waitJob(client, job.id);
}

void main() {
  final exe = Platform.environment['AIRCLONE_RCLONE'] ?? '';
  late FakeS3 fake;
  late Directory temp;
  late HttpRcloneClient client;

  setUp(() async {
    fake = FakeS3();
    await fake.start();
    temp = Directory.systemTemp.createTempSync('airclone-bigfolder-');
    final config = File('${temp.path}/r.conf')
      ..writeAsStringSync('''
[F]
type = s3
provider = Other
endpoint = ${fake.endpoint}
access_key_id = x
secret_access_key = y
force_path_style = true
list_version = 2
''');
    client = HttpRcloneClient(
      instanceTag: 'bigfold',
      rclonePath: exe,
      configPath: config.path,
    );
    await client.start();
  });

  tearDown(() async {
    await client.quit();
    await fake.close();
    temp.deleteSync(recursive: true);
  });

  test('2000 files with 30ms per HEAD list with no HEAD at all', () async {
    for (var i = 0; i < 2000; i++) {
      fake.put('b', 'f${i.toString().padLeft(5, '0')}', [1, 2, 3]);
    }
    fake.headDelay = const Duration(milliseconds: 30);
    fake.headRequests = 0;
    final sw = Stopwatch()..start();
    final files = await FolderListJob(
      client: client,
      remote: _s3Remote,
      folder: 'b',
    ).run();
    sw.stop();
    expect(files, hasLength(2000));
    expect(fake.headRequests, 0);
    expect(sw.elapsed, lessThan(const Duration(seconds: 3)));
    // The server date is shown, not a HEAD-read metadata date.
    expect(files.first.modTime, DateTime.utc(2020, 1, 1));
    // One Fs exists (the salted browse one) after the fast listing.
    expect((await client.rpc('fscache/entries', {}))['entries'], 1);
    // And the plain remote Fs is not poisoned by the listing Fs: a plain
    // call creates a second entry and still HEADs (it fails under the 1s
    // probe timeout only because 2000 heads at 30ms take a minute).
    fake.headRequests = 0;
    try {
      await client
          .rpc('operations/list', {
            'fs': 'F:b',
            'remote': '',
            'opt': browseListOpt(),
          })
          .timeout(const Duration(milliseconds: 600));
    } catch (_) {}
    expect(fake.headRequests, greaterThan(0));
    expect((await client.rpc('fscache/entries', {}))['entries'], 2);
  }, skip: exe.isEmpty ? 'AIRCLONE_RCLONE' : false);

  test(
    'a sync after the fast listing compares real metadata dates, not server dates',
    () async {
      final local = Directory('${temp.path}/src')..createSync();
      final file = File('${local.path}/a.txt')..writeAsStringSync('hello');
      final when = DateTime.utc(2026, 3, 4, 5, 6, 7);
      file.setLastModifiedSync(when);

      // Upload with the plain remote (real dates, metadata mtime stored).
      await _sync(client, '${local.path}/', 'F:b');
      final obj = fake.object('b', 'a.txt');
      expect(obj, isNotNull);
      expect(utf8.decode(obj!.bytes), 'hello');
      expect(obj.metadata['mtime'], isNotNull);
      // Server/upload date differs from the file's real date.
      obj.serverDate = DateTime.utc(2020, 1, 1);

      // Assistant-style listing (listFolder with remote) is salted too:
      // no HEAD, shows the upload date, and does not poison the plain Fs.
      fake.headRequests = 0;
      final listed = await listFolder(
        client,
        _s3Remote.fs,
        'b',
        remote: _s3Remote,
      );
      expect(fake.headRequests, 0);
      expect(listed.single.name, 'a.txt');
      expect(listed.single.modTime, DateTime.utc(2020, 1, 1));

      // A plain stat/listing still gets the real metadata time from a HEAD.
      final plain = await FolderListJob(
        client: client,
        remote: _s3Remote,
        folder: 'b',
        fs: realDateListFs(_s3Remote),
        opt: browseListOpt(),
      ).run();
      expect(fake.headRequests, greaterThan(0));
      expect(plain.single.modTime, isNotNull);
      expect(plain.single.modTime!.year, 2026);

      // Sync must compare the real date (2026) with the local file (2026), so
      // it has nothing to copy: no PUT, no LastModified mismatch.
      final putsBefore = fake.putRequests;
      await _sync(client, '${local.path}/', 'F:b');
      expect(fake.putRequests, putsBefore);
      expect(utf8.decode(fake.object('b', 'a.txt')!.bytes), 'hello');

      // A changed local file with the SAME size must be copied: the sync still
      // compares real dates/content, not the server date.
      file
        ..writeAsStringSync('world')
        ..setLastModifiedSync(when.add(const Duration(seconds: 1)));
      await _sync(client, '${local.path}/', 'F:b');
      expect(fake.putRequests, putsBefore + 1);
      expect(utf8.decode(fake.object('b', 'a.txt')!.bytes), 'world');

      // And the background date job returns the real date too.
      final dates = await RealDatesJob(
        client: client,
        remote: _s3Remote,
        folder: 'b',
      ).run();
      expect(dates['b/a.txt']?.year, 2026);
    },
    skip: exe.isEmpty ? 'AIRCLONE_RCLONE' : false,
  );

  test(
    'salt works when the user config already sets no_head_object = true',
    () async {
      final config2 = File('${temp.path}/salt.conf')
        ..writeAsStringSync('''
[F]
type = s3
provider = Other
endpoint = ${fake.endpoint}
access_key_id = x
secret_access_key = y
force_path_style = true
list_version = 2
no_head_object = true
''');
      final client2 = HttpRcloneClient(
        instanceTag: 'saltfold',
        rclonePath: exe,
        configPath: config2.path,
      );
      await client2.start();
      addTearDown(client2.quit);
      for (var i = 0; i < 50; i++) {
        fake.put('b', 'f$i', [1, 2, 3]);
      }
      fake.headDelay = const Duration(milliseconds: 30);
      fake.headRequests = 0;
      final files = await FolderListJob(
        client: client2,
        remote: _s3Remote,
        folder: 'b',
      ).run();
      expect(files, hasLength(50));
      expect(fake.headRequests, 0);
      expect((await client2.rpc('fscache/entries', {}))['entries'], 1);
      try {
        await client2
            .rpc('operations/list', {
              'fs': 'F:b',
              'remote': '',
              'opt': browseListOpt(),
            })
            .timeout(const Duration(milliseconds: 500));
      } catch (_) {}
      expect(fake.headRequests, greaterThan(0));
      expect((await client2.rpc('fscache/entries', {}))['entries'], 2);
    },
    skip: exe.isEmpty ? 'AIRCLONE_RCLONE' : false,
  );
}

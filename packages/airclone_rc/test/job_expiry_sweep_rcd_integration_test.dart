@TestOn('vm')
library;

import 'dart:async';
import 'dart:io';

import 'package:airclone_rc/airclone_rc.dart';
import 'package:test/test.dart';

/// Live rclone rcd against the finished-job sweep. OPT-IN: set
/// `AIRCLONE_RCLONE` to an rclone 1.76.1 or newer executable.
void main() {
  final rclonePath = Platform.environment['AIRCLONE_RCLONE'];
  final skip = (rclonePath == null || rclonePath.isEmpty)
      ? 'set AIRCLONE_RCLONE to an rclone binary to run'
      : (!File(rclonePath).existsSync()
            ? 'rclone not found at $rclonePath'
            : false);

  const tag = 'sweeplive';
  const bigCount = 6000;
  const threshold = 400 * 1024;
  const shortSeconds = 2;
  const waitSeconds = 12;
  const normalNs = 24 * 60 * 60 * 1000000000;
  const shortNs = shortSeconds * 1000000000;

  RcJobExpirySweep sweepFor(RcJobSweepSend send, bool Function()? blocked) =>
      RcJobExpirySweep(
        send: send,
        normalExpire: '24h',
        sweepsBlocked: blocked,
        thresholdBytes: threshold,
        shortExpire: const Duration(seconds: shortSeconds),
        wait: const Duration(seconds: waitSeconds),
        restoreWait: const Duration(seconds: 2),
        retry: const Duration(seconds: 1),
      );

  Future<HttpRcloneClient> startClient(
    Directory home, {
    List<String> extraArgs = const [],
  }) async {
    final conf = File('${home.path}/rclone.conf')..writeAsStringSync('');
    final client = HttpRcloneClient(
      instanceTag: tag,
      rclonePath: rclonePath ?? 'rclone',
      configPath: conf.path,
      extraArgs: extraArgs,
      jobSweepFactory: sweepFor,
    );
    addTearDown(client.quit);
    await client.start();
    return client;
  }

  String makeFiles(Directory home, String name, int count) {
    final dir = Directory('${home.path}/$name')..createSync(recursive: true);
    for (var i = 0; i < count; i++) {
      File('${dir.path}/f$i.txt').writeAsStringSync('x');
    }
    return dir.path;
  }

  Future<int> jobExpireNs(HttpRcloneClient client) async {
    final options = await client.rpc('options/get');
    final rc = options['rc'] as Map;
    return (rc['JobExpireDuration'] as num).toInt();
  }

  Future<int> waitExpireNs(
    HttpRcloneClient client,
    int wanted,
    Duration timeout,
  ) async {
    final deadline = DateTime.now().add(timeout);
    var last = -1;
    while (DateTime.now().isBefore(deadline)) {
      last = await jobExpireNs(client);
      if (last == wanted) return last;
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    return last;
  }

  Future<int> biggestFinished(HttpRcloneClient client) async {
    final listed = await client.rpc('job/list');
    final ids = [
      for (final id in (listed['finishedIds'] as List? ?? const []))
        if (id is num) id.toInt(),
    ];
    return ids.reduce((a, b) => a > b ? a : b);
  }

  Future<List<int>> finishedIds(HttpRcloneClient client) async {
    final listed = await client.rpc('job/list');
    return [
      for (final id in (listed['finishedIds'] as List? ?? const []))
        if (id is num) id.toInt(),
    ];
  }

  group('finished job expiry sweep (live rclone rcd)', skip: skip, () {
    test(
      'a big listing is gone from job/list after a swept expiry, and 24h returns',
      () async {
        final home = Directory.systemTemp.createTempSync('airclone-sweep-a');
        addTearDown(() => home.deleteSync(recursive: true));
        // The user's extra flag is overridden by our normal 24h, as before.
        final client = await startClient(
          home,
          extraArgs: const ['--rc-job-expire-duration', '1h'],
        );
        final big = makeFiles(home, 'big', bigCount);
        expect(await jobExpireNs(client), normalNs);

        final listed = await client.rpc('operations/list', {
          'fs': big,
          'remote': '',
          'opt': const {'recurse': true, 'noModTime': true},
        });
        expect((listed['list'] as List).length, greaterThanOrEqualTo(bigCount));
        final listingJob = await biggestFinished(client);
        expect(
          await waitExpireNs(client, shortNs, const Duration(seconds: 3)),
          shortNs,
        );

        var gone = false;
        final deadline = DateTime.now().add(const Duration(seconds: 25));
        while (DateTime.now().isBefore(deadline)) {
          final now = await finishedIds(client);
          if (!now.contains(listingJob)) {
            gone = true;
            break;
          }
          await Future<void>.delayed(const Duration(milliseconds: 300));
        }
        expect(gone, isTrue, reason: 'listing job $listingJob never expired');
        await expectLater(
          client.rpc('job/status', {'jobid': listingJob}),
          throwsA(
            isA<RcloneException>().having(
              (e) => e.message,
              'message',
              contains('job not found'),
            ),
          ),
        );

        // The sweep's wait ends and 24h is put back.
        await Future<void>.delayed(const Duration(seconds: 3));
        expect(await jobExpireNs(client), normalNs);
      },
      timeout: const Timeout(Duration(seconds: 60)),
    );

    test(
      'a finished _async copy not yet asked for holds the sweep, then is read',
      () async {
        final home = Directory.systemTemp.createTempSync('airclone-sweep-b');
        addTearDown(() => home.deleteSync(recursive: true));
        final client = await startClient(home);
        final src = Directory('${home.path}/src')..createSync();
        final dst = Directory('${home.path}/dst')..createSync();
        File('${src.path}/hello.txt').writeAsStringSync('kept');
        final big = makeFiles(home, 'big', bigCount);

        final started = await client.rpc('sync/copy', {
          'srcFs': src.path,
          'dstFs': dst.path,
          '_async': true,
        });
        final copyJob = (started['jobid'] as num).toInt();
        // Let it finish without asking job/status.
        final deadline = DateTime.now().add(const Duration(seconds: 10));
        while (DateTime.now().isBefore(deadline)) {
          if ((await finishedIds(client)).contains(copyJob)) break;
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        expect(await finishedIds(client), contains(copyJob));
        expect(File('${dst.path}/hello.txt').readAsStringSync(), 'kept');

        // A big listing would trigger a sweep, but the unread copy job holds it.
        await client.rpc('operations/list', {
          'fs': big,
          'remote': '',
          'opt': const {'recurse': true, 'noModTime': true},
        });
        await Future<void>.delayed(const Duration(milliseconds: 500));
        expect(await jobExpireNs(client), normalNs);
        expect(await finishedIds(client), contains(copyJob));

        // The result is still readable when its caller finally asks.
        final status = await client.rpc('job/status', {'jobid': copyJob});
        expect(status['finished'], isTrue);
        expect(status['success'], isTrue);
      },
      timeout: const Timeout(Duration(seconds: 30)),
    );

    test('a transfer running through a sweep ends normally', () async {
      final home = Directory.systemTemp.createTempSync('airclone-sweep-c');
      addTearDown(() => home.deleteSync(recursive: true));
      final client = await startClient(home);
      final big = makeFiles(home, 'big', bigCount);
      final src = Directory('${home.path}/src')..createSync();
      final dst = Directory('${home.path}/dst')..createSync();
      for (var i = 0; i < 800; i++) {
        File('${src.path}/t$i.txt').writeAsStringSync('payload $i');
      }

      await client.rpc('operations/list', {
        'fs': big,
        'remote': '',
        'opt': const {'recurse': true, 'noModTime': true},
      });
      // The sweep is active (2s for 12s in this test).
      expect(
        await waitExpireNs(client, shortNs, const Duration(seconds: 3)),
        shortNs,
      );

      await client.rpc('sync/copy', {'srcFs': src.path, 'dstFs': dst.path});
      expect(Directory(dst.path).listSync().length, 800);
      expect(File('${dst.path}/t799.txt').readAsStringSync(), 'payload 799');
    }, timeout: const Timeout(Duration(seconds: 30)));
  });
}

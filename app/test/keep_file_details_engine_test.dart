/// The real engine on local folders: with "Keep file details" on, a copied
/// file keeps its permissions (0755 and 0400), and bisync honours `_config`
/// over RC. Opt-in: set AIRCLONE_RCLONE to an rclone 1.76.1 executable. Uses
/// its own temp folders and `--config` file, never the user's config.
library;

import 'dart:io';

import 'package:airclone/src/state/transfer_options.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_test/flutter_test.dart';

final _exe = Platform.environment['AIRCLONE_RCLONE'] ?? '';

int _mode(String path) => File(path).statSync().mode & 0x1FF;

Future<Map<String, dynamic>> _run(
  HttpRcloneClient client,
  ({String method, Map<String, dynamic> params}) call,
) async {
  final res = await client.rpc(call.method, call.params);
  final jobid = (res['jobid'] as num).toInt();
  final deadline = DateTime.now().add(const Duration(seconds: 30));
  Map<String, dynamic> status = const {};
  while (DateTime.now().isBefore(deadline)) {
    status = await client.rpc('job/status', {'jobid': jobid});
    if (status['finished'] == true) return status;
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  fail('rclone job $jobid did not finish: $status');
}

void main() {
  final skip = _exe.isEmpty
      ? 'AIRCLONE_RCLONE'
      : (Platform.isWindows ? 'Unix file modes' : false);
  group('keep file details with the real engine', skip: skip, () {
    late Directory home;
    late HttpRcloneClient client;

    void putSrc(String dir) {
      File('$dir/script.sh')
        ..createSync(recursive: true)
        ..writeAsStringSync('#!/bin/sh\necho hi\n');
      File('$dir/readonly.txt').writeAsStringSync('leave me\n');
      Process.runSync('chmod', ['755', '$dir/script.sh']);
      Process.runSync('chmod', ['400', '$dir/readonly.txt']);
    }

    setUp(() async {
      HttpOverrides.global = null;
      home = Directory.systemTemp.createTempSync('airclone-keepdetails');
      final conf = File('${home.path}/r.conf')..writeAsStringSync('');
      client = HttpRcloneClient(
        instanceTag: 'keepdetailstest',
        rclonePath: _exe,
        configPath: conf.path,
      );
      await client.start();
    });

    tearDown(() async {
      await client.quit();
      try {
        home.deleteSync(recursive: true);
      } catch (_) {
        // A read-only file can linger for a beat on some platforms.
      }
    });

    test('copy with keepFileDetails on keeps 0755 and 0400', () async {
      final src = Directory('${home.path}/src')..createSync();
      final dst = Directory('${home.path}/dst')..createSync();
      putSrc(src.path);

      final status = await _run(
        client,
        buildRcCall(
          const TransferOptions(keepFileDetails: true),
          src.path,
          dst.path,
        ),
      );
      expect(status['success'], isTrue, reason: '${status['error']}');
      expect(_mode('${dst.path}/script.sh'), 0x1ED); // 0755
      expect(_mode('${dst.path}/readonly.txt'), 0x100); // 0400
    });

    test('bisync honours _config Metadata over RC', () async {
      final p1 = Directory('${home.path}/p1')..createSync();
      final p2 = Directory('${home.path}/p2')..createSync();
      putSrc(p1.path);

      final call = buildRcCall(
        const TransferOptions(mode: TransferMode.bisync, keepFileDetails: true),
        p1.path,
        p2.path,
        resync: true,
      );
      expect(call.params['_config'], {'Metadata': true});

      final status = await _run(client, call);
      expect(status['success'], isTrue, reason: '${status['error']}');
      expect(_mode('${p2.path}/script.sh'), 0x1ED); // 0755
      expect(_mode('${p2.path}/readonly.txt'), 0x100); // 0400
    });
  });
}

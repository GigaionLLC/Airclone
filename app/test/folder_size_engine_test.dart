// The size of a folder whose listing takes longer than one answer may, from a
// real engine: set AIRCLONE_RCLONE to an rclone executable. It runs with a config
// of its own, and reads from a server in this test that takes its time.
import 'dart:io';

import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/file_ops.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// flutter_test's binding also defines `EnginePhase`; hide it so ours wins.
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

class _Ready extends EngineController {
  _Ready(this._client);
  final RcloneClient _client;
  @override
  EngineUi build() => EngineUi(phase: EnginePhase.ready, client: _client);
}

void main() {
  final exe = Platform.environment['AIRCLONE_RCLONE'] ?? '';
  test('a slow folder gets its size', () async {
    final home = Directory.systemTemp.createTempSync('airclone-size');
    var asked = 0;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((r) async {
      final path = r.uri.path;
      asked++;
      if (path.endsWith('/')) {
        await Future<void>.delayed(const Duration(seconds: 3));
        r.response.headers.contentType = ContentType.html;
        r.response.write(
          path == '/' || path.startsWith('/deep')
              ? '<a href="in/">in/</a>'
              : '<a href="a.bin">a.bin</a>',
        );
      } else {
        r.response.contentLength = 5;
        if (r.method != 'HEAD') r.response.write('12345');
      }
      await r.response.close();
    });
    final client = HttpRcloneClient(
      instanceTag: 'sizetest',
      rclonePath: exe,
      configPath: (File('${home.path}/r.conf')..createSync()).path,
      // 30 seconds in the app.
      requestTimeout: const Duration(seconds: 1),
    );
    await client.start();
    addTearDown(() async {
      await client.quit();
      await server.close(force: true);
      home.deleteSync(recursive: true);
    });
    final c = ProviderContainer(
      overrides: [engineControllerProvider.overrideWith(() => _Ready(client))],
    );
    addTearDown(c.dispose);
    final ops = c.read(fileOpsProvider);
    final at = ':http,url="http://127.0.0.1:${server.port}/":';
    final (count, bytes, sizeless: _) = await ops.folderSize(at);
    expect((count, bytes), (1, 5));

    // This one has no end, and is given up.
    final job = CompareJob();
    final size = ops.folderSize('${at}deep', job: job);
    final stopped = expectLater(size, throwsA(isA<RcloneException>()));
    await Future<void>.delayed(const Duration(seconds: 7));
    await job.cancel();
    await stopped;
    final now = asked;
    await Future<void>.delayed(const Duration(seconds: 7));
    expect(asked, now, reason: 'the engine has stopped too');
  }, skip: exe.isEmpty ? 'AIRCLONE_RCLONE' : false);
}

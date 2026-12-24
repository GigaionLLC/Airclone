import 'dart:convert';
import 'dart:io';

import 'package:airclone_rc/airclone_rc.dart';
import 'package:test/test.dart';

void main() {
  test('what rclone would pack arrives as it is, and can be ended', () async {
    // As `rclone serve http`: packed for those who can unpack it.
    final up = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    up.listen((req) async {
      final packs = (req.headers.value('accept-encoding') ?? '').contains(
        'gzip',
      );
      final body = utf8.encode('hello');
      if (packs) req.response.headers.set('content-encoding', 'gzip');
      req.response.add(packs ? gzip.encode(body) : body);
      await req.response.close();
    });
    final asked = <(String, Object?)>[];
    final cache = await Directory.systemTemp.createTemp('object-server-');
    final server = LibrcloneObjectServer(
      cacheDir: cache.path,
      rpc: (method, [params]) async {
        asked.add((method, params?['id'] ?? params?['fs']));
        return method == 'serve/start'
            ? {'id': 'http-1', 'addr': '127.0.0.1:${up.port}'}
            : <String, dynamic>{};
      },
    );
    await server.start();
    addTearDown(() async {
      await server.stop();
      await up.close(force: true);
      await cache.delete(recursive: true);
    });

    final at = server.objectRef('nas:', 'one.txt');
    final web = HttpClient()..autoUncompress = false;
    final ask = await web.getUrl(Uri.parse(at.url));
    at.headers.forEach(ask.headers.set);
    final answer = await ask.close();
    expect(await utf8.decodeStream(answer), 'hello');
    web.close();

    await server.forget('na:');
    expect(asked, [('serve/start', 'nas:')]);
    await server.forget('nas:');
    expect(asked.last, ('serve/stop', 'http-1'));
  });
}

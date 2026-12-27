import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:airclone/src/webui/webui_copy_url.dart';
import 'package:airclone/src/webui/webui_param_guards.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _Handle = Future<void> Function(HttpRequest request);

class _Upstream {
  _Upstream(this.handle);
  final _Handle handle;
  late HttpServer server;
  final paths = <String>[];

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      paths.add(Uri.decodeComponent(request.uri.path));
      try {
        await handle(request);
      } catch (_) {
        try {
          await request.response.close();
        } catch (_) {}
      }
    });
  }

  int get port => server.port;
  Future<void> close() => server.close(force: true);
}

HostLookup _lookup(Map<String, String> ips) => (host) async {
  final ip = ips[host];
  if (ip == null) throw SocketException('no such host $host');
  return [InternetAddress(ip)];
};

CopyUrlClientFactory _loopback(int port) => (uri, addresses) {
  final client = HttpClient()
    ..findProxy = ((_) => 'DIRECT')
    ..autoUncompress = false;
  client.connectionFactory = (url, proxyHost, proxyPort) =>
      Socket.startConnect(InternetAddress.loopbackIPv4, port);
  return client;
};

Future<void> _reply(
  HttpRequest request, {
  int status = 200,
  String body = '',
  Map<String, String> headers = const {},
}) async {
  request.response.statusCode = status;
  final bytes = utf8.encode(body);
  if (status != 204) request.response.headers.contentLength = bytes.length;
  headers.forEach(request.response.headers.set);
  if (bytes.isNotEmpty) request.response.add(bytes);
  await request.response.close();
}

void main() {
  group('the copyurl fetch', () {
    test('follows redirects and serves the final response once', () async {
      final upstream = _Upstream((request) async {
        if (request.uri.path == '/start') {
          request.response.statusCode = HttpStatus.found;
          request.response.headers.set(
            HttpHeaders.locationHeader,
            '/dir/final%20name.bin?x=1',
          );
          await request.response.close();
          return;
        }
        if (Uri.decodeComponent(request.uri.path) == '/dir/final name.bin') {
          await _reply(
            request,
            body: 'hello world',
            headers: const {
              'content-type': 'application/octet-stream',
              HttpHeaders.lastModifiedHeader: 'Wed, 21 Oct 2015 07:28:00 GMT',
              'content-disposition': 'attachment; filename="from-header.txt"',
            },
          );
          return;
        }
        await _reply(request, status: 404, body: 'no');
      });
      await upstream.start();
      addTearDown(upstream.close);
      final lookup = _lookup({'public.test': '93.184.216.34'});

      final session = await openCopyUrl(
        params: {
          'url': 'http://public.test:${upstream.port}/start',
          'autoFilename': true,
        },
        lookup: lookup,
        clientFactory: _loopback(upstream.port),
        timeout: const Duration(seconds: 5),
      );
      addTearDown(session.close);

      expect(upstream.paths, ['/start', '/dir/final name.bin']);
      final oneTime = Uri.parse(session.url);
      expect(oneTime.host, '127.0.0.1');
      expect(oneTime.port, isNot(upstream.port));
      expect(oneTime.pathSegments.last, 'final name.bin');
      expect(session.token, hasLength(43));
      expect(
        base64Url
            .decode(
              '${session.token}${'=' * ((4 - session.token.length % 4) % 4)}',
            )
            .length,
        32,
      );

      final probe = HttpClient();
      addTearDown(() => probe.close(force: true));
      final origin = 'http://127.0.0.1:${oneTime.port}';
      final wrong = await (await probe.getUrl(
        Uri.parse('$origin/${session.token}/wrong'),
      )).close();
      expect(wrong.statusCode, HttpStatus.notFound);
      await wrong.drain<void>();

      final head = await probe.openUrl('HEAD', Uri.parse(session.url));
      final headResponse = await head.close();
      expect(headResponse.statusCode, HttpStatus.notFound);
      await headResponse.drain<void>();

      final response = await (await probe.getUrl(
        Uri.parse(session.url),
      )).close();
      expect(response.statusCode, HttpStatus.ok);
      expect(
        response.headers.value('last-modified'),
        'Wed, 21 Oct 2015 07:28:00 GMT',
      );
      expect(
        response.headers.value('content-disposition'),
        'attachment; filename="from-header.txt"',
      );
      expect(
        response.headers.contentType?.mimeType,
        'application/octet-stream',
      );
      expect(response.contentLength, 11);
      expect(await utf8.decoder.bind(response).join(), 'hello world');

      Object? second;
      try {
        final again = await (await probe.getUrl(
          Uri.parse(session.url),
        )).close();
        second = again.statusCode;
        await again.drain<void>();
      } catch (e) {
        second = e;
      }
      expect(second, isNot(HttpStatus.ok));

      await session.close();
      await expectLater(
        probe.getUrl(Uri.parse(session.url)).then((r) => r.close()),
        throwsA(anything),
      );
    });

    test('every redirect hop is checked for a public address', () async {
      for (final target in [
        'http://internal.test/secret',
        'http://169.254.169.254/latest/meta-data/',
        'http://127.0.0.1:1/',
        'http://[::1]/',
      ]) {
        final upstream = _Upstream((request) async {
          request.response.statusCode = HttpStatus.found;
          request.response.headers.set(HttpHeaders.locationHeader, target);
          await request.response.close();
        });
        await upstream.start();
        addTearDown(upstream.close);
        await expectLater(
          openCopyUrl(
            params: {'url': 'http://public.test:${upstream.port}/start'},
            lookup: _lookup({
              'public.test': '93.184.216.34',
              'internal.test': '10.0.0.5',
            }),
            clientFactory: _loopback(upstream.port),
            timeout: const Duration(seconds: 5),
          ),
          throwsA(
            isA<CopyUrlRefusal>().having(
              (e) => e.message,
              'message',
              kCopyUrlPrivateRefusal,
            ),
          ),
          reason: target,
        );
        expect(upstream.paths, ['/start'], reason: target);
      }
    });

    test('https to http is refused, and other schemes too', () async {
      var redirected = false;
      final upstream = _Upstream((request) async {
        if (request.uri.path == '/file.txt') {
          await _reply(request, body: 'plain');
          return;
        }
        request.response.statusCode = HttpStatus.found;
        request.response.headers.set(
          HttpHeaders.locationHeader,
          redirected
              ? 'file:///etc/passwd'
              : 'http://public.test:${request.connectionInfo!.localPort}/file.txt',
        );
        await request.response.close();
      });
      await upstream.start();
      addTearDown(upstream.close);
      final lookup = _lookup({'public.test': '93.184.216.34'});
      await expectLater(
        openCopyUrl(
          params: {'url': 'https://public.test:${upstream.port}/start'},
          lookup: lookup,
          clientFactory: _loopback(upstream.port),
          timeout: const Duration(seconds: 5),
        ),
        throwsA(
          isA<CopyUrlRefusal>().having(
            (e) => e.message,
            'message',
            contains('https to http'),
          ),
        ),
      );
      expect(upstream.paths, ['/start']);

      redirected = true;
      upstream.paths.clear();
      await expectLater(
        openCopyUrl(
          params: {'url': 'http://public.test:${upstream.port}/start'},
          lookup: lookup,
          clientFactory: _loopback(upstream.port),
          timeout: const Duration(seconds: 5),
        ),
        throwsA(
          isA<CopyUrlRefusal>().having(
            (e) => e.message,
            'message',
            'Only http and https URLs can be fetched.',
          ),
        ),
      );
      expect(upstream.paths, ['/start']);
    });

    test('stops after ten redirects', () async {
      final upstream = _Upstream((request) async {
        request.response.statusCode = HttpStatus.movedPermanently;
        request.response.headers.set(HttpHeaders.locationHeader, '/loop');
        await request.response.close();
      });
      await upstream.start();
      addTearDown(upstream.close);
      await expectLater(
        openCopyUrl(
          params: {'url': 'http://public.test:${upstream.port}/loop'},
          lookup: _lookup({'public.test': '93.184.216.34'}),
          clientFactory: _loopback(upstream.port),
          timeout: const Duration(seconds: 5),
        ),
        throwsA(
          isA<CopyUrlFailure>().having(
            (e) => e.message,
            'message',
            contains('too many times'),
          ),
        ),
      );
      expect(upstream.paths, hasLength(11));
    });

    test(
      'a redirect without a target and an unreachable link fail readably',
      () async {
        final upstream = _Upstream((request) async {
          request.response.statusCode = HttpStatus.found;
          await request.response.close();
        });
        await upstream.start();
        addTearDown(upstream.close);
        await expectLater(
          openCopyUrl(
            params: {'url': 'http://public.test:${upstream.port}/start'},
            lookup: _lookup({'public.test': '93.184.216.34'}),
            clientFactory: _loopback(upstream.port),
            timeout: const Duration(seconds: 5),
          ),
          throwsA(
            isA<CopyUrlFailure>().having(
              (e) => e.message,
              'message',
              'The link redirected to nowhere.',
            ),
          ),
        );

        final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
        final deadPort = socket.port;
        await socket.close();
        await expectLater(
          openCopyUrl(
            params: {'url': 'http://public.test:$deadPort/x'},
            lookup: _lookup({'public.test': '93.184.216.34'}),
            clientFactory: _loopback(deadPort),
            timeout: const Duration(seconds: 2),
          ),
          throwsA(
            isA<CopyUrlFailure>().having(
              (e) => e.message,
              'message',
              'Could not reach public.test.',
            ),
          ),
        );
        await expectLater(
          openCopyUrl(
            params: {'url': 'http://nope.test/x'},
            lookup: _lookup({}),
            clientFactory: _loopback(deadPort),
            timeout: const Duration(seconds: 2),
          ),
          throwsA(
            isA<CopyUrlRefusal>().having(
              (e) => e.message,
              'message',
              'Could not resolve nope.test.',
            ),
          ),
        );
      },
    );

    test('autoFilename takes the last path segment as rclone does', () async {
      final upstream = _Upstream((request) async {
        await _reply(request, body: 'x');
      });
      await upstream.start();
      addTearDown(upstream.close);
      final lookup = _lookup({'public.test': '93.184.216.34'});
      final factory = _loopback(upstream.port);
      for (final (path, name) in [
        ('/dir/a%20b.txt?x=1', 'a b.txt'),
        ('/dir/', 'dir'),
        ('/x%2Fy.txt', 'y.txt'),
      ]) {
        final session = await openCopyUrl(
          params: {
            'url': 'http://public.test:${upstream.port}$path',
            'autoFilename': true,
          },
          lookup: lookup,
          clientFactory: factory,
          timeout: const Duration(seconds: 5),
        );
        expect(Uri.parse(session.url).pathSegments.last, name, reason: path);
        await session.close();
      }
      await expectLater(
        openCopyUrl(
          params: {
            'url': 'http://public.test:${upstream.port}/',
            'autoFilename': true,
          },
          lookup: lookup,
          clientFactory: factory,
          timeout: const Duration(seconds: 5),
        ),
        throwsA(
          isA<CopyUrlFailure>().having(
            (e) => e.message,
            'message',
            contains("file name wasn't found in url"),
          ),
        ),
      );

      final withHeader = _Upstream((request) async {
        await _reply(
          request,
          body: 'x',
          headers: const {
            'content-disposition': 'attachment; filename="from-header.txt"',
          },
        );
      });
      await withHeader.start();
      addTearDown(withHeader.close);
      final named = await openCopyUrl(
        params: {
          'url': 'http://public.test:${withHeader.port}/',
          'autoFilename': true,
          'headerFilename': true,
        },
        lookup: lookup,
        clientFactory: _loopback(withHeader.port),
        timeout: const Duration(seconds: 5),
      );
      addTearDown(named.close);
      final probe = HttpClient();
      addTearDown(() => probe.close(force: true));
      final response = await (await probe.getUrl(Uri.parse(named.url))).close();
      expect(
        response.headers.value('content-disposition'),
        'attachment; filename="from-header.txt"',
      );
      await response.drain<void>();
    });

    test('a session that is never read times out and goes away', () async {
      final upstream = _Upstream((request) async {
        await _reply(request, body: 'x');
      });
      await upstream.start();
      addTearDown(upstream.close);
      var closed = false;
      final session = await openCopyUrl(
        params: {'url': 'http://public.test:${upstream.port}/file.txt'},
        lookup: _lookup({'public.test': '93.184.216.34'}),
        clientFactory: _loopback(upstream.port),
        timeout: const Duration(milliseconds: 150),
        onClosed: (_) => closed = true,
      );
      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(closed, isTrue);
      final probe = HttpClient();
      addTearDown(() => probe.close(force: true));
      await expectLater(
        probe.getUrl(Uri.parse(session.url)).then((request) => request.close()),
        throwsA(anything),
      );
    });

    test('the pinned connection uses the checked address', () async {
      final seen = <String>[];
      Future<ConnectionTask<Socket>> pending(
        InternetAddress address,
        int port,
      ) async {
        seen.add('${address.address}:$port');
        return ConnectionTask.fromSocket<Socket>(
          Completer<Socket>().future,
          () {},
        );
      }

      final task = await copyUrlPinnedConnection(
        Uri.parse('http://public.test:8080/x'),
        [InternetAddress('93.184.216.34')],
        connect: pending,
      );
      expect(seen, ['93.184.216.34:8080']);
      task.cancel();

      seen.clear();
      final secure = await copyUrlPinnedConnection(
        Uri.parse('https://public.test/x'),
        [InternetAddress('93.184.216.34')],
        connect: pending,
      );
      expect(seen, ['93.184.216.34:443']);
      secure.cancel();
    });
  });

  final exe = Platform.environment['AIRCLONE_RCLONE'] ?? '';
  group(
    'with the real engine',
    skip: exe.isEmpty ? 'AIRCLONE_RCLONE' : false,
    () {
      late Directory home;
      late HttpRcloneClient client;
      setUp(() async {
        home = Directory.systemTemp.createTempSync('airclone-copyurl');
        addTearDown(() => home.deleteSync(recursive: true));
        Directory('${home.path}/out').createSync();
        File(
          '${home.path}/r.conf',
        ).writeAsStringSync('[local]\ntype = local\n');
        client = HttpRcloneClient(
          instanceTag: 'copyurl-test',
          rclonePath: exe,
          configPath: '${home.path}/r.conf',
        );
        await client.start();
        addTearDown(client.quit);
      });

      Future<void> waitJob(int id, {bool success = true}) async {
        for (var i = 0; i < 200; i++) {
          final st = await client.rpc('job/status', {'jobid': id});
          if (st['finished'] == true) {
            if (success) {
              expect(st['success'], isTrue, reason: '${st['error']}');
            }
            return;
          }
          await Future<void>.delayed(const Duration(milliseconds: 25));
        }
        fail('job $id did not finish');
      }

      test(
        'with _async the file is whole and the session closes after serving',
        () async {
          final body = List.generate(20000, (i) => '${i % 10}').join();
          final upstream = _Upstream((request) async {
            await _reply(request, body: body);
          });
          await upstream.start();
          addTearDown(upstream.close);
          final lookup = _lookup({'public.test': '93.184.216.34'});
          final factory = _loopback(upstream.port);
          var closed = false;
          final session = await openCopyUrl(
            params: {
              'url':
                  'http://public.test:${upstream.port}/dir/final%20name.bin?x=1',
              'autoFilename': true,
            },
            lookup: lookup,
            clientFactory: factory,
            timeout: const Duration(seconds: 5),
            onClosed: (_) => closed = true,
          );
          addTearDown(session.close);
          final res = await client.rpc('operations/copyurl', {
            'fs': 'local:${home.path}/out',
            'remote': '',
            'url': session.url,
            'autoFilename': true,
            'noClobber': true,
            '_async': true,
          });
          final jobid = res['jobid'];
          expect(jobid, isA<num>());
          await waitJob((jobid as num).toInt());
          final saved = File('${home.path}/out/final name.bin');
          expect(saved.existsSync(), isTrue);
          expect(saved.lengthSync(), body.length);
          expect(saved.readAsStringSync(), body);
          for (var i = 0; i < 100 && !closed; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 10));
          }
          expect(closed, isTrue);
        },
      );

      test(
        'noClobber with _async leaves nothing open after the timeout',
        () async {
          final existing = File('${home.path}/out/final name.bin')
            ..writeAsStringSync('old');
          final upstream = _Upstream((request) async {
            await _reply(request, body: 'new body');
          });
          await upstream.start();
          addTearDown(upstream.close);
          final lookup = _lookup({'public.test': '93.184.216.34'});
          final factory = _loopback(upstream.port);
          var closed = false;
          final session = await openCopyUrl(
            params: {
              'url':
                  'http://public.test:${upstream.port}/dir/final%20name.bin?x=1',
              'autoFilename': true,
            },
            lookup: lookup,
            clientFactory: factory,
            timeout: const Duration(milliseconds: 250),
            onClosed: (_) => closed = true,
          );
          addTearDown(session.close);
          final res = await client.rpc('operations/copyurl', {
            'fs': 'local:${home.path}/out',
            'remote': '',
            'url': session.url,
            'autoFilename': true,
            'noClobber': true,
            '_async': true,
          });
          final jobid = res['jobid'];
          expect(jobid, isA<num>());
          await waitJob((jobid as num).toInt(), success: false);
          expect(existing.readAsStringSync(), 'old');
          for (var i = 0; i < 100 && !closed; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 20));
          }
          expect(closed, isTrue);
          final probe = HttpClient();
          addTearDown(() => probe.close(force: true));
          await expectLater(
            probe
                .getUrl(Uri.parse(session.url))
                .then((request) => request.close()),
            throwsA(anything),
          );
        },
      );

      test('autoFilename, the header name and noClobber work', () async {
        final body = '0123456789' * 100;
        final upstream = _Upstream((request) async {
          await _reply(
            request,
            body: body,
            headers: const {
              'content-disposition': 'attachment; filename="header-name.txt"',
              HttpHeaders.lastModifiedHeader: 'Wed, 21 Oct 2015 07:28:00 GMT',
            },
          );
        });
        await upstream.start();
        addTearDown(upstream.close);
        final lookup = _lookup({'public.test': '93.184.216.34'});
        final factory = _loopback(upstream.port);
        final source =
            'http://public.test:${upstream.port}/dir/final%20name.bin?x=1';

        final first = await openCopyUrl(
          params: {'url': source, 'autoFilename': true},
          lookup: lookup,
          clientFactory: factory,
        );
        addTearDown(first.close);
        await client.rpc('operations/copyurl', {
          'fs': 'local:${home.path}/out',
          'remote': '',
          'url': first.url,
          'autoFilename': true,
          'noClobber': true,
        });
        final saved = File('${home.path}/out/final name.bin');
        expect(saved.existsSync(), isTrue);
        expect(saved.lengthSync(), body.length);

        final second = await openCopyUrl(
          params: {'url': source, 'autoFilename': true},
          lookup: lookup,
          clientFactory: factory,
        );
        addTearDown(second.close);
        await client.rpc('operations/copyurl', {
          'fs': 'local:${home.path}/out',
          'remote': '',
          'url': second.url,
          'autoFilename': true,
          'headerFilename': true,
          'noClobber': true,
        });
        final fromHeader = File('${home.path}/out/header-name.txt');
        expect(fromHeader.existsSync(), isTrue);
        expect(fromHeader.lengthSync(), body.length);

        final third = await openCopyUrl(
          params: {'url': source, 'autoFilename': true},
          lookup: lookup,
          clientFactory: factory,
        );
        addTearDown(third.close);
        await expectLater(
          client.rpc('operations/copyurl', {
            'fs': 'local:${home.path}/out',
            'remote': '',
            'url': third.url,
            'autoFilename': true,
            'noClobber': true,
          }),
          throwsA(isA<RcloneException>()),
        );
      });
    },
  );
}

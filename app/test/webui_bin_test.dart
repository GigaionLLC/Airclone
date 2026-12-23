// The bin for a browser: over a real socket, with both sides of it.
import 'dart:io';

import 'package:airclone/src/state/recycle_bin.dart';
import 'package:airclone/src/webui/webui_bin.dart';
import 'package:airclone/src/webui/webui_bin_client.dart';
import 'package:airclone/src/webui/webui_credentials.dart';
import 'package:airclone/src/webui/webui_options.dart';
import 'package:airclone/src/webui/webui_protocol.dart';
import 'package:airclone/src/webui/webui_server.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import 'support/fake_bin.dart';

/// Adds the cookie, which a browser does by itself.
class _Browser extends http.BaseClient {
  _Browser(this._inner);
  final http.Client _inner;
  String? cookie;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    if (cookie != null) request.headers['cookie'] = cookie!;
    return _inner.send(request);
  }
}

void main() {
  late Directory tlsDir;
  setUpAll(() => tlsDir = Directory.systemTemp.createTempSync('acl_webui_bin'));
  tearDownAll(() => tlsDir.deleteSync(recursive: true));

  Future<({WebBin bin, _Browser browser, Uri base})> serve(
    RecycleBin? bin, {
    bool signIn = true,
  }) async {
    final server = WebUiServer(
      options: const WebUiOptions(enabled: true, port: 0),
      credentials: const WebUiCredentials(username: 'a', password: 'b'),
      engineClient: () => throw StateError('the engine has no part in this'),
      tlsDir: tlsDir.path,
      log: (_, _, {detail}) {},
      bin: bin,
    );
    await server.start();
    addTearDown(server.stop);
    final browser = _Browser(
      IOClient(HttpClient()..badCertificateCallback = (_, _, _) => true),
    );
    addTearDown(browser.close);
    final base = Uri.parse('https://127.0.0.1:${server.boundPort}/');
    if (signIn) {
      final answer = await browser.post(
        base.resolve(kLoginApiPath),
        headers: {kWebUiCsrfHeader: '1', 'content-type': 'application/json'},
        body: '{"username":"a","password":"b"}',
      );
      browser.cookie = answer.headers['set-cookie']!.split(';').first;
    }
    return (
      bin: WebBin(client: browser, base: base),
      browser: browser,
      base: base,
    );
  }

  test('a desktop app lends its bin', () async {
    final host = FakeBin(
      name: 'Recycle Bin',
      answers: {
        'big.iso': const BinCheck.no('It is too big.'),
        'Windows': const BinCheck.never('Needed.'),
      },
      fails: {
        'full': const BinRefused('It is full.'),
        'open': const BinFailed('In use.'),
      },
    );
    final (:bin, browser: _, base: _) = await serve(host);
    expect(await bin.nameFor('C:/', ''), 'Recycle Bin');
    expect(
      await bin.check('C:/', [
        for (final p in ['a/b.txt', 'big.iso', 'Windows'])
          (path: p, isDir: false),
      ]),
      [
        const BinCheck.yes(),
        const BinCheck.no('It is too big.'),
        const BinCheck.never('Needed.'),
      ],
    );
    await bin.put('C:/', (path: 'a/b.txt', isDir: true));
    expect(host.held, ['C:/|a/b.txt/']);
    await expectLater(
      bin.put('C:/', (path: 'full', isDir: false)),
      throwsA(isA<BinRefused>().having((e) => e.why, 'why', 'It is full.')),
    );
    await expectLater(
      bin.put('C:/', (path: 'open', isDir: false)),
      throwsA(isA<BinFailed>().having((e) => e.why, 'why', 'In use.')),
    );
    // More than one question can hold.
    final many = [
      for (var i = 0; i < kMaxBinEntries + 3; i++) (path: '$i', isDir: false),
    ];
    expect(await bin.check('C:/', many), hasLength(many.length));
  });

  test('a server has none, and says so', () async {
    final (:bin, browser: _, base: _) = await serve(null);
    expect(await bin.nameFor('/', ''), isNull);
    final check = (await bin.check('/', [(path: 'a', isDir: false)])).single;
    expect(check.verdict, BinVerdict.no);
    expect(check.why, contains('server'));
    await expectLater(
      bin.put('/', (path: 'a', isDir: false)),
      throwsA(isA<BinRefused>()),
    );
  });

  test('nobody without a session or the header gets to it', () async {
    final host = FakeBin();
    final out = await serve(host, signIn: false);
    await expectLater(
      out.bin.put('/', (path: 'a', isDir: false)),
      throwsA(isA<BinFailed>()),
    );
    final signedIn = await serve(host);
    final answer = await signedIn.browser.post(
      signedIn.base.resolve(kBinPath),
      body: '{"do":"put","fs":"/","path":"a","isDir":false}',
    );
    expect(answer.statusCode, HttpStatus.forbidden);
    expect(host.held, isEmpty);
  });

  test('it takes a path on a disk and nothing else', () {
    Map<String, Object?> put(Object? fs, Object? path, [Object? dir = false]) =>
        {'do': 'put', 'fs': fs, 'path': path, 'isDir': dir};
    for (final ok in [
      put('/', 'a/b'),
      put('C:/', 'a'),
      put('/home/me/', '*'),
    ]) {
      expect(binViolation(ok), isNull, reason: '$ok');
    }
    for (final bad in [
      ...[put('drive:', 'a'), put(':sftp,ssh=x:', 'a'), put('', 'a')],
      ...[put(null, 'a'), put(const {}, 'a'), put(r'\\nas\x', 'a')],
      ...[put('/', ''), put('/', '..'), put('/', 'a/../b'), put('/', '/a')],
      ...[
        put('/', 'a\x00'),
        put('/', null),
        put('/', const ['a']),
      ],
      put('/', 'a', 'yes'),
      {'do': 'empty', 'fs': '/'},
      {'do': 'list', 'fs': '/'},
      {'fs': '/'},
      {'do': 'check', 'fs': '/', 'entries': 'a'},
      {
        'do': 'check',
        'fs': '/',
        'entries': [
          {'path': '..', 'isDir': false},
        ],
      },
      {
        'do': 'check',
        'fs': '/',
        'entries': [
          for (var i = 0; i <= kMaxBinEntries; i++)
            {'path': 'a', 'isDir': false},
        ],
      },
      {'do': 'name', 'fs': '/', 'folder': '../x'},
    ]) {
      expect(binViolation(bad), isNotNull, reason: '$bad');
    }
  });
}

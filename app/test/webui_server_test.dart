/// End-to-end tests for the Web UI server, over a real loopback socket.
///
/// Deliberately not mocked at the HTTP layer: the things most worth proving
/// here — that an unauthenticated request cannot reach the RC proxy, that a
/// cookie is `HttpOnly`, that a missing CSRF header is refused — are properties
/// of real requests and real headers, and a fake would happily agree with
/// whatever the implementation did.
library;

import 'dart:convert';
import 'dart:io';

import 'package:airclone_rc/airclone_rc.dart';
import 'package:airclone/src/state/closed_folder.dart';
import 'package:airclone/src/webui/webui_credentials.dart';
import 'package:airclone/src/webui/webui_options.dart';
import 'package:airclone/src/webui/webui_protocol.dart';
import 'package:airclone/src/webui/webui_server.dart';
import 'package:airclone/src/webui/webui_sessions.dart';
import 'package:flutter_test/flutter_test.dart';

/// Records what the server forwards, and answers without an engine.
class _FakeClient implements RcloneClient {
  final List<String> calls = [];
  final List<Map<String, dynamic>> sent = [];
  Object? nextError;

  /// Answer to return instead of the echo, for a test that needs a real
  /// `operations/list` shape to be annotated.
  Map<String, dynamic>? nextResult;

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic> params = const {},
  ]) async {
    calls.add(method);
    sent.add({...params});
    final err = nextError;
    if (err != null) {
      nextError = null;
      throw err;
    }
    final canned = nextResult;
    if (canned != null) {
      nextResult = null;
      return canned;
    }
    return {'method': method, 'params': params};
  }

  @override
  Future<void> start() async {}
  @override
  Future<void> quit() async {}
  @override
  Future<void> restart() async {}
  @override
  Future<EngineStatus> status() async =>
      const EngineStatus(EngineState.running, version: 'test');

  /// Where object bytes come from. A dead port by default; a test that needs
  /// real bytes points it at a stub.
  String objectBase = 'http://127.0.0.1:1';

  @override
  ObjectRef objectRef(String fs, String remote) =>
      ObjectRef('$objectBase/$fs/$remote', const {});
}

void main() {
  late Directory tlsDir;
  setUpAll(() => tlsDir = Directory.systemTemp.createTempSync('acl_webui_tls'));
  tearDownAll(() {
    if (tlsDir.existsSync()) tlsDir.deleteSync(recursive: true);
  });
  const creds = WebUiCredentials(
    username: 'airclone',
    password: 'correct-horse',
  );

  /// Why this computer refuses its folders; null when it does not.
  String? refusal;
  late _FakeClient engine;
  late WebUiServer server;
  late HttpClient http;
  late String origin;

  setUp(() async {
    engine = _FakeClient();
    server = WebUiServer(
      // Port 0: let the OS pick, so tests never collide with a real Airclone.
      options: const WebUiOptions(enabled: true, port: 0),
      credentials: creds,
      engineClient: () => engine,
      closedFolders: ClosedFolderCheck(on: true, probe: (_) async => refusal),
      // One directory for the whole file: generating an RSA key pair takes
      // about a second, and doing it per test would dominate the run.
      tlsDir: tlsDir.path,
      log: (_, _, {detail}) {},
    );
    await server.start();
    origin = 'https://127.0.0.1:${server.boundPort}';
    http = HttpClient()
      // The server is HTTPS with a self-signed certificate by design, which is
      // exactly what a browser warns about. A test client has no user to warn,
      // so it accepts it deliberately rather than by accident.
      ..badCertificateCallback = (_, _, _) => true;
  });

  tearDown(() async {
    http.close(force: true);
    await server.stop();
  });

  /// Issues a request, optionally carrying a session cookie and a JSON body.
  Future<HttpClientResponse> send(
    String method,
    String path, {
    String? cookie,
    Object? json,
    bool csrf = true,
  }) async {
    final req = await http.openUrl(method, Uri.parse('$origin$path'));
    req.followRedirects = false;
    if (cookie != null) req.headers.set(HttpHeaders.cookieHeader, cookie);
    if (csrf) req.headers.set(kWebUiCsrfHeader, '1');
    if (json != null) {
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(json));
    }
    return req.close();
  }

  /// Signs in and returns the `name=value` session cookie.
  Future<String> signIn() async {
    final res = await send(
      'POST',
      kLoginApiPath,
      json: {'username': creds.username, 'password': creds.password},
    );
    expect(res.statusCode, 200);
    await res.drain<void>();
    final cookie = res.cookies.firstWhere((c) => c.name == kSessionCookieName);
    return '${cookie.name}=${cookie.value}';
  }

  group('unauthenticated', () {
    test('the RC proxy is closed', () async {
      final res = await send('POST', kRcPath, json: {'method': 'core/version'});
      expect(res.statusCode, HttpStatus.unauthorized);
      await res.drain<void>();
      // The engine must not have been touched at all.
      expect(engine.calls, isEmpty);
    });

    test('object bytes are closed', () async {
      final res = await send('GET', '$kObjectPath?fs=x:&remote=y');
      expect(res.statusCode, HttpStatus.unauthorized);
      await res.drain<void>();
    });

    test('the app bundle is closed and redirects to sign-in', () async {
      final res = await send('GET', '/');
      expect(res.statusCode, HttpStatus.found);
      expect(res.headers.value(HttpHeaders.locationHeader), kLoginPath);
      await res.drain<void>();
    });

    test('the sign-in page itself is reachable', () async {
      final res = await send('GET', kLoginPath);
      expect(res.statusCode, 200);
      final body = await res.transform(utf8.decoder).join();
      expect(body, contains('Sign in'));
      // It must be small — this is what an internet scanner gets.
      expect(body.length, lessThan(20000));
    });
  });

  group('sign-in', () {
    test('the right password issues a hardened cookie', () async {
      final res = await send(
        'POST',
        kLoginApiPath,
        json: {'username': creds.username, 'password': creds.password},
      );
      expect(res.statusCode, 200);
      await res.drain<void>();
      final cookie = res.cookies.firstWhere(
        (c) => c.name == kSessionCookieName,
      );
      expect(cookie.value, isNotEmpty);
      // HttpOnly keeps it away from any script that gets injected into the page.
      expect(cookie.httpOnly, isTrue);
      expect(cookie.sameSite, SameSite.strict);
    });

    test('a wrong password is refused, and so is a wrong username', () async {
      for (final body in [
        {'username': creds.username, 'password': 'nope'},
        {'username': 'someone-else', 'password': creds.password},
      ]) {
        final res = await send('POST', kLoginApiPath, json: body);
        expect(res.statusCode, HttpStatus.unauthorized);
        final text = await res.transform(utf8.decoder).join();
        // Identical wording either way: anything else is a username oracle.
        expect(text, contains('did not match'));
        expect(res.cookies.where((c) => c.name == kSessionCookieName), isEmpty);
      }
    });

    test('a cross-origin post with no CSRF header is refused', () async {
      final res = await send(
        'POST',
        kLoginApiPath,
        csrf: false,
        json: {'username': creds.username, 'password': creds.password},
      );
      expect(res.statusCode, HttpStatus.forbidden);
      await res.drain<void>();
    });

    test('GET is not a way in', () async {
      final res = await send('GET', kLoginApiPath);
      expect(res.statusCode, HttpStatus.methodNotAllowed);
      await res.drain<void>();
    });
  });

  group('signed in', () {
    test('the mark asking about a link never reaches the engine', () async {
      final cookie = await signIn();
      for (final method in ['operations/stat', 'operations/list']) {
        final res = await send(
          'POST',
          kRcPath,
          cookie: cookie,
          json: {
            'method': method,
            'params': {
              'fs': tlsDir.path,
              'remote': 'y',
              'aircloneUndoLink': true,
            },
          },
        );
        expect(res.statusCode, 200);
        await res.drain<void>();
      }
      expect(engine.calls, containsAll(['operations/stat', 'operations/list']));
      for (final params in engine.sent) {
        expect(params.keys, isNot(contains('aircloneUndoLink')));
      }
    });

    test('an allowed method reaches the engine', () async {
      final cookie = await signIn();
      final res = await send(
        'POST',
        kRcPath,
        cookie: cookie,
        json: {
          'method': 'operations/list',
          'params': {'fs': 'remote:', 'remote': ''},
        },
      );
      expect(res.statusCode, 200);
      await res.drain<void>();
      expect(engine.calls, ['operations/list']);
    });

    test('core/command is refused even with a valid session', () async {
      // The allowlist is not an authentication check — it still applies to a
      // fully signed-in operator, because a stolen session is the case it
      // exists for.
      final cookie = await signIn();
      final res = await send(
        'POST',
        kRcPath,
        cookie: cookie,
        json: {
          'method': 'core/command',
          'params': {'command': 'version'},
        },
      );
      expect(res.statusCode, HttpStatus.forbidden);
      await res.drain<void>();
      expect(engine.calls, isEmpty);
    });

    test('core/quit cannot kill the host engine', () async {
      final cookie = await signIn();
      final res = await send(
        'POST',
        kRcPath,
        cookie: cookie,
        json: {'method': 'core/quit'},
      );
      expect(res.statusCode, HttpStatus.forbidden);
      await res.drain<void>();
      expect(engine.calls, isEmpty);
    });

    test('an RC call without the CSRF header is refused', () async {
      final cookie = await signIn();
      final res = await send(
        'POST',
        kRcPath,
        cookie: cookie,
        csrf: false,
        json: {'method': 'core/version'},
      );
      expect(res.statusCode, HttpStatus.forbidden);
      await res.drain<void>();
      expect(engine.calls, isEmpty);
    });

    test('an rclone error is relayed, not swallowed', () async {
      final cookie = await signIn();
      engine.nextError = RcloneException(
        'operations/about',
        'not supported',
        statusCode: 500,
      );
      final res = await send(
        'POST',
        kRcPath,
        cookie: cookie,
        json: {'method': 'operations/about'},
      );
      expect(res.statusCode, 500);
      final body = jsonDecode(await res.transform(utf8.decoder).join());
      expect(body['error'], 'not supported');
    });

    test('a body over the cap is refused', () async {
      final cookie = await signIn();
      final res = await send(
        'POST',
        kRcPath,
        cookie: cookie,
        json: {
          'method': 'operations/list',
          'params': {'blob': 'x' * (kMaxRcBodyBytes + 1024)},
        },
      );
      expect(res.statusCode, HttpStatus.badRequest);
      await res.drain<void>();
      expect(engine.calls, isEmpty);
    });

    test('signing out invalidates the cookie immediately', () async {
      final cookie = await signIn();
      final out = await send('POST', kLogoutPath, cookie: cookie);
      expect(out.statusCode, 200);
      await out.drain<void>();
      final after = await send(
        'POST',
        kRcPath,
        cookie: cookie,
        json: {'method': 'core/version'},
      );
      expect(after.statusCode, HttpStatus.unauthorized);
      await after.drain<void>();
    });

    test('a forged cookie value does not authenticate', () async {
      final res = await send(
        'POST',
        kRcPath,
        cookie: '$kSessionCookieName=not-a-real-token',
        json: {'method': 'core/version'},
      );
      expect(res.statusCode, HttpStatus.unauthorized);
      await res.drain<void>();
    });

    test('rotating the credentials signs existing sessions out', () async {
      final cookie = await signIn();
      server.rotateCredentials(
        const WebUiCredentials(username: 'airclone', password: 'new'),
      );
      final res = await send(
        'POST',
        kRcPath,
        cookie: cookie,
        json: {'method': 'core/version'},
      );
      // Otherwise "change the password" would not actually lock anyone out.
      expect(res.statusCode, HttpStatus.unauthorized);
      await res.drain<void>();
    });
  });

  group('response hardening', () {
    test('every response carries the security headers', () async {
      final res = await send('GET', kLoginPath);
      expect(res.headers.value('X-Content-Type-Options'), 'nosniff');
      expect(res.headers.value('X-Frame-Options'), 'DENY');
      expect(res.headers.value('Referrer-Policy'), 'no-referrer');
      final csp = res.headers.value('Content-Security-Policy')!;
      expect(csp, contains("frame-ancestors 'none'"));
      expect(csp, contains("object-src 'none'"));
      // CanvasKit is WebAssembly, which CSP counts as eval; this permits
      // exactly that and not JavaScript eval().
      expect(csp, contains("'wasm-unsafe-eval'"));
      await res.drain<void>();
    });

    test(
      'the sign-in page script carries a nonce the CSP actually allows',
      () async {
        // This is the bug that got through twice. `script-src 'self'` does not
        // cover inline script, so without a matching nonce the browser silently
        // drops the login script, the form degrades to a native POST, and the
        // CSRF check refuses it — presenting as "sign in does nothing". Neither
        // half is enough on its own: the first attempt shipped a nonce in the
        // page whose header counterpart was the literal text "$scriptNonce".
        final res = await send('GET', kLoginPath);
        final csp = res.headers.value('Content-Security-Policy')!;
        final body = await res.transform(utf8.decoder).join();

        final inPage = RegExp(
          r'<script nonce="([A-Za-z0-9_-]+)">',
        ).firstMatch(body);
        expect(inPage, isNotNull, reason: 'no nonce on the inline script');
        final nonce = inPage!.group(1)!;
        expect(nonce.length, greaterThanOrEqualTo(16));
        expect(csp, contains("'nonce-$nonce'"));
        // An un-interpolated placeholder would satisfy a laxer check than this.
        expect(csp, isNot(contains(r'$')));
      },
    );

    test('each sign-in page gets a fresh nonce', () async {
      // A nonce reused across responses is no better than 'unsafe-inline':
      // injected script could simply carry the known value.
      Future<String> nonceOf() async {
        final res = await send('GET', kLoginPath);
        final body = await res.transform(utf8.decoder).join();
        return RegExp(
          r'<script nonce="([A-Za-z0-9_-]+)">',
        ).firstMatch(body)!.group(1)!;
      }

      expect(await nonceOf(), isNot(await nonceOf()));
    });

    test('the session cookie is marked Secure', () async {
      // Unconditional now that the server is HTTPS-only. It used to depend on
      // an x-forwarded-proto header, because Secure on a plain-HTTP origin
      // makes the browser discard the cookie and that looks like a wrong
      // password forever. There is no plain-HTTP origin any more.
      final res = await send(
        'POST',
        kLoginApiPath,
        json: {'username': creds.username, 'password': creds.password},
      );
      final cookie = res.cookies.firstWhere(
        (c) => c.name == kSessionCookieName,
      );
      expect(cookie.secure, isTrue);
      expect(cookie.httpOnly, isTrue);
      expect(cookie.sameSite, SameSite.strict);
      await res.drain<void>();
    });
    test('repeated failures start refusing attempts', () async {
      for (var i = 0; i < kLoginFailuresBeforeBackoff; i++) {
        final res = await send(
          'POST',
          kLoginApiPath,
          json: {'username': creds.username, 'password': 'wrong'},
        );
        expect(res.statusCode, HttpStatus.unauthorized);
        await res.drain<void>();
      }
      final res = await send(
        'POST',
        kLoginApiPath,
        json: {'username': creds.username, 'password': creds.password},
      );
      // Even the CORRECT password waits: the lockout is on the peer, not on
      // whether this particular guess happened to be right.
      expect(res.statusCode, HttpStatus.tooManyRequests);
      expect(res.headers.value('Retry-After'), isNotNull);
      await res.drain<void>();
    });
  });

  group('static bundle', () {
    test('says something useful when it was never packaged', () async {
      final cookie = await signIn();
      final res = await send('GET', '/', cookie: cookie);
      expect(res.statusCode, HttpStatus.serviceUnavailable);
      final body = await res.transform(utf8.decoder).join();
      expect(body, contains('flutter build web'));
    });

    test('fonts are kept by the browser, everything else is asked for again, '
        'and both only after signing in', () async {
      final root = Directory.systemTemp.createTempSync('acl_webui_bundle');
      addTearDown(() => root.deleteSync(recursive: true));
      void write(String path, String text) => File('${root.path}/$path')
        ..createSync(recursive: true)
        ..writeAsStringSync(text);
      final font = 'wOF2${'x' * 400}';
      write('index.html', '<title>Airclone</title>');
      write('main.dart.js', '//');
      write('other.woff2', font);
      write('fallback-fonts/OFL.txt', 'license');
      write('fallback-fonts/notosansthai/v25/a-B_c.woff2', font);

      await server.stop();
      server = WebUiServer(
        options: const WebUiOptions(enabled: true, port: 0),
        credentials: creds,
        engineClient: () => engine,
        tlsDir: tlsDir.path,
        log: (_, _, {detail}) {},
        bundle: root,
      );
      await server.start();
      origin = 'https://127.0.0.1:${server.boundPort}';

      const path = '/fallback-fonts/notosansthai/v25/a-B_c.woff2';
      final closed = await send('GET', path);
      expect(closed.statusCode, HttpStatus.found);
      expect(closed.headers.value('location'), kLoginPath);
      expect(await closed.transform(utf8.decoder).join(), isEmpty);
      expect(closed.headers.value('cache-control'), isNot(contains('max-age')));

      final cookie = await signIn();
      http.autoUncompress = false;
      final res = await send('GET', path, cookie: cookie);
      expect(res.statusCode, HttpStatus.ok);
      expect(res.headers.contentType.toString(), 'font/woff2');
      expect(
        res.headers.value('cache-control'),
        'private, max-age=31536000, immutable',
      );
      expect(res.headers.value('content-encoding'), isNull);
      expect(res.contentLength, font.length);
      expect(await res.transform(utf8.decoder).join(), font);
      final csp = res.headers.value('content-security-policy')!;
      expect(csp, contains("font-src 'self' data:;"));
      expect(csp, contains("connect-src 'self';"));
      expect(csp, isNot(contains('http')));

      for (final other in [
        '/',
        '/main.dart.js',
        '/other.woff2',
        '/fallback-fonts/OFL.txt',
        // Gets out of the fonts, not out of the bundle.
        '/fallback-fonts/..%2Fother.woff2',
      ]) {
        final res = await send('GET', other, cookie: cookie);
        expect(res.statusCode, HttpStatus.ok, reason: other);
        expect(res.headers.value('cache-control'), 'no-cache', reason: other);
        await res.drain<void>();
      }

      for (final gone in [
        '/fallback-fonts/notosansthai/v25/none.woff2',
        '/fallback-fonts/..%2F..%2Fsecret.woff2',
      ]) {
        final res = await send('GET', gone, cookie: cookie);
        expect(res.statusCode, HttpStatus.notFound, reason: gone);
        expect(res.headers.value('cache-control'), isNull, reason: gone);
        await res.drain<void>();
      }
    });
  });
  group('upload', () {
    // The engine seam decides HOW bytes land; these cover what the endpoint
    // must refuse before any engine is involved.
    test('closed to an unauthenticated caller', () async {
      final res = await send('POST', '/api/upload?fs=x:&remote=a.txt');
      expect(res.statusCode, HttpStatus.unauthorized);
      await res.drain<void>();
    });

    test('refused without the CSRF header', () async {
      final cookie = await signIn();
      final res = await send(
        'POST',
        '/api/upload?fs=x:&remote=a.txt',
        cookie: cookie,
        csrf: false,
      );
      expect(res.statusCode, HttpStatus.forbidden);
      await res.drain<void>();
    });

    test('GET is not an upload', () async {
      final cookie = await signIn();
      final res = await send(
        'GET',
        '/api/upload?fs=x:&remote=a.txt',
        cookie: cookie,
      );
      expect(res.statusCode, HttpStatus.methodNotAllowed);
      await res.drain<void>();
    });

    test('fs and remote are required', () async {
      final cookie = await signIn();
      final res = await send('POST', '/api/upload', cookie: cookie);
      expect(res.statusCode, HttpStatus.badRequest);
      await res.drain<void>();
    });

    test('a destination that climbs out is refused', () async {
      // Refused here rather than left to rclone, the same stance
      // resolveStaticFile takes for reads.
      final cookie = await signIn();
      final res = await send(
        'POST',
        '/api/upload?fs=x:&remote=a/../../etc/passwd',
        cookie: cookie,
      );
      expect(res.statusCode, HttpStatus.badRequest);
      await res.drain<void>();
    });

    test('an on-the-fly remote is refused for uploads too', () async {
      final cookie = await signIn();
      final res = await send(
        'POST',
        '/api/upload?fs=${Uri.encodeQueryComponent(':sftp,ssh=id:')}'
            '&remote=a.txt',
        cookie: cookie,
      );
      expect(res.statusCode, HttpStatus.forbidden);
      await res.drain<void>();
    });

    test('and for object reads', () async {
      final cookie = await signIn();
      final res = await send(
        'GET',
        '/api/object?fs=${Uri.encodeQueryComponent('nas,ssh=id:')}'
            '&remote=a.txt',
        cookie: cookie,
      );
      expect(res.statusCode, HttpStatus.forbidden);
      await res.drain<void>();
    });

    test(
      'an engine that cannot upload says so, rather than failing oddly',
      () async {
        // _FakeClient implements RcloneClient but NOT ObjectUploader - which is
        // the point of making upload a separate capability.
        final cookie = await signIn();
        final res = await send(
          'POST',
          '/api/upload?fs=x:&remote=a.txt',
          cookie: cookie,
        );
        expect(res.statusCode, HttpStatus.serviceUnavailable);
        await res.drain<void>();
      },
    );
  });

  /// A user's Web UI downloaded several hundred Proton Drive files on one page
  /// load, and drew no cloud badges. Both are the same fault: the browser was
  /// answering a question only the host can answer, because the web build's
  /// native probes truthfully report "there is no filesystem here".
  ///
  /// The unit tests for [annotatePlaceholders] prove the logic. These prove the
  /// WIRING - that the annotation survives the RC proxy, real HTTP and JSON, and
  /// arrives in a shape [RcloneFile.fromJson] reads - which is the part that was
  /// actually broken and the part a unit test cannot see.
  group('placeholder annotation over real HTTP', () {
    late Directory files;
    setUp(() {
      files = Directory.systemTemp.createTempSync('acl_ph');
      File('${files.path}/a.png').writeAsBytesSync([1, 2, 3]);
      File('${files.path}/b.png').writeAsBytesSync([4, 5, 6]);
    });
    tearDown(() {
      if (files.existsSync()) files.deleteSync(recursive: true);
    });

    Future<List<dynamic>> listOver(String fs, String remote) async {
      final cookie = await signIn();
      engine.nextResult = {
        'list': [
          {'Path': 'a.png', 'Name': 'a.png', 'IsDir': false, 'Size': 3},
          {'Path': 'b.png', 'Name': 'b.png', 'IsDir': false, 'Size': 3},
        ],
      };
      final res = await send(
        'POST',
        kRcPath,
        cookie: cookie,
        json: {
          'method': 'operations/list',
          'params': {'fs': fs, 'remote': remote},
        },
      );
      expect(res.statusCode, 200);
      final body = jsonDecode(await res.transform(utf8.decoder).join());
      return (body as Map)['list'] as List;
    }

    test('a folder that this computer refuses is not an empty one', () async {
      final cookie = await signIn();
      Future<(int, String)> list() async {
        engine.nextResult = {'list': <Object>[]};
        final res = await send(
          'POST',
          kRcPath,
          cookie: cookie,
          json: {
            'method': 'operations/list',
            'params': {'fs': ':local,copy_links=true:/Users/me/', 'remote': ''},
          },
        );
        return (res.statusCode, await res.transform(utf8.decoder).join());
      }

      addTearDown(() => refusal = null);
      expect((await list()).$1, 200);
      refusal = 'open /Users/me/: operation not permitted';
      final (status, body) = await list();
      expect(status, 403);
      expect((jsonDecode(body) as Map)['error'], refusal);
    });

    test('a local root comes back with every entry answered', () async {
      final list = await listOver(files.path, '');
      expect(list, hasLength(2));
      for (final e in list) {
        expect((e as Map).containsKey(kOnlineOnlyField), isTrue);
      }
    });

    test('and the client model reads it', () async {
      final list = await listOver(files.path, '');
      final parsed = [
        for (final e in list)
          RcloneFile.fromJson((e as Map).cast<String, dynamic>()),
      ];
      // These are ordinary files on a temp disk, so the host's answer is a
      // definite "resident" - NOT null, which is what an unanswered entry
      // would give and what the browser used to see for everything.
      expect(parsed.map((f) => f.onlineOnly), everyElement(isFalse));
    });

    test('a named remote is left unanswered, not answered "no"', () async {
      final list = await listOver('gdrive:', 'Photos');
      for (final e in list) {
        expect((e as Map).containsKey(kOnlineOnlyField), isFalse);
      }
      final parsed = RcloneFile.fromJson(
        (list.first as Map).cast<String, dynamic>(),
      );
      expect(parsed.onlineOnly, isNull);
    });
  });

  /// The object endpoint's guard was widened from `download=1` to EVERY content
  /// read, which is what stops a thumbnail hydrating a file. Widening a refusal
  /// is exactly the change that can start refusing everything, and that would
  /// break every preview, thumbnail and video in the Web UI at once.
  group('widening the hydration guard did not break ordinary files', () {
    late Directory files;
    setUp(() {
      files = Directory.systemTemp.createTempSync('acl_obj');
      File('${files.path}/plain.png').writeAsBytesSync([1, 2, 3]);
    });
    tearDown(() {
      if (files.existsSync()) files.deleteSync(recursive: true);
    });

    // The fake engine's object URL points at a dead port, so the request cannot
    // succeed. It does not need to: what is being proven is that the guard let
    // it THROUGH to the engine, and 409 is the one status that means it did not.
    test('a resident file is not refused as a placeholder', () async {
      final cookie = await signIn();
      final res = await send(
        'GET',
        '$kObjectPath?fs=${Uri.encodeQueryComponent(files.path)}'
            '&remote=plain.png',
        cookie: cookie,
      );
      expect(res.statusCode, isNot(HttpStatus.conflict));
      await res.drain<void>();
    });

    test('nor when it is a download rather than a preview', () async {
      final cookie = await signIn();
      final res = await send(
        'GET',
        '$kObjectPath?fs=${Uri.encodeQueryComponent(files.path)}'
            '&remote=plain.png&download=1',
        cookie: cookie,
      );
      expect(res.statusCode, isNot(HttpStatus.conflict));
      await res.drain<void>();
    });

    test('nor a file on a named remote, which cannot be resolved', () async {
      final cookie = await signIn();
      final res = await send(
        'GET',
        '$kObjectPath?fs=gdrive:&remote=Photos/holiday.jpg',
        cookie: cookie,
      );
      expect(res.statusCode, isNot(HttpStatus.conflict));
      await res.drain<void>();
    });
  });

  /// The two parameter-level escapes, as real requests over the real socket.
  ///
  /// The unit tests prove the guard's logic. These prove the guard is actually
  /// in the request path - that a direct POST, which never runs the browser's
  /// ServeController, is refused BEFORE the engine is touched. That second part
  /// is what engine.calls checks: a refusal that still forwarded the call would
  /// pass a status-code assertion and change nothing.
  group('parameter guards on the RC proxy', () {
    Future<(int, List<String>)> rc(
      String method,
      Map<String, dynamic> params,
    ) async {
      final cookie = await signIn();
      engine.calls.clear();
      final res = await send(
        'POST',
        kRcPath,
        cookie: cookie,
        json: {'method': method, 'params': params},
      );
      await res.drain<void>();
      return (res.statusCode, List<String>.of(engine.calls));
    }

    test('the reported serve/start payload never reaches the engine', () async {
      final (status, calls) = await rc('serve/start', {
        'type': 'webdav',
        'fs': '/',
        'addr': ':8080',
      });
      expect(status, HttpStatus.forbidden);
      expect(calls, isNot(contains('serve/start')));
    });

    test('a loopback serve the app itself would send is forwarded', () async {
      final (status, calls) = await rc('serve/start', {
        'type': 'webdav',
        'fs': 'gdrive:Photos',
        'addr': '127.0.0.1:8080',
      });
      expect(status, isNot(HttpStatus.forbidden));
      expect(calls, contains('serve/start'));
    });

    test('copyurl at cloud metadata never reaches the engine', () async {
      final (status, calls) = await rc('operations/copyurl', {
        'fs': 'gdrive:',
        'remote': 'loot.json',
        'url': 'http://169.254.169.254/latest/meta-data/iam/',
      });
      expect(status, HttpStatus.forbidden);
      expect(calls, isNot(contains('operations/copyurl')));
    });

    test('copyurl at the host itself never reaches the engine', () async {
      final (status, calls) = await rc('operations/copyurl', {
        'fs': 'gdrive:',
        'remote': 'x',
        'url': 'http://127.0.0.1:5572/',
      });
      expect(status, HttpStatus.forbidden);
      expect(calls, isNot(contains('operations/copyurl')));
    });

    test(
      'an sftp remote with an ssh command never reaches the engine',
      () async {
        final (status, calls) = await rc('config/create', {
          'name': 'x',
          'type': 'sftp',
          'parameters': {'host': 'h', 'ssh': 'touch /tmp/pwned'},
        });
        expect(status, HttpStatus.forbidden);
        expect(calls, isNot(contains('config/create')));
      },
    );

    test('an on-the-fly remote in fs never reaches the engine', () async {
      final (status, calls) = await rc('operations/list', {
        'fs': ":sftp,host=h,ssh='touch /tmp/pwned':",
        'remote': '',
      });
      expect(status, HttpStatus.forbidden);
      expect(calls, isNot(contains('operations/list')));
    });

    test('a local listing the app itself sends is forwarded', () async {
      final (status, calls) = await rc('operations/list', {
        'fs': ':local,copy_links=true:/',
        'remote': '',
      });
      expect(status, isNot(HttpStatus.forbidden));
      expect(calls, contains('operations/list'));
    });

    /// Everything else is untouched: the guard must not become a second,
    /// accidental allowlist.
    test('an unrelated method is not inspected', () async {
      final (status, calls) = await rc('core/version', const {});
      expect(status, isNot(HttpStatus.forbidden));
      expect(calls, contains('core/version'));
    });
  });

  /// Cloud content is untrusted and /api/object serves it on the Web UI's own
  /// origin. An `.html` or `.svg` rendered there, or a `.js` included as a
  /// script, would run with the session.
  group('object responses cannot run as the Web UI', () {
    late HttpServer upstream;
    setUp(() async {
      upstream = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      upstream.listen((req) {
        final name = req.uri.pathSegments.last;
        final type = switch (name.split('.').last) {
          'html' => 'text/html; charset=utf-8',
          'svg' => 'image/svg+xml',
          'js' => 'text/javascript',
          'png' => 'image/png',
          _ => 'application/octet-stream',
        };
        // With a length, as rclone sends one: the proxy copies it and turns
        // chunked encoding off, so a body without one would never end.
        req.response
          ..headers.set(HttpHeaders.contentTypeHeader, type)
          ..contentLength = 1
          ..write('x')
          ..close();
      });
      engine.objectBase = 'http://127.0.0.1:${upstream.port}';
    });
    tearDown(() => upstream.close(force: true));

    Future<HttpClientResponse> get(String remote) async => send(
      'GET',
      '$kObjectPath?fs=gdrive:&remote=$remote',
      cookie: await signIn(),
    );

    for (final name in ['page.html', 'drawing.svg', 'app.js']) {
      test('$name is sandboxed and only ever a download', () async {
        final res = await get(name);
        expect(res.statusCode, HttpStatus.ok);
        expect(res.headers.value('Content-Security-Policy'), 'sandbox');
        expect(
          res.headers.value('Content-Disposition'),
          startsWith('attachment'),
        );
        await res.drain<void>();
      });
    }

    /// Previews must keep working: an image is still served inline.
    test('an image is still served inline for previews', () async {
      final res = await get('photo.png');
      expect(res.statusCode, HttpStatus.ok);
      expect(res.headers.contentType?.mimeType, 'image/png');
      expect(res.headers.value('Content-Disposition'), isNull);
      expect(res.headers.value('Content-Security-Policy'), 'sandbox');
      await res.drain<void>();
    });
  });

  group('isActiveContentType', () {
    test('documents and scripts are active, media and data are not', () {
      for (final t in [
        'text/html',
        'application/xhtml+xml',
        'image/svg+xml',
        'text/xml',
        'text/javascript',
        'application/javascript',
      ]) {
        expect(isActiveContentType(ContentType.parse(t)), isTrue, reason: t);
      }
      for (final t in [
        'image/png',
        'video/mp4',
        'application/pdf',
        'text/plain',
        'application/json',
        'application/octet-stream',
      ]) {
        expect(isActiveContentType(ContentType.parse(t)), isFalse, reason: t);
      }
      expect(isActiveContentType(null), isFalse);
    });
  });
}

import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/big_folder_paging.dart';
import 'package:airclone/src/state/s3_pager.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_s3.dart';

const _remote = Remote(name: 'F', type: 's3', fs: 'F:');
const _access = 'AKIAIOSFODNN7EXAMPLE';
const _secret = 'wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY';

class _Cfg implements RcloneClient {
  _Cfg(this.values);
  final Map<String, dynamic> values;
  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async => method == 'config/get' ? values : const {};
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Map<String, dynamic> _cfg(
  FakeS3 fake, {
  String provider = 'Minio',
  String? endpoint,
  Map<String, dynamic> extra = const {},
}) => {
  'type': 's3',
  'provider': provider,
  'endpoint': endpoint ?? fake.endpoint,
  'access_key_id': _access,
  'secret_access_key': _secret,
  'region': 'us-east-1',
  'force_path_style': 'true',
  'list_version': provider == 'Other' ? '1' : '2',
  ...extra,
};

String _xmlPage({
  required bool truncated,
  String? token,
  List<(String, int)> keys = const [],
  List<String> prefixes = const [],
}) =>
    '<?xml version="1.0" encoding="UTF-8"?><ListBucketResult>'
    '<Name>b</Name>'
    '<IsTruncated>${truncated ? 'true' : 'false'}</IsTruncated>'
    '${token == null ? '' : '<NextContinuationToken>$token</NextContinuationToken>'}'
    '${[for (final p in prefixes) '<CommonPrefixes><Prefix>$p</Prefix></CommonPrefixes>'].join()}'
    '${[for (final k in keys) '<Contents><Key>${k.$1}</Key><Size>${k.$2}</Size><LastModified>2020-01-01T00:00:00Z</LastModified></Contents>'].join()}'
    '</ListBucketResult>';

class _CaptureClient extends http.BaseClient {
  final requests = <http.Request>[];
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final r = request as http.Request;
    requests.add(r);
    final body = utf8.encode(
      '<?xml version="1.0"?><ListBucketResult>'
      '<IsTruncated>false</IsTruncated></ListBucketResult>',
    );
    return http.StreamedResponse(
      Stream.value(body),
      200,
      headers: {'content-type': 'application/xml'},
    );
  }
}

void main() {
  group('AWS SigV4 published test vectors', () {
    test('ListObjects example', () {
      final auth = s3AuthorizationV4(
        method: 'GET',
        canonicalUri: '/',
        query: {'max-keys': '2', 'prefix': 'J'},
        headers: {'host': 'examplebucket.s3.amazonaws.com'},
        accessKey: _access,
        secretKey: _secret,
        region: 'us-east-1',
        when: DateTime.utc(2013, 5, 24),
      );
      expect(
        auth,
        'AWS4-HMAC-SHA256 Credential=AKIAIOSFODNN7EXAMPLE/20130524/'
        'us-east-1/s3/aws4_request, '
        'SignedHeaders=host;x-amz-content-sha256;x-amz-date, '
        'Signature=34b48302e7b5fa45bde8084f4b7868a86f0a534bc59db6670ed5711ef69dc6f7',
      );
    });

    test('GetObject with Range example', () {
      final auth = s3AuthorizationV4(
        method: 'GET',
        canonicalUri: '/test.txt',
        query: const {},
        headers: {
          'host': 'examplebucket.s3.amazonaws.com',
          'range': 'bytes=0-9',
        },
        accessKey: _access,
        secretKey: _secret,
        region: 'us-east-1',
        when: DateTime.utc(2013, 5, 24),
      );
      expect(
        auth,
        'AWS4-HMAC-SHA256 Credential=AKIAIOSFODNN7EXAMPLE/20130524/'
        'us-east-1/s3/aws4_request, '
        'SignedHeaders=host;range;x-amz-content-sha256;x-amz-date, '
        'Signature=f0e8bdb87c964420e857bd35b5d6ed310bd44f0170aba48dd91039c6036bdb41',
      );
    });
  });

  group('eligibility and provider quirks', () {
    test('static-key plain S3 only; other logins fall back', () async {
      final fake = FakeS3();
      await fake.start();
      addTearDown(fake.close);
      Future<S3Pager?> open(
        Map<String, dynamic> cfg, {
        String flags = '',
        Remote remote = _remote,
      }) => S3Pager.forRemote(_Cfg(cfg), remote, engineFlags: flags);
      expect((await open(_cfg(fake))) != null, isTrue);
      expect(await open(_cfg(fake, extra: {'env_auth': 'true'})), isNull);
      expect(
        await open(_cfg(fake, extra: {'role_arn': 'arn:aws:iam::1:role/x'})),
        isNull,
      );
      expect(await open(_cfg(fake, extra: {'access_key_id': ''})), isNull);
      expect(await open(_cfg(fake, extra: {'secret_access_key': ''})), isNull);
      expect(await open(_cfg(fake, extra: {'v2_auth': 'true'})), isNull);
      expect(await open(_cfg(fake, provider: 'Nope')), isNull);
      expect(await open(_cfg(fake), flags: '--ca-cert /tmp/ca.pem'), isNull);
      expect(await open(_cfg(fake), flags: '--http-proxy http://p:1'), isNull);
      expect(
        await S3Pager.forRemote(
          _Cfg(_cfg(fake)),
          const Remote(name: 'c', type: 'crypt', fs: 'c:'),
        ),
        isNull,
      );
      expect(
        await open(
          _cfg(fake),
          remote: const Remote(name: 'G', type: 's3', fs: 'F:'),
        ),
        isNull,
      );
    });

    test('path style and list version follow rclone provider quirks', () async {
      final fake = FakeS3();
      await fake.start();
      addTearDown(fake.close);
      Future<S3Pager?> p(Map<String, dynamic> cfg) =>
          S3Pager.forRemote(_Cfg(cfg), _remote);
      final minio = (await p(_cfg(fake, provider: 'Minio')))!;
      expect((minio.bucketPathStyle, minio.listVersion), (true, 2));
      minio.dispose();
      final cloudflare = (await p(_cfg(fake, provider: 'Cloudflare')))!;
      expect((cloudflare.bucketPathStyle, cloudflare.listVersion), (true, 2));
      cloudflare.dispose();
      final other = (await p(_cfg(fake, provider: 'Other')))!;
      expect((other.bucketPathStyle, other.listVersion), (true, 1));
      other.dispose();
      // AWS has no endpoint given: the default https endpoint is built locally.
      final aws = (await p({
        'type': 's3',
        'provider': 'AWS',
        'access_key_id': _access,
        'secret_access_key': _secret,
        'region': 'eu-west-1',
      }))!;
      expect((aws.bucketPathStyle, aws.listVersion), (false, 2));
      aws.dispose();
      // v2_auth / http only if endpoint says so: an https endpoint stays https.
      final httpPager = (await p(_cfg(fake, endpoint: 'http://127.0.0.1:1')))!;
      expect(httpPager.toString(), 'S3Pager');
      expect(httpPager.endpoint.scheme, 'http');
      httpPager.dispose();
      final bare = (await p(_cfg(fake, endpoint: 'example.invalid')))!;
      expect(bare.endpoint.scheme, 'https');
      bare.dispose();
      // Provider quirks win over force_path_style = true on virtual-host
      // providers (as rclone's setQuirks does); explicit false still switches
      // a path-style provider to virtual host.
      final awsPath = (await p({
        ..._cfg(fake, endpoint: 'http://127.0.0.1:1'),
        'provider': 'AWS',
        'force_path_style': 'true',
      }))!;
      expect(awsPath.bucketPathStyle, isFalse);
      awsPath.dispose();
      final minioHost = (await p({
        ..._cfg(fake, endpoint: 'http://127.0.0.1:1', provider: 'Minio'),
        'force_path_style': 'false',
      }))!;
      expect(minioHost.bucketPathStyle, isFalse);
      minioHost.dispose();
    });

    test(
      'virtual host, path style, signed headers and session token',
      () async {
        final cap = _CaptureClient();
        final pager = (await S3Pager.forRemote(
          _Cfg({
            'type': 's3',
            'provider': 'AWS',
            'endpoint': 'https://s3.eu-west-1.amazonaws.com',
            'region': 'eu-west-1',
            'access_key_id': _access,
            'secret_access_key': _secret,
            'session_token': 'session-token-123',
          }),
          _remote,
          httpClient: cap,
        ))!;
        await pager.fetchPage(bucket: 'mybucket', prefix: 'a b/c');
        expect(cap.requests, hasLength(1));
        final r = cap.requests.single;
        expect(r.url.host, 'mybucket.s3.eu-west-1.amazonaws.com');
        expect(r.url.path, '/');
        expect(r.url.queryParameters['list-type'], '2');
        expect(r.url.queryParameters['prefix'], 'a b/c');
        expect(r.url.queryParameters['encoding-type'], 'url');
        expect(r.followRedirects, isFalse);
        expect(r.headers['x-amz-security-token'], 'session-token-123');
        expect(r.headers['authorization'], contains('Credential=$_access/'));
        expect(
          r.headers['authorization'],
          contains('eu-west-1/s3/aws4_request'),
        );
        expect(r.headers['authorization'], contains('x-amz-security-token'));
        expect('${r.headers['authorization']}', isNot(contains(_secret)));
        pager.dispose();

        final pathStyleCap = _CaptureClient();
        final pathPager = (await S3Pager.forRemote(
          _Cfg({
            'type': 's3',
            'access_key_id': _access,
            'secret_access_key': _secret,
            'endpoint': 'http://127.0.0.1:9000/base/',
            'provider': 'Minio',
            'region': 'us-east-1',
          }),
          _remote,
          httpClient: pathStyleCap,
        ))!;
        await pathPager.fetchPage(bucket: 'b', prefix: '');
        expect(pathStyleCap.requests.single.url.host, '127.0.0.1');
        expect(pathStyleCap.requests.single.url.port, 9000);
        expect(pathStyleCap.requests.single.url.path, '/base/b');
        pathPager.dispose();
      },
    );
  });

  group('pages, names and mapping', () {
    test(
      'v2 pages decode spaces, +, %, unicode and folder-prefix key',
      () async {
        final fake = FakeS3();
        await fake.start();
        addTearDown(fake.close);
        for (final k in [
          'a b.txt',
          'a+b.txt',
          'a%b.txt',
          'café.txt',
          'sub/',
          'sub/',
        ]) {
          fake.put('b', k, [1]);
        }
        // overwrite duplicate put from list above; add the real structure
        fake.buckets['b']!.clear();
        for (final k in [
          'a b.txt',
          'a+b.txt',
          'a%b.txt',
          'café.txt',
          'sub/',
          'sub/x.txt',
          'sub/dir/y.txt',
          'other.txt',
        ]) {
          fake.put('b', k, [1, 2]);
        }
        final pager = (await S3Pager.forRemote(_Cfg(_cfg(fake)), _remote))!;
        addTearDown(pager.dispose);
        final session = BigFolderPagingSession(
          pager: pager,
          remote: _remote,
          folder: 'b',
          startsWith: '',
        );
        final rows = await session.loadChunk(wantRows: 100, currentRows: 0);
        final names = {for (final r in rows) r.name};
        expect(
          names,
          containsAll([
            'a b.txt',
            'a+b.txt',
            'a%b.txt',
            'café.txt',
            'sub',
            'other.txt',
          ]),
        );
        expect(rows.firstWhere((r) => r.name == 'sub').isDir, isTrue);
        expect(rows.firstWhere((r) => r.name == 'café.txt').path, 'b/café.txt');

        final sub = BigFolderPagingSession(
          pager: pager,
          remote: _remote,
          folder: 'b/sub',
          startsWith: '',
        );
        final subRows = await sub.loadChunk(wantRows: 100, currentRows: 0);
        expect(
          {for (final r in subRows) (r.name, r.path, r.isDir)},
          {('x.txt', 'b/sub/x.txt', false), ('dir', 'b/sub/dir', true)},
        );
      },
    );

    test(
      'a file and a folder of one name are both rows of the session',
      () async {
        final fake = FakeS3();
        await fake.start();
        addTearDown(fake.close);
        fake.put('b', 'foo', [1]);
        fake.put('b', 'foo/x.txt', [1]);
        fake.put('b', 'other.txt', [1]);
        final pager = (await S3Pager.forRemote(_Cfg(_cfg(fake)), _remote))!;
        addTearDown(pager.dispose);
        final session = BigFolderPagingSession(
          pager: pager,
          remote: _remote,
          folder: 'b',
          startsWith: '',
        );
        final rows = await session.loadChunk(wantRows: 100, currentRows: 0);
        expect(
          {for (final r in rows) (r.name, r.isDir)},
          {('foo', false), ('foo', true), ('other.txt', false)},
        );
      },
    );

    test('v1 uses marker and pages all rows', () async {
      final fake = FakeS3();
      await fake.start();
      addTearDown(fake.close);
      for (var i = 0; i < 1500; i++) {
        fake.put('b', 'f${i.toString().padLeft(5, '0')}', [1]);
      }
      final pager = (await S3Pager.forRemote(
        _Cfg(_cfg(fake, provider: 'Other')),
        _remote,
      ))!;
      addTearDown(pager.dispose);
      final first = await pager.fetchPage(bucket: 'b', prefix: '');
      expect(first.entries, hasLength(1000));
      expect(first.truncated, isTrue);
      expect(first.nextToken, isNotNull);
      final second = await pager.fetchPage(
        bucket: 'b',
        prefix: '',
        continuation: first.nextToken,
      );
      expect(second.entries, hasLength(500));
      expect(second.truncated, isFalse);
      final all = {
        for (final e in [...first.entries, ...second.entries]) e.key,
      };
      expect(all, hasLength(1500));
    });

    test('v1 NextMarker with spaces, +, % and unicode decodes', () async {
      final fake = FakeS3();
      await fake.start();
      addTearDown(fake.close);
      for (var i = 0; i < 1001; i++) {
        fake.put('b', 'a b+%é${i.toString().padLeft(4, '0')}', [1]);
      }
      final pager = (await S3Pager.forRemote(
        _Cfg(_cfg(fake, provider: 'Other')),
        _remote,
      ))!;
      addTearDown(pager.dispose);
      final session = BigFolderPagingSession(
        pager: pager,
        remote: _remote,
        folder: 'b',
        startsWith: '',
      );
      final rows = await session.loadChunk(wantRows: 5000, currentRows: 0);
      expect(rows, hasLength(1001));
      expect(session.more, isFalse);
      expect(rows.last.name, 'a b+%é1000');
    });

    test('prefix cutting into a nested key shows no nested rows', () async {
      final fake = FakeS3();
      await fake.start();
      addTearDown(fake.close);
      fake.put('b', 'folder/deep.txt', [1]);
      fake.put('b', 'folder/other.txt', [1]);
      fake.put('b', 'top.txt', [1]);
      final pager = (await S3Pager.forRemote(_Cfg(_cfg(fake)), _remote))!;
      addTearDown(pager.dispose);
      final direct = BigFolderPagingSession(
        pager: pager,
        remote: _remote,
        folder: 'b',
        startsWith: 'folder',
      );
      final rows = await direct.loadChunk(wantRows: 100, currentRows: 0);
      expect(rows.map((r) => (r.name, r.isDir)), [('folder', true)]);
      final nested = BigFolderPagingSession(
        pager: pager,
        remote: _remote,
        folder: 'b',
        startsWith: 'folder/d',
      );
      final none = await nested.loadChunk(wantRows: 100, currentRows: 0);
      expect(none, isEmpty);
      expect(nested.more, isFalse);
    });

    test('a full chunk caps at maxRows', () async {
      final fake = FakeS3();
      await fake.start();
      addTearDown(fake.close);
      for (var i = 0; i < 20; i++) {
        fake.put('b', 'f$i', [1]);
      }
      final pager = (await S3Pager.forRemote(_Cfg(_cfg(fake)), _remote))!;
      addTearDown(pager.dispose);
      final session = BigFolderPagingSession(
        pager: pager,
        remote: _remote,
        folder: 'b',
        startsWith: '',
      );
      final rows = await session.loadChunk(
        wantRows: 100,
        currentRows: 0,
        maxRows: 7,
      );
      expect(rows, hasLength(7));
      expect(session.capped, isTrue);
      expect(session.more, isFalse);
    });
  });

  group('fake S3 failures against the pager', () {
    late FakeS3 fake;
    setUp(() async {
      fake = FakeS3();
      await fake.start();
      fake.put('b', 'a.txt', [1]);
    });
    tearDown(() => fake.close());

    Future<S3Pager> open({
      Duration retryBase = const Duration(milliseconds: 1),
    }) async => (await S3Pager.forRemote(
      _Cfg(_cfg(fake)),
      _remote,
      retryBase: retryBase,
    ))!;

    test('429 and 503 are retried with a pause, then succeed', () async {
      var n = 0;
      fake.intercept = (r, bucket, key) async {
        if (r.method != 'GET' || bucket != 'b' || key.isNotEmpty) return false;
        n++;
        if (n <= 2) {
          r.response
            ..statusCode = n == 1 ? 429 : 503
            ..headers.set('retry-after', '0')
            ..headers.contentType = ContentType('application', 'xml')
            ..write(
              '<Error><Code>${n == 1 ? 'SlowDown' : 'SlowDown'}</Code>'
              '<Message>x</Message></Error>',
            );
          return true;
        }
        return false;
      };
      final pager = await open();
      addTearDown(pager.dispose);
      final page = await pager.fetchPage(bucket: 'b', prefix: '');
      expect(page.entries.single.key, 'a.txt');
      expect(n, 3);
    });

    test('403 is not retried and leaks no key in the error', () async {
      var n = 0;
      fake.intercept = (r, bucket, key) async {
        if (r.method != 'GET' || bucket != 'b') return false;
        n++;
        r.response
          ..statusCode = 403
          ..headers.contentType = ContentType('application', 'xml')
          ..write('<Error><Code>AccessDenied</Code></Error>');
        return true;
      };
      final pager = await open();
      addTearDown(pager.dispose);
      Object? err;
      try {
        await pager.fetchPage(bucket: 'b', prefix: '');
      } catch (e) {
        err = e;
      }
      expect(err, isA<S3PagingException>());
      expect('$err', contains('HTTP 403 AccessDenied'));
      expect('$err', isNot(contains(_secret)));
      expect('$err', isNot(contains(_access)));
      expect(pager.toString(), isNot(contains(_secret)));
      expect(pager.toString(), isNot(contains(_access)));
      expect(n, 1);
    });

    test('expired token (400) and broken XML return errors', () async {
      fake.intercept = (r, bucket, key) async {
        r.response
          ..statusCode = 400
          ..headers.contentType = ContentType('application', 'xml')
          ..write('<Error><Code>ExpiredToken</Code></Error>');
        return true;
      };
      final pager = await open();
      addTearDown(pager.dispose);
      await expectLater(
        pager.fetchPage(bucket: 'b', prefix: ''),
        throwsA(
          isA<S3PagingException>().having(
            (e) => e.message,
            'message',
            contains('ExpiredToken'),
          ),
        ),
      );
      fake.intercept = (r, bucket, key) async {
        r.response
          ..statusCode = 200
          ..write('<ListBucketResult><Contents>');
        return true;
      };
      await expectLater(
        pager.fetchPage(bucket: 'b', prefix: ''),
        throwsA(
          isA<S3PagingException>().having(
            (e) => e.message,
            'message',
            contains('bad response XML'),
          ),
        ),
      );
    });

    test('a redirect is never followed', () async {
      var n = 0;
      fake.intercept = (r, bucket, key) async {
        n++;
        r.response
          ..statusCode = 302
          ..headers.set('location', 'http://other.invalid/b?x=1');
        return true;
      };
      final pager = await open();
      addTearDown(pager.dispose);
      await expectLater(
        pager.fetchPage(bucket: 'b', prefix: ''),
        throwsA(
          isA<S3PagingException>().having(
            (e) => e.message,
            'message',
            contains('redirect'),
          ),
        ),
      );
      expect(n, 1);
    });

    test('a truncated v2 page without a token returns an error', () async {
      fake.intercept = (r, bucket, key) async {
        r.response
          ..statusCode = 200
          ..headers.contentType = ContentType('application', 'xml')
          ..write(
            '<ListBucketResult><IsTruncated>true</IsTruncated>'
            '<Contents><Key>a.txt</Key><Size>1</Size></Contents>'
            '</ListBucketResult>',
          );
        return true;
      };
      final pager = await open();
      addTearDown(pager.dispose);
      await expectLater(
        pager.fetchPage(bucket: 'b', prefix: ''),
        throwsA(
          isA<S3PagingException>().having(
            (e) => e.message,
            'message',
            contains('truncated page without a next token'),
          ),
        ),
      );
    });

    test('an endless continuation token is stopped', () async {
      fake.intercept = (r, bucket, key) async {
        r.response
          ..statusCode = 200
          ..headers.contentType = ContentType('application', 'xml')
          ..write(
            _xmlPage(
              truncated: true,
              token: 'same-token',
              keys: [('a.txt', 1)],
            ),
          );
        return true;
      };
      final pager = await open();
      addTearDown(pager.dispose);
      final session = BigFolderPagingSession(
        pager: pager,
        remote: _remote,
        folder: 'b',
        startsWith: '',
      );
      await expectLater(
        session.loadChunk(wantRows: 5000, currentRows: 0),
        throwsA(
          isA<S3PagingException>().having(
            (e) => e.message,
            'message',
            contains('repeated'),
          ),
        ),
      );
    });

    test('dispose forgets the key and further pages are refused', () async {
      final pager = await open();
      expect(pager.toString(), 'S3Pager');
      pager.dispose();
      expect(pager.toString(), isNot(contains(_secret)));
      await expectLater(
        pager.fetchPage(bucket: 'b', prefix: ''),
        throwsA(
          isA<S3PagingException>().having(
            (e) => e.message,
            'message',
            'pager closed',
          ),
        ),
      );
    });

    test('Stop cancels a paused retry', () async {
      fake.intercept = (r, bucket, key) async {
        r.response
          ..statusCode = 503
          ..headers.set('retry-after', '2');
        return true;
      };
      final pager = await open(retryBase: const Duration(milliseconds: 1));
      final pending = pager.fetchPage(bucket: 'b', prefix: '');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      pager.cancel();
      await expectLater(pending, throwsA(isA<S3PagingException>()));
      pager.dispose();
    });
  });

  test(
    'a failing later page is all-or-nothing and retries without loss',
    () async {
      final fake = FakeS3();
      await fake.start();
      addTearDown(fake.close);
      var bad = true;
      fake.intercept = (r, bucket, key) async {
        final token = r.uri.queryParameters['continuation-token'];
        r.response
          ..statusCode = 200
          ..headers.contentType = ContentType('application', 'xml');
        if (token == null) {
          r.response.write(
            _xmlPage(truncated: true, token: 't1', keys: [('f0', 1)]),
          );
        } else if (bad) {
          r.response.write(
            _xmlPage(truncated: true, token: 't1', keys: [('f1', 1)]),
          );
        } else {
          r.response.write(_xmlPage(truncated: false, keys: [('f1', 1)]));
        }
        return true;
      };
      final pager = (await S3Pager.forRemote(_Cfg(_cfg(fake)), _remote))!;
      addTearDown(pager.dispose);
      final session = BigFolderPagingSession(
        pager: pager,
        remote: _remote,
        folder: 'b',
        startsWith: '',
      );
      Object? error;
      try {
        await session.loadChunk(wantRows: 5, currentRows: 0);
      } catch (e) {
        error = e;
      }
      expect(error, isA<BigFolderChunkInterrupted>());
      final interrupted = error! as BigFolderChunkInterrupted;
      expect(interrupted.unsupportedName, isFalse);
      expect(interrupted.rows.map((f) => f.name), ['f0']);
      // The failing page was not committed to seen rows or its token.
      bad = false;
      final retry = await session.loadChunk(wantRows: 5, currentRows: 1);
      expect(retry.map((f) => f.name), ['f1']);
    },
  );

  test('a missing next token after a good page returns its rows', () async {
    final fake = FakeS3();
    await fake.start();
    addTearDown(fake.close);
    var bad = true;
    fake.intercept = (r, bucket, key) async {
      final token = r.uri.queryParameters['continuation-token'];
      r.response
        ..statusCode = 200
        ..headers.contentType = ContentType('application', 'xml');
      if (token == null) {
        r.response.write(
          _xmlPage(truncated: true, token: 't1', keys: [('f0', 1)]),
        );
      } else if (bad) {
        r.response.write(_xmlPage(truncated: true, keys: [('f1', 1)]));
      } else {
        r.response.write(_xmlPage(truncated: false, keys: [('f1', 1)]));
      }
      return true;
    };
    final pager = (await S3Pager.forRemote(_Cfg(_cfg(fake)), _remote))!;
    addTearDown(pager.dispose);
    final session = BigFolderPagingSession(
      pager: pager,
      remote: _remote,
      folder: 'b',
      startsWith: '',
    );
    Object? error;
    try {
      await session.loadChunk(wantRows: 5, currentRows: 0);
    } catch (e) {
      error = e;
    }
    expect(error, isA<BigFolderChunkInterrupted>());
    expect((error as BigFolderChunkInterrupted).rows.map((f) => f.name), [
      'f0',
    ]);
    bad = false;
    final retry = await session.loadChunk(wantRows: 5, currentRows: 1);
    expect(retry.map((f) => f.name), ['f1']);
  });

  test(
    'an unsafe name on a later page interrupts with rows and no seen loss',
    () async {
      final fake = FakeS3();
      await fake.start();
      addTearDown(fake.close);
      var bad = true;
      fake.intercept = (r, bucket, key) async {
        final token = r.uri.queryParameters['continuation-token'];
        r.response
          ..statusCode = 200
          ..headers.contentType = ContentType('application', 'xml');
        if (token == null) {
          r.response.write(
            _xmlPage(truncated: true, token: 't1', keys: [('f0', 1)]),
          );
        } else if (bad) {
          r.response.write(
            '<?xml version="1.0" encoding="UTF-8"?><ListBucketResult>'
            '<EncodingType>url</EncodingType><IsTruncated>false</IsTruncated>'
            '<Contents><Key>bad%EF%BC%8E</Key><Size>1</Size></Contents>'
            '</ListBucketResult>',
          );
        } else {
          r.response.write(_xmlPage(truncated: false, keys: [('f1', 1)]));
        }
        return true;
      };
      final pager = (await S3Pager.forRemote(_Cfg(_cfg(fake)), _remote))!;
      addTearDown(pager.dispose);
      final session = BigFolderPagingSession(
        pager: pager,
        remote: _remote,
        folder: 'b',
        startsWith: '',
      );
      Object? error;
      try {
        await session.loadChunk(wantRows: 5, currentRows: 0);
      } catch (e) {
        error = e;
      }
      expect(error, isA<BigFolderChunkInterrupted>());
      final interrupted = error! as BigFolderChunkInterrupted;
      expect(interrupted.unsupportedName, isTrue);
      expect(interrupted.rows.map((f) => f.name), ['f0']);
      // The failing page was not committed; retry sees its replacement.
      bad = false;
      final retry = await session.loadChunk(wantRows: 5, currentRows: 1);
      expect(retry.map((f) => f.name), ['f1']);
    },
  );
  group('names, options, flags and endpoints', () {
    test('unsafe name parts throw; safe names map unchanged', () {
      final bad = [
        '',
        '.',
        '..',
        'ctl\x01',
        'del\x7f',
        'c1\u0085',
        'sym\u2400',
        'sym\u2421',
        'quote\u201b',
        'full.\uff0e',
        'full/\uff0f',
        'a\uff0eb',
        'a\uff0fb',
      ];
      for (final part in bad) {
        expect(
          isSafeS3NamePart(part),
          isFalse,
          reason: part.codeUnits.toString(),
        );
        if (part.isEmpty) continue;
        expect(
          () => s3EntryToFile(
            S3PageEntry.object(key: 'b/$part', size: 1),
            folder: 'b',
            folderPrefix: 'b/',
          ),
          throwsA(isA<S3PagingException>()),
          reason: part.codeUnits.toString(),
        );
      }
      for (final key in ['b//x', 'b/./x', 'b/x/../y']) {
        expect(
          () => s3EntryToFile(
            S3PageEntry.object(key: key, size: 1),
            folder: 'b',
            folderPrefix: 'b/',
          ),
          throwsA(isA<S3PagingException>()),
          reason: key,
        );
      }
      for (final part in [
        'normal.txt',
        'a b.txt',
        'a..b',
        '.hidden',
        'café.txt',
        'full：x',
        'full＊x',
        'a+b%c',
      ]) {
        expect(isSafeS3NamePart(part), isTrue, reason: part);
        final row = s3EntryToFile(
          S3PageEntry.object(key: 'b/$part', size: 1),
          folder: 'b',
          folderPrefix: 'b/',
        );
        expect(row?.name, part);
      }
      expect(
        () => s3FolderTarget('b/x/../y'),
        throwsA(isA<S3PagingException>()),
      );
      expect(() => s3FolderTarget('b//x'), throwsA(isA<S3PagingException>()));
      expect(() => s3FolderTarget('b/./x'), throwsA(isA<S3PagingException>()));
      expect(() => checkS3NameParts('../x'), throwsA(isA<S3PagingException>()));
    });

    test('parsed key with invalid directory part is rejected', () {
      expect(
        () => s3EntryToFile(
          const S3PageEntry.prefix('b/x/../'),
          folder: 'b',
          folderPrefix: 'b/',
        ),
        throwsA(isA<S3PagingException>()),
      );
    });

    test('a file and a folder of one name both survive mapping', () {
      final file = s3EntryToFile(
        const S3PageEntry.object(key: 'b/foo', size: 1),
        folder: 'b',
        folderPrefix: 'b/',
      );
      final dir = s3EntryToFile(
        const S3PageEntry.prefix('b/foo/'),
        folder: 'b',
        folderPrefix: 'b/',
      );
      expect((file?.name, file?.isDir), ('foo', false));
      expect((dir?.name, dir?.isDir), ('foo', true));
    });

    test('unsupported config options stay on step 1', () async {
      final fake = FakeS3();
      await fake.start();
      addTearDown(fake.close);
      Future<S3Pager?> open(Map<String, dynamic> extra) =>
          S3Pager.forRemote(_Cfg(_cfg(fake, extra: extra)), _remote);
      for (final extra in <Map<String, dynamic>>[
        {'versions': 'true'},
        {'version_at': '2020-01-01T00:00:00Z'},
        {'version_deleted': 'true'},
        {'encoding': 'Raw'},
        {'directory_bucket': 'true'},
        {'requester_pays': 'true'},
      ]) {
        expect(await open(extra), isNull, reason: '$extra');
      }
      final defaults = await open({
        'versions': 'false',
        'version_deleted': 'false',
        'directory_bucket': 'false',
        'requester_pays': 'false',
        'encoding': 'Slash,InvalidUtf8,Dot',
      });
      expect(defaults, isNotNull);
      defaults!.dispose();
    });

    test('engine flags are an allow list, exact names only', () async {
      final fake = FakeS3();
      await fake.start();
      addTearDown(fake.close);
      Future<S3Pager?> open(String flags) =>
          S3Pager.forRemote(_Cfg(_cfg(fake)), _remote, engineFlags: flags);
      final allowed = await open(
        '--log-level INFO --transfers 8 --checkers=16 '
        '--buffer-size 32M --bwlimit "10 M" --tpslimit 5 '
        '--multi-thread-streams 4 --retries 3 --stats-one-line',
      );
      expect(allowed, isNotNull);
      allowed!.dispose();
      for (final flags in [
        '--include *.txt',
        '--exclude *.tmp',
        '--filter "- *.tmp"',
        '--files-from-list /tmp/list',
        '--s3-list-version 1',
        '--s3-force-path-style true',
        '--header "X-Test: 1"',
        '--bind 127.0.0.1',
        '--ca-cert /tmp/ca.pem',
        '--client-cert /tmp/c.pem',
        '--http-proxy http://proxy:8080',
        '--log-level',
        '--log-level-fake INFO',
        '--x--log-level INFO',
        '--log-level=DEBUG --unknown',
        '--stats-one-line=1',
        'positional',
      ]) {
        expect(await open(flags), isNull, reason: flags);
      }
    });

    test('attached engines, web and IPv6 endpoints are not paged', () async {
      final fake = FakeS3();
      await fake.start();
      addTearDown(fake.close);
      final attached = RemoteRcloneClient(
        baseUrl: Uri.parse('http://127.0.0.1:5572/'),
      );
      expect(
        await S3Pager.forRemote(attached, _remote, engineFlags: ''),
        isNull,
      );
      await attached.quit();
      for (final endpoint in [
        'http://[::1]:9000',
        'https://[2001:db8::1]/base',
      ]) {
        expect(
          await S3Pager.forRemote(
            _Cfg(_cfg(fake, endpoint: endpoint)),
            _remote,
            httpClient: _CaptureClient(),
          ),
          isNull,
          reason: endpoint,
        );
      }
      final capture = _CaptureClient();
      S3Pager? badUrl;
      try {
        badUrl = await S3Pager.forRemote(
          _Cfg(_cfg(fake, endpoint: 'http://127.0.0.1:1/%ZZ')),
          _remote,
          httpClient: capture,
        );
      } catch (e) {
        fail('forRemote threw ${e.runtimeType}: $e');
      }
      if (badUrl != null) {
        try {
          await badUrl.fetchPage(bucket: 'b', prefix: '');
        } catch (e) {
          expect(e, isA<S3PagingException>());
        } finally {
          badUrl.dispose();
        }
      }
    });

    test('v1 fallback marker is the greatest key or prefix', () async {
      final fake = FakeS3();
      await fake.start();
      addTearDown(fake.close);
      fake.intercept = (r, bucket, key) async {
        r.response
          ..statusCode = 200
          ..headers.contentType = ContentType('application', 'xml')
          ..write(
            '<ListBucketResult><IsTruncated>true</IsTruncated>'
            '<Contents><Key>b/z.txt</Key><Size>1</Size></Contents>'
            '<CommonPrefixes><Prefix>b/a/</Prefix></CommonPrefixes>'
            '</ListBucketResult>',
          );
        return true;
      };
      final pager = (await S3Pager.forRemote(
        _Cfg(_cfg(fake, provider: 'Other')),
        _remote,
      ))!;
      addTearDown(pager.dispose);
      final page = await pager.fetchPage(bucket: 'b', prefix: '');
      expect(page.nextToken, 'b/z.txt');
    });

    test('a v1 marker that goes backwards stops the session', () async {
      final fake = FakeS3();
      await fake.start();
      addTearDown(fake.close);
      var page = 0;
      fake.intercept = (r, bucket, key) async {
        page++;
        final token = page == 1 ? 'b/m' : 'b/a';
        r.response
          ..statusCode = 200
          ..headers.contentType = ContentType('application', 'xml')
          ..write(
            '<ListBucketResult><IsTruncated>true</IsTruncated>'
            '<NextMarker>$token</NextMarker>'
            '<Contents><Key>b/$token</Key><Size>1</Size></Contents>'
            '</ListBucketResult>',
          );
        return true;
      };
      final pager = (await S3Pager.forRemote(
        _Cfg(_cfg(fake, provider: 'Other')),
        _remote,
      ))!;
      addTearDown(pager.dispose);
      final session = BigFolderPagingSession(
        pager: pager,
        remote: _remote,
        folder: 'b',
        startsWith: '',
      );
      await expectLater(
        session.loadChunk(wantRows: 5000, currentRows: 0),
        throwsA(
          isA<S3PagingException>().having(
            (e) => e.message,
            'message',
            contains('marker did not advance'),
          ),
        ),
      );
    });

    test(
      'an interrupted chunk returns its fetched rows and keeps the token',
      () async {
        final fake = FakeS3();
        await fake.start();
        addTearDown(fake.close);
        for (var i = 0; i < 1500; i++) {
          fake.put('b', 'f${i.toString().padLeft(5, '0')}', [1]);
        }
        var failNextPage = true;
        fake.intercept = (r, bucket, key) async {
          final token = r.uri.queryParameters['continuation-token'];
          if (failNextPage && token != null) {
            failNextPage = false;
            r.response
              ..statusCode = 403
              ..headers.contentType = ContentType('application', 'xml')
              ..write('<Error><Code>AccessDenied</Code></Error>');
            return true;
          }
          return false;
        };
        final pager = (await S3Pager.forRemote(
          _Cfg(_cfg(fake)),
          _remote,
          retryBase: const Duration(milliseconds: 1),
        ))!;
        addTearDown(pager.dispose);
        final session = BigFolderPagingSession(
          pager: pager,
          remote: _remote,
          folder: 'b',
          startsWith: '',
        );
        List<RcloneFile> first = const [];
        Object? error;
        try {
          await session.loadChunk(wantRows: 2000, currentRows: 0);
        } catch (e) {
          error = e;
          if (e is BigFolderChunkInterrupted) first = e.rows;
        }
        expect(error, isA<BigFolderChunkInterrupted>());
        expect(first, hasLength(1000));
        final rest = await session.loadChunk(
          wantRows: 2000,
          currentRows: first.length,
        );
        expect(first.length + rest.length, 1500);
        expect(session.more, isFalse);
      },
    );
  });

  group('nameTaken', () {
    test(
      'none, file, folder and both with two max-keys=1 lists each',
      () async {
        final fake = FakeS3();
        await fake.start();
        addTearDown(fake.close);
        fake.put('b', 'big/only-file', [1]);
        fake.put('b', 'big/only-folder/inside', [2]);
        fake.put('b', 'big/both', [3]);
        fake.put('b', 'big/both/inside', [4]);
        final pager = (await S3Pager.forRemote(_Cfg(_cfg(fake)), _remote))!;
        addTearDown(pager.dispose);
        Future<S3NameTaken> at(String name) async {
          final before = fake.queries.length;
          final result = await pager.nameTaken('b', 'big/', name);
          final qs = fake.queries.sublist(before);
          expect(qs, hasLength(2), reason: name);
          expect(qs[0].queryParameters['prefix'], 'big/$name');
          expect(qs[0].queryParameters['max-keys'], '1');
          expect(qs[0].queryParameters['list-type'], '2');
          expect(qs[0].queryParameters['encoding-type'], 'url');
          expect(qs[1].queryParameters['prefix'], 'big/$name/');
          expect(qs[1].queryParameters['max-keys'], '1');
          return result;
        }

        expect(await at('missing'), S3NameTaken.none);
        expect(await at('only-file'), S3NameTaken.file);
        expect(await at('only-folder'), S3NameTaken.folder);
        expect(await at('both'), S3NameTaken.both);
        // A name that is a prefix of another key is not the exact name.
        expect(await at('only'), S3NameTaken.none);
      },
    );

    test(
      'bucket root folderPrefix and v1 pager use the same name rules',
      () async {
        final fake = FakeS3();
        await fake.start();
        addTearDown(fake.close);
        fake.put('b', 'root-file', [1]);
        fake.put('b', 'root-folder/a', [1]);
        final v2 = (await S3Pager.forRemote(
          _Cfg(_cfg(fake, provider: 'Minio')),
          _remote,
        ))!;
        addTearDown(v2.dispose);
        expect(await v2.nameTaken('b', '', 'root-file'), S3NameTaken.file);
        expect(await v2.nameTaken('b', '', 'root-folder'), S3NameTaken.folder);
        expect(await v2.nameTaken('b', '', 'nope'), S3NameTaken.none);

        final v1 = (await S3Pager.forRemote(
          _Cfg(_cfg(fake, provider: 'Other')),
          _remote,
        ))!;
        addTearDown(v1.dispose);
        expect(await v1.nameTaken('b', '', 'root-file'), S3NameTaken.file);
        expect(await v1.nameTaken('b', '', 'root-folder'), S3NameTaken.folder);
        expect(
          fake.queries.where((q) => q.queryParameters['list-type'] == '2'),
          isNotEmpty,
        );
        expect(
          fake.queries.any(
            (q) =>
                q.queryParameters['list-type'] != '2' &&
                q.queryParameters['max-keys'] == '1',
          ),
          isTrue,
        );
      },
    );

    test('unsafe names are refused before any request', () async {
      final fake = FakeS3();
      await fake.start();
      addTearDown(fake.close);
      final pager = (await S3Pager.forRemote(_Cfg(_cfg(fake)), _remote))!;
      addTearDown(pager.dispose);
      for (final bad in [
        '',
        '.',
        '..',
        'a/b',
        'ctl\x01',
        'del\x7f',
        'sym\u2400',
        'quote\u201b',
        'full\uff0e',
        'full\uff0f',
      ]) {
        await expectLater(
          pager.nameTaken('b', 'big/', bad),
          throwsA(isA<S3UnsupportedNameException>()),
          reason: bad.codeUnits.toString(),
        );
        expect(fake.requests, isEmpty, reason: bad.codeUnits.toString());
      }
      await expectLater(
        pager.nameTaken('b', 'bad/../', 'x'),
        throwsA(isA<S3UnsupportedNameException>()),
      );
      expect(fake.requests, isEmpty);
    });

    test(
      'a list error fails the check and never becomes a free name',
      () async {
        final fake = FakeS3();
        await fake.start();
        addTearDown(fake.close);
        fake.put('b', 'big/x', [1]);
        fake.intercept = (r, bucket, key) async {
          r.response
            ..statusCode = 403
            ..headers.contentType = ContentType('application', 'xml')
            ..write('<Error><Code>AccessDenied</Code></Error>');
          return true;
        };
        final pager = (await S3Pager.forRemote(
          _Cfg(_cfg(fake)),
          _remote,
          retryBase: const Duration(milliseconds: 1),
        ))!;
        addTearDown(pager.dispose);
        await expectLater(
          pager.nameTaken('b', 'big/', 'missing'),
          throwsA(isA<S3PagingException>()),
        );
        expect(fake.requests, hasLength(1));
      },
    );
  });
}

/// S3Pager against rclone's own provider quirks and option defaults for all
/// four engines, plus the config Airclone 1.4.2 wrote.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/config_io.dart';
import 'package:airclone/src/state/s3_pager.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_test/flutter_test.dart';

const _remote = Remote(name: 's3test', type: 's3', fs: 's3test:');

class _Cfg implements RcloneClient {
  _Cfg(this.values, {this.version});
  final Map<String, dynamic> values;
  final String? version;
  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    if (method == 'config/get') return values;
    if (method == 'core/version') {
      return version == null ? const {} : {'version': version};
    }
    return const {};
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _CaptureClient extends http.BaseClient {
  final requests = <http.BaseRequest>[];
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests.add(request);
    final body = utf8.encode(
      '<?xml version="1.0" encoding="UTF-8"?><ListBucketResult>'
      '<Name>bucket</Name><IsTruncated>false</IsTruncated>'
      '</ListBucketResult>',
    );
    return http.StreamedResponse(
      Stream.value(body),
      200,
      headers: {'content-type': 'application/xml'},
    );
  }
}

class _TimeoutClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      Future<http.StreamedResponse>.error(TimeoutException('slow'));
}

Map<String, dynamic> _fixture() =>
    (jsonDecode(
          File('test/fixtures/s3_options_providers.json').readAsStringSync(),
        )
        as Map<String, dynamic>);

Map<String, dynamic> _appConfig(
  Map<String, dynamic> options, {
  required String provider,
  bool includeDefaults = true,
}) {
  final values = <String, dynamic>{'type': 's3'};
  if (includeDefaults) {
    for (final e in options.entries) {
      final o = e.value as Map<String, dynamic>;
      final d = '${o['default'] ?? ''}';
      if (d.isNotEmpty) values[e.key] = d;
    }
  }
  values['provider'] = provider;
  values['access_key_id'] = 'test-access-key';
  values['secret_access_key'] = 'test-secret-key';
  return values;
}

Map<String, dynamic> _minimalConfig({
  String provider = 'Other',
  Map<String, dynamic> extra = const {},
}) => {
  'type': 's3',
  'provider': provider,
  'access_key_id': 'test-access-key',
  'secret_access_key': 'test-secret-key',
  ...extra,
};

Future<void> _expectPager(
  Map<String, dynamic> cfg, {
  String? version,
  required bool pathStyle,
  required int listVersion,
  required bool listUrlEncode,
  String endpoint = 'https://s3.us-east-1.amazonaws.com',
  String region = 'us-east-1',
  http.Client? httpClient,
}) async {
  final pager = await S3Pager.forRemote(
    _Cfg(cfg, version: version),
    _remote,
    httpClient: httpClient,
  );
  expect(pager, isNotNull, reason: '$cfg');
  expect(pager!.bucketPathStyle, pathStyle, reason: '$cfg');
  expect(pager.listVersion, listVersion, reason: '$cfg');
  expect(pager.listUrlEncode, listUrlEncode, reason: '$cfg');
  expect(pager.region, region, reason: '$cfg');
  expect(pager.endpoint.toString(), endpoint, reason: '$cfg');
  pager.dispose();
}

void main() {
  final data = _fixture();
  final versions = data['versions'] as Map<String, dynamic>;

  group('all providers in all four pinned engines', () {
    for (final v in versions.keys) {
      final version = versions[v] as Map<String, dynamic>;
      final providers = version['providers'] as Map<String, dynamic>;
      final options = version['options'] as Map<String, dynamic>;
      test('rclone $v: every provider, guided and advanced defaults', () async {
        for (final e in providers.entries) {
          final q = e.value as Map<String, dynamic>;
          for (final includeDefaults in [true, false]) {
            // Guided fills only the required fields plus the defaults the
            // form also sends; Advanced sends the same defaults with all
            // options visible. Both produce this config.
            final cfg = _appConfig(
              options,
              provider: e.key,
              includeDefaults: includeDefaults,
            );
            await _expectPager(
              cfg,
              version: 'v$v',
              pathStyle: q['pathStyle'] as bool,
              listVersion: q['listVersion'] as int,
              listUrlEncode: q['listUrlEncode'] as bool,
            );
          }
        }
      });
    }
  });

  group('all S3 options', () {
    final options =
        (versions['1.76.1'] as Map<String, dynamic>)['options']
            as Map<String, dynamic>;

    test('every option empty, default written and another value', () async {
      const rejectedOther = {
        'env_auth',
        'role_arn',
        'v2_auth',
        'versions',
        'version_at',
        'version_deleted',
        'encoding',
        'directory_bucket',
        'requester_pays',
        'sts_endpoint',
        'use_dual_stack',
        'use_accelerate_endpoint',
        'use_arn_region',
      };
      const keys = {'access_key_id', 'secret_access_key'};
      for (final e in options.entries) {
        final name = e.key;
        final o = e.value as Map<String, dynamic>;
        final type = o['type'] as String;
        final d = '${o['default'] ?? ''}';
        // (a) empty value: same as unset; only the two static credentials
        // cannot be empty.
        final empty = _minimalConfig(extra: {name: ''});
        final pEmpty = await S3Pager.forRemote(_Cfg(empty), _remote);
        if (keys.contains(name)) {
          expect(pEmpty, isNull, reason: name);
        } else {
          expect(pEmpty, isNotNull, reason: '$name empty');
          pEmpty!.dispose();
        }
        // (b) the default written out. The form itself never writes the two
        // empty string defaults; for every option that it does write, the
        // pager must accept it.
        final def = _minimalConfig(extra: {name: d});
        final pDef = await S3Pager.forRemote(_Cfg(def), _remote);
        if (keys.contains(name) && d.isEmpty) {
          expect(pDef, isNull, reason: name);
        } else {
          expect(pDef, isNotNull, reason: '$name default "$d"');
          pDef!.dispose();
        }
        // (c) another ordinary value.
        String other;
        if (name == 'encoding') {
          other = 'Raw';
        } else if (name == 'version_at') {
          other = '2020-01-01T00:00:00Z';
        } else if (name == 'provider') {
          other = 'AWS';
        } else if (name == 'region') {
          other = 'eu-west-1';
        } else if (name == 'endpoint') {
          other = 'https://example.invalid';
        } else if (name == 'access_key_id' || name == 'secret_access_key') {
          other = 'other-test-key';
        } else if (name == 'role_arn') {
          other = 'arn:aws:iam::1:role/test';
        } else if (name == 'sts_endpoint') {
          other = 'https://sts.example.invalid';
        } else if (type == 'bool') {
          other = d == 'true' ? 'false' : 'true';
        } else if (type == 'Tristate') {
          other = 'true';
        } else if (type == 'int' ||
            type == 'SizeSuffix' ||
            type == 'Bits' ||
            type == 'Duration') {
          other = '7';
        } else {
          other = 'test-value';
        }
        final cfg = _minimalConfig(extra: {name: other});
        final pOther = await S3Pager.forRemote(_Cfg(cfg), _remote);
        if (rejectedOther.contains(name)) {
          expect(pOther, isNull, reason: '$name = $other');
        } else {
          expect(pOther, isNotNull, reason: '$name = $other');
          pOther!.dispose();
        }
      }
    });

    test('bool and tristate spellings rclone accepts', () async {
      for (final v in ['false', 'False', 'FALSE', '0']) {
        final p = await S3Pager.forRemote(
          _Cfg(_minimalConfig(extra: {'env_auth': v})),
          _remote,
        );
        expect(p, isNotNull, reason: v);
        p!.dispose();
      }
      for (final v in ['unset', 'UNSET', 'nil', 'null', '']) {
        final p = await S3Pager.forRemote(
          _Cfg(_minimalConfig(extra: {'list_url_encode': v})),
          _remote,
        );
        expect(p, isNotNull, reason: v);
        p!.dispose();
      }
      for (final v in ['trUe', 'yes', '2']) {
        expect(
          await S3Pager.forRemote(
            _Cfg(_minimalConfig(extra: {'v2_auth': v})),
            _remote,
          ),
          isNull,
          reason: v,
        );
      }
    });

    test('version_at off in any case is unset; a time is versioned', () async {
      for (final v in ['off', 'OFF', 'Off', '', '0001-01-01T00:00:00Z']) {
        final p = await S3Pager.forRemote(
          _Cfg(_minimalConfig(extra: {'version_at': v})),
          _remote,
        );
        expect(p, isNotNull, reason: v);
        p!.dispose();
      }
      expect(
        await S3Pager.forRemote(
          _Cfg(_minimalConfig(extra: {'version_at': '2020-01-01T00:00:00Z'})),
          _remote,
        ),
        isNull,
      );
    });

    test('encoding compares the parsed mask, not one spelling', () async {
      for (final v in [
        'Slash,InvalidUtf8,Dot',
        'Dot,Slash,InvalidUtf8',
        ' Slash , InvalidUtf8 , Dot ',
        'InvalidUtf8,Dot,Slash,Dot',
        '50331650',
      ]) {
        final p = await S3Pager.forRemote(
          _Cfg(_minimalConfig(extra: {'encoding': v})),
          _remote,
        );
        expect(p, isNotNull, reason: v);
        p!.dispose();
      }
      for (final v in ['Raw', 'None', 'Slash,InvalidUtf8', 'Slash,,Dot']) {
        expect(
          await S3Pager.forRemote(
            _Cfg(_minimalConfig(extra: {'encoding': v})),
            _remote,
          ),
          isNull,
          reason: v,
        );
      }
    });

    test(
      'list_version 0 follows the provider, 1/2 override, other is v2',
      () async {
        await _expectPager(
          _minimalConfig(
            provider: 'Other',
            extra: {'list_version': '0', 'list_url_encode': 'unset'},
          ),
          pathStyle: true,
          listVersion: 1,
          listUrlEncode: false,
        );
        await _expectPager(
          _minimalConfig(provider: 'Other', extra: {'list_version': '1'}),
          pathStyle: true,
          listVersion: 1,
          listUrlEncode: false,
        );
        await _expectPager(
          _minimalConfig(provider: 'Other', extra: {'list_version': '2'}),
          pathStyle: true,
          listVersion: 2,
          listUrlEncode: false,
        );
        await _expectPager(
          _minimalConfig(provider: 'Other', extra: {'list_version': '7'}),
          pathStyle: true,
          listVersion: 2,
          listUrlEncode: false,
        );
        expect(
          await S3Pager.forRemote(
            _Cfg(_minimalConfig(extra: {'list_version': 'two'})),
            _remote,
          ),
          isNull,
        );
      },
    );

    test('force_path_style follows each provider quirk both ways', () async {
      for (final (provider, written, expected) in [
        ('AWS', 'true', false),
        ('AWS', 'false', false),
        ('Minio', 'true', true),
        ('Minio', 'false', false),
        ('Other', '', true),
        ('Cloudflare', 'true', true),
        ('Cloudflare', 'false', false),
        ('Hetzner', 'true', false),
        ('Hetzner', 'false', false),
      ]) {
        final extra = written.isEmpty
            ? <String, dynamic>{}
            : {'force_path_style': written};
        final p = await S3Pager.forRemote(
          _Cfg(_minimalConfig(provider: provider, extra: extra)),
          _remote,
        );
        expect(p, isNotNull, reason: '$provider $written');
        expect(p!.bucketPathStyle, expected, reason: '$provider $written');
        p.dispose();
      }
    });

    test(
      'provider names unknown to the engine fall back like rclone',
      () async {
        final fastly = _minimalConfig(provider: 'Fastly');
        await _expectPager(
          fastly,
          version: 'v1.76.1',
          pathStyle: true,
          listVersion: 2,
          listUrlEncode: true,
        );
        await _expectPager(
          fastly,
          version: 'v1.75.2',
          pathStyle: true,
          listVersion: 2,
          listUrlEncode: true,
        );
        await _expectPager(
          fastly,
          version: 'v1.73.5',
          pathStyle: true,
          listVersion: 1,
          listUrlEncode: false,
        );
        await _expectPager(
          _minimalConfig(provider: 'StackPath'),
          version: 'v1.76.1',
          pathStyle: true,
          listVersion: 1,
          listUrlEncode: false,
        );
        await _expectPager(
          _minimalConfig(provider: 'Autonomys'),
          version: 'v1.74.4',
          pathStyle: true,
          listVersion: 1,
          listUrlEncode: false,
        );
        // US3 is listed from 1.74.4 but uses Other quirks until 1.76.1.
        for (final old in ['v1.73.5', 'v1.74.4', 'v1.75.2']) {
          await _expectPager(
            _minimalConfig(provider: 'US3'),
            version: old,
            pathStyle: true,
            listVersion: 1,
            listUrlEncode: false,
          );
        }
        await _expectPager(
          _minimalConfig(provider: 'US3'),
          version: 'v1.76.1',
          pathStyle: false,
          listVersion: 1,
          listUrlEncode: true,
        );
        expect(
          await S3Pager.forRemote(
            _Cfg(_minimalConfig(provider: 'Nope')),
            _remote,
          ),
          isNull,
        );
      },
    );
  });

  group('endpoint, region and host style', () {
    test('default endpoint and region per provider', () async {
      for (final provider in ['AWS', 'Other', 'Hetzner', 'Minio']) {
        final p = await S3Pager.forRemote(
          _Cfg(_minimalConfig(provider: provider)),
          _remote,
        );
        expect(p, isNotNull);
        expect(p!.endpoint.toString(), 'https://s3.us-east-1.amazonaws.com');
        expect(p.region, 'us-east-1');
        p.dispose();
      }
      final eu = await S3Pager.forRemote(
        _Cfg(_minimalConfig(provider: 'Other', extra: {'region': 'eu-west-1'})),
        _remote,
      );
      expect(eu!.endpoint.toString(), 'https://s3.eu-west-1.amazonaws.com');
      expect(eu.region, 'eu-west-1');
      eu.dispose();
      final cn = await S3Pager.forRemote(
        _Cfg(
          _minimalConfig(provider: 'Other', extra: {'region': 'cn-north-1'}),
        ),
        _remote,
      );
      expect(cn!.endpoint.toString(), 'https://s3.cn-north-1.amazonaws.com.cn');
      cn.dispose();
      expect(
        await S3Pager.forRemote(
          _Cfg(
            _minimalConfig(
              provider: 'Other',
              extra: {'region': 'other-v2-signature'},
            ),
          ),
          _remote,
        ),
        isNull,
      );
    });

    test('endpoint text adds https and rejects malformed URLs', () async {
      final bare = await S3Pager.forRemote(
        _Cfg(_minimalConfig(extra: {'endpoint': 'example.invalid'})),
        _remote,
      );
      expect(bare!.endpoint.toString(), 'https://example.invalid');
      bare.dispose();
      for (final bad in [
        'http://[::1]:9000',
        'https://[2001:db8::1]/base',
        'http://example.invalid/?x=1',
        'http://example.invalid/#f',
      ]) {
        expect(
          await S3Pager.forRemote(
            _Cfg(_minimalConfig(extra: {'endpoint': bad})),
            _remote,
          ),
          isNull,
          reason: bad,
        );
      }
    });

    test('virtual host, IP fallback, invalid bucket and base paths', () async {
      Future<http.Request> open(
        String provider,
        String? endpoint,
        String bucket, {
        Map<String, dynamic> extra = const {},
      }) async {
        final cfg = _minimalConfig(
          provider: provider,
          extra: {'endpoint': ?endpoint, ...extra},
        );
        final cap = _CaptureClient();
        final pager = await S3Pager.forRemote(
          _Cfg(cfg),
          _remote,
          httpClient: cap,
        );
        expect(pager, isNotNull, reason: '$provider $endpoint');
        await pager!.fetchPage(bucket: bucket, prefix: '');
        pager.dispose();
        return cap.requests.single as http.Request;
      }

      var r = await open('AWS', null, 'mybucket');
      expect(r.url.host, 'mybucket.s3.us-east-1.amazonaws.com');
      expect(r.url.path, '/');
      r = await open('Other', null, 'mybucket');
      expect(r.url.host, 's3.us-east-1.amazonaws.com');
      expect(r.url.path, '/mybucket');
      // The AWS SDK uses path style against an IP endpoint even when rclone
      // selects virtual host for the provider.
      r = await open('AWS', 'http://127.0.0.1:9000', 'mybucket');
      expect(r.url.host, '127.0.0.1');
      expect(r.url.port, 9000);
      expect(r.url.path, '/mybucket');
      // A hostname endpoint stays virtual host; an unusable bucket does not.
      r = await open('AWS', 'http://localhost:9000/base', 'mybucket');
      expect(r.url.host, 'mybucket.localhost');
      expect(r.url.path, '/base');
      r = await open('AWS', 'http://localhost:9000/base/', 'mybucket');
      expect(r.url.path, '/base/');
      r = await open('AWS', 'http://localhost:9000/base', 'a.b');
      expect(r.url.host, 'localhost');
      expect(r.url.path, '/base/a.b');
      r = await open('AWS', 'http://localhost:9000/base', 'ab');
      expect(r.url.host, 'localhost');
      expect(r.url.path, '/base/ab');
    });

    test('list_url_encode provider quirks and explicit override', () async {
      Future<Uri> query(String provider, Map<String, dynamic> extra) async {
        final cap = _CaptureClient();
        final pager = await S3Pager.forRemote(
          _Cfg(_minimalConfig(provider: provider, extra: extra)),
          _remote,
          httpClient: cap,
        );
        expect(pager, isNotNull);
        await pager!.fetchPage(bucket: 'mybucket', prefix: '');
        pager.dispose();
        return cap.requests.single.url;
      }

      expect(
        (await query('Other', {})).queryParameters.containsKey('encoding-type'),
        isFalse,
      );
      expect((await query('HCP', {})).queryParameters['encoding-type'], 'url');
      expect(
        (await query(
          'DigitalOcean',
          {},
        )).queryParameters.containsKey('encoding-type'),
        isFalse,
      );
      expect(
        (await query('DigitalOcean', {
          'list_url_encode': 'true',
        })).queryParameters['encoding-type'],
        'url',
      );
      expect(
        (await query('HCP', {
          'list_url_encode': 'false',
        })).queryParameters.containsKey('encoding-type'),
        isFalse,
      );
    });

    test('request timeout is an S3PagingException, not a hang', () async {
      final pager = await S3Pager.forRemote(
        _Cfg(_minimalConfig()),
        _remote,
        httpClient: _TimeoutClient(),
      );
      addTearDown(pager!.dispose);
      await expectLater(
        pager.fetchPage(bucket: 'mybucket', prefix: ''),
        throwsA(
          isA<S3PagingException>().having(
            (e) => e.message,
            'message',
            contains('timed out'),
          ),
        ),
      );
    });
  });

  test('the config Airclone 1.4.2 wrote is accepted', () async {
    final parsed = parseIni(
      File('test/fixtures/s3_142_config.conf').readAsStringSync(),
    );
    final cfg = parsed['s3']!;
    expect(cfg['version_at'], 'off');
    expect(cfg['force_path_style'], 'true');
    await _expectPager(
      cfg,
      pathStyle: true,
      listVersion: 1,
      listUrlEncode: false,
      endpoint: 'http://127.0.0.1:18765',
    );
  });
}

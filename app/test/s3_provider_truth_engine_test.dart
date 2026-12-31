/// Every S3 provider through the app's config shape and the real engine,
/// checked against rclone's own --dump headers truth. Opt-in: set
/// AIRCLONE_RCLONE to an rclone executable. No real cloud: requests are only
/// dumped and stopped by a dead local proxy.
library;

import 'dart:convert';
import 'dart:io';

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/s3_pager.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_test/flutter_test.dart';

const _source = 'test-access-key';
const _secret = 'test-secret-key';

class _Dump {
  _Dump({
    required this.host,
    required this.path,
    required this.query,
    required this.region,
  });
  final String host;
  final String path;
  final Map<String, String> query;
  final String region;
}

_Dump _parseDump(String text) {
  final req = RegExp(
    r'DEBUG : GET (\S+) HTTP/1\.1\r?\nHost: ([^\r\n]+)',
  ).firstMatch(text);
  expect(req, isNotNull, reason: text.split('\n').take(40).join('\n'));
  final target = req!.group(1)!;
  final host = req.group(2)!.trim();
  final uri = Uri.parse('http://placeholder$target');
  final auth = RegExp(
    r'Authorization: AWS4-HMAC-SHA256 Credential=[^/]+/\d{8}/([^/]+)/s3/aws4_request',
  ).firstMatch(text);
  expect(auth, isNotNull, reason: 'rclone dump carried the signing region');
  return _Dump(
    host: host,
    path: uri.path,
    query: uri.queryParameters,
    region: auth!.group(1)!,
  );
}

Future<List<Map<String, dynamic>>> _providers(String exe) async {
  final out = await Process.run(exe, ['config', 'providers']);
  expect(out.exitCode, 0, reason: '${out.stderr}');
  final list = jsonDecode(out.stdout as String) as List<dynamic>;
  return list
      .whereType<Map<String, dynamic>>()
      .where((p) => p['Name'] == 's3')
      .toList();
}

Future<Map<String, dynamic>> _create(
  RcloneClient client,
  String name,
  String provider,
  Map<String, dynamic> options,
) async {
  final params = <String, dynamic>{};
  for (final e in options.entries) {
    final o = e.value as Map<String, dynamic>;
    final d = '${o['DefaultStr'] ?? ''}';
    if (d.isNotEmpty) params[e.key] = d;
  }
  params['provider'] = provider;
  params['access_key_id'] = _source;
  params['secret_access_key'] = _secret;
  final res = await client.rpc('config/create', {
    'name': name,
    'type': 's3',
    'parameters': params,
    'opt': {'nonInteractive': true, 'obscure': true},
  });
  expect('${res['Error'] ?? ''}', isEmpty, reason: '$name $provider: $res');
  expect(res['State'], anyOf(isNull, ''), reason: '$name $provider: $res');
  return params;
}

Future<_Dump> _rcloneDump(String exe, String configPath, String remote) async {
  final env =
      <String, String>{
          ...Platform.environment,
          'HOME': File(configPath).parent.path,
          'RCLONE_CONFIG': configPath,
          'HTTP_PROXY': 'http://127.0.0.1:9',
          'HTTPS_PROXY': 'http://127.0.0.1:9',
          'ALL_PROXY': 'http://127.0.0.1:9',
          'NO_PROXY': '',
          'no_proxy': '',
        }
        ..remove('RCLONE_CONFIG_PASS')
        ..remove('RCLONE_CONFIG_DIR');
  final p = await Process.run(exe, [
    'lsjson',
    '$remote:mybucket',
    '--dump',
    'headers,auth',
    '--retries',
    '1',
    '--low-level-retries',
    '1',
    '--contimeout',
    '1s',
  ], environment: env).timeout(const Duration(seconds: 20));
  final text = '${p.stdout}\n${p.stderr}';
  return _parseDump(text);
}

void main() {
  final exe = Platform.environment['AIRCLONE_RCLONE'] ?? '';
  group(
    'S3 provider truth (real engine)',
    skip: exe.isEmpty ? 'AIRCLONE_RCLONE' : false,
    () {
      test(
        'every provider: guided and advanced configs match rclone dump headers',
        () async {
          final providers = await _providers(exe);
          expect(providers, isNotEmpty);
          final s3 = providers.single;
          final providerOption = (s3['Options'] as List<dynamic>)
              .cast<Map<String, dynamic>>()
              .firstWhere((o) => o['Name'] == 'provider');
          final forms = [
            for (final e in providerOption['Examples'] as List<dynamic>)
              (e as Map<String, dynamic>)['Value'] as String,
          ];
          expect(forms, isNotEmpty);
          final options = {
            for (final o
                in (s3['Options'] as List<dynamic>)
                    .cast<Map<String, dynamic>>())
              o['Name'] as String: o,
          };

          final dir = Directory.systemTemp.createTempSync('airclone-s3truth-');
          final config = '${dir.path}/rclone.conf';
          File(config).writeAsStringSync('');
          final client = HttpRcloneClient(
            instanceTag: 's3truth',
            rclonePath: exe,
            configPath: config,
          );
          addTearDown(() async {
            await client.quit();
            try {
              dir.deleteSync(recursive: true);
            } catch (_) {}
          });
          await client.start();

          var i = 0;
          for (final provider in forms) {
            // Guided: only the required fields are filled (the form sends its
            // non-empty defaults too, exactly as _beginSetup/_parameters do).
            final guidedName = 'g${i}_$provider';
            await _create(client, guidedName, provider, options);
            // Advanced opened: same filled required fields, all defaults sent.
            final advancedName = 'a${i}_$provider';
            await _create(client, advancedName, provider, options);

            for (final name in [guidedName, advancedName]) {
              final remote = Remote(name: name, type: 's3', fs: '$name:');
              final pager = await S3Pager.forRemote(client, remote);
              expect(pager, isNotNull, reason: '$provider $name got no pager');
              final truth = await _rcloneDump(exe, config, name);
              final expectedPathStyle = pager!.bucketPathStyle;
              final expectedHost = expectedPathStyle
                  ? pager.endpoint.host
                  : 'mybucket.${pager.endpoint.host}';
              final expectedPort =
                  pager.endpoint.hasPort &&
                      pager.endpoint.port !=
                          (pager.endpoint.scheme == 'https' ? 443 : 80)
                  ? ':${pager.endpoint.port}'
                  : '';
              expect(
                truth.host,
                '$expectedHost$expectedPort',
                reason: '$provider $name host style',
              );
              expect(
                truth.path,
                expectedPathStyle
                    ? '/mybucket'
                    : (pager.endpoint.path.isEmpty ? '/' : pager.endpoint.path),
                reason: '$provider $name request path',
              );
              expect(
                truth.region,
                pager.region,
                reason: '$provider $name region',
              );
              expect(
                truth.query['list-type'],
                pager.listVersion == 2 ? '2' : null,
                reason: '$provider $name list version',
              );
              expect(
                truth.query.containsKey('encoding-type'),
                pager.listUrlEncode,
                reason: '$provider $name list_url_encode',
              );
              expect(pager.endpoint.scheme, 'https');
              pager.dispose();
            }
            i++;
          }
        },
        timeout: const Timeout(Duration(minutes: 5)),
      );

      test(
        'the config Airclone 1.4.2 wrote matches rclone dump headers',
        () async {
          final dir = Directory.systemTemp.createTempSync('airclone-s3old-');
          final config = '${dir.path}/rclone.conf';
          File(config).writeAsStringSync(
            File('test/fixtures/s3_142_config.conf').readAsStringSync(),
          );
          final client = HttpRcloneClient(
            instanceTag: 's3old',
            rclonePath: exe,
            configPath: config,
          );
          addTearDown(() async {
            await client.quit();
            try {
              dir.deleteSync(recursive: true);
            } catch (_) {}
          });
          await client.start();
          final remote = const Remote(name: 's3', type: 's3', fs: 's3:');
          final pager = await S3Pager.forRemote(client, remote);
          expect(pager, isNotNull);
          final truth = await _rcloneDump(exe, config, 's3');
          expect(pager!.endpoint.toString(), 'http://127.0.0.1:18765');
          expect(truth.host, '127.0.0.1:18765');
          expect(truth.path, '/mybucket');
          expect(truth.region, pager.region);
          expect(truth.query['list-type'], isNull);
          expect(truth.query.containsKey('encoding-type'), isFalse);
          expect(pager.listVersion, 1);
          expect(pager.listUrlEncode, isFalse);
          pager.dispose();
        },
      );
    },
  );
}

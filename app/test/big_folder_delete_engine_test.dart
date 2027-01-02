/// Deleting a folder in a big S3 folder: the post-delete check asks S3 for one
/// key under the deleted folder instead of statting it (which lists the parent)
/// whenever the direct S3 client can speak for the remote; otherwise, and on
/// any doubt, it keeps the old stat. Opt-in: set AIRCLONE_RCLONE.
library;

import 'dart:io';

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/engine_flags.dart';
import 'package:airclone/src/state/file_ops.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_s3.dart';

const _s3 = Remote(name: 'fx', type: 's3', fs: 'fx:');

class _RealHttpOverrides extends HttpOverrides {}

class _Engine extends EngineController {
  _Engine(this._client);
  final RcloneClient _client;
  @override
  EngineUi build() => EngineUi(phase: EnginePhase.ready, client: _client);
  @override
  Future<void> bootstrap() async {}
  void stop() => state = const EngineUi(phase: EnginePhase.starting);
}

class _Flags extends EngineFlags {
  @override
  String build() => '';
}

RcloneFile _folder(String name) =>
    RcloneFile(name: name, path: name, size: -1, isDir: true);

void _seed(FakeS3 fake, {int keys = 3000}) {
  for (var i = 0; i < keys; i++) {
    fake.put('b', 'big/f${i.toString().padLeft(5, '0')}', [1]);
  }
}

List<Uri> _parentPages(List<Uri> queries) => [
  for (final q in queries)
    if (q.queryParameters['prefix'] == 'big/' &&
        q.queryParameters['max-keys'] == '1000')
      q,
];

int _smallChecks(List<Uri> queries, String prefix) => queries
    .where(
      (q) =>
          q.queryParameters['prefix'] == prefix &&
          q.queryParameters['max-keys'] == '1',
    )
    .length;

void main() {
  final exe = Platform.environment['AIRCLONE_RCLONE'] ?? '';
  group(
    'delete folder checks (real engine)',
    skip: exe.isEmpty ? 'AIRCLONE_RCLONE' : false,
    () {
      late FakeS3 fake;
      late Directory temp;
      HttpRcloneClient? raw;
      ProviderContainer? c;
      late FileOps ops;

      Future<void> startClient([String extra = '']) async {
        if (c != null) c!.dispose();
        if (raw != null) await raw!.quit();
        final config = File('${temp.path}/r.conf')
          ..writeAsStringSync('''
[fx]
type = s3
provider = Other
endpoint = ${fake.endpoint}
access_key_id = x
secret_access_key = y
force_path_style = true
list_version = 2
$extra
''');
        raw = HttpRcloneClient(
          instanceTag: 'deletecheck',
          rclonePath: exe,
          configPath: config.path,
        );
        await raw!.start();
        c = ProviderContainer(
          overrides: [
            engineControllerProvider.overrideWith(() => _Engine(raw!)),
            engineFlagsProvider.overrideWith(_Flags.new),
          ],
        );
        ops = c!.read(fileOpsProvider);
      }

      setUp(() async {
        HttpOverrides.global = _RealHttpOverrides();
        SharedPreferences.setMockInitialValues({});
        fake = FakeS3();
        await fake.start();
        temp = Directory.systemTemp.createTempSync('airclone-deletecheck-');
        await startClient();
      });

      tearDown(() async {
        c?.dispose();
        await raw?.quit();
        await fake.close();
        temp.deleteSync(recursive: true);
      });

      test(
        'gone: one max-keys=1 ask for the folder prefix, no parent page',
        () async {
          _seed(fake);
          fake.put('b', 'big/gone/.airclone', [1]);
          fake.queries.clear();
          await ops.deleteEntry(_s3, _folder('gone'), 'b/big');
          expect(fake.object('b', 'big/gone/.airclone'), isNull);
          expect(_smallChecks(fake.queries, 'big/gone/'), 1);
          expect(_parentPages(fake.queries), isEmpty);
          expect(
            fake.queries.where((q) => q.queryParameters['prefix'] == 'big/'),
            isEmpty,
          );
        },
      );

      test(
        'marker left by another tool is cleaned, without listing the parent',
        () async {
          _seed(fake);
          fake.put('b', 'big/marked/', []);
          var skipped = 0;
          fake.intercept = (r, bucket, key) async {
            if (r.method == 'DELETE' &&
                bucket == 'b' &&
                key == 'big/marked/' &&
                skipped == 0) {
              skipped++;
              r.response.statusCode = 204;
              return true;
            }
            return false;
          };
          fake.queries.clear();
          await ops.deleteEntry(_s3, _folder('marked'), 'b/big');
          expect(skipped, 1, reason: 'the marker must survive the purge');
          expect(fake.object('b', 'big/marked/'), isNull);
          expect(_smallChecks(fake.queries, 'big/marked/'), 1);
          expect(
            fake.queries.where((q) => q.queryParameters['prefix'] == 'big/'),
            isEmpty,
          );
        },
      );

      test(
        'fallback: a pager error or an ineligible remote keeps the old stat',
        () async {
          _seed(fake);
          fake.put('b', 'big/err/.airclone', [1]);
          var cheapTries = 0;
          fake.intercept = (r, bucket, key) async {
            final q = r.uri.queryParameters;
            if (q['max-keys'] == '1' && q['prefix'] == 'big/err/') {
              cheapTries++;
              r.response
                ..statusCode = 403
                ..headers.contentType = ContentType('application', 'xml')
                ..write('<Error><Code>AccessDenied</Code></Error>');
              return true;
            }
            return false;
          };
          fake.queries.clear();
          await ops.deleteEntry(_s3, _folder('err'), 'b/big');
          expect(fake.object('b', 'big/err/.airclone'), isNull);
          expect(
            cheapTries,
            greaterThan(0),
            reason: 'the cheap ask was tried before falling back',
          );
          expect(
            _parentPages(fake.queries),
            isNotEmpty,
            reason: 'old stat listed the parent, as before',
          );

          fake.put('b', 'big/old/.airclone', [1]);
          fake.put('b', 'big/aliased/.airclone', [1]);
          await startClient('''
[vx]
type = s3
provider = Other
endpoint = ${fake.endpoint}
access_key_id = x
secret_access_key = y
force_path_style = true
list_version = 2
encoding = Slash,InvalidUtf8,Dot,Colon
[al]
type = alias
remote = fx:b/big
''');
          const vx = Remote(name: 'vx', type: 's3', fs: 'vx:');
          fake.queries.clear();
          await ops.deleteEntry(vx, _folder('old'), 'b/big');
          expect(fake.object('b', 'big/old/.airclone'), isNull);
          expect(_smallChecks(fake.queries, 'big/old/'), 0);
          expect(_parentPages(fake.queries), isNotEmpty);

          const al = Remote(name: 'al', type: 'alias', fs: 'al:');
          fake.queries.clear();
          await ops.deleteEntry(al, _folder('aliased'), '');
          expect(fake.object('b', 'big/aliased/.airclone'), isNull);
          expect(_smallChecks(fake.queries, 'big/aliased/'), 0);
          expect(_parentPages(fake.queries), isNotEmpty);
        },
      );

      test(
        'hidden keys and names with special characters stay small and clean',
        () async {
          _seed(fake);
          fake.put('b', 'big/my folder (1)/.hidden', [1]);
          fake.queries.clear();
          await ops.deleteEntry(_s3, _folder('my folder (1)'), 'b/big');
          expect(fake.object('b', 'big/my folder (1)/.hidden'), isNull);
          expect(_smallChecks(fake.queries, 'big/my folder (1)/'), 1);
          expect(
            fake.queries.where((q) => q.queryParameters['prefix'] == 'big/'),
            isEmpty,
          );
        },
      );
    },
  );
}

/// Same-place safety for two S3 remotes of different names over one server and
/// bucket, with a 50,000-key folder partly loaded. Opt-in: set AIRCLONE_RCLONE.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/big_folder_paging.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/engine_flags.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/state/transfer_service.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_s3.dart';

const _one = Remote(name: 'one', type: 's3', fs: 'one:');
const _two = Remote(name: 'two', type: 's3', fs: 'two:');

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

class _Log implements RcloneClient, ObjectUploader {
  _Log(this.inner);
  final RcloneClient inner;
  final calls = <(String, Map<String, dynamic>)>[];

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    calls.add((method, Map<String, dynamic>.from(params ?? const {})));
    return params == null ? inner.rpc(method) : inner.rpc(method, params);
  }

  @override
  ObjectRef objectRef(String fs, String remote) => inner.objectRef(fs, remote);

  @override
  Future<void> putObject(
    String fs,
    String remote,
    Stream<List<int>> bytes, {
    int? length,
  }) => (inner as ObjectUploader).putObject(fs, remote, bytes, length: length);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

String? _text(FakeS3 fake, String bucket, String key) {
  final o = fake.object(bucket, key);
  return o == null ? null : utf8.decode(o.bytes, allowMalformed: true);
}

List<String> _marks(FakeS3 fake) => [
  for (final MapEntry(key: bucket, value: objects) in fake.buckets.entries)
    for (final key in objects.keys)
      if (key.contains('airclone-check-')) '$bucket/$key',
];

void main() {
  final exe = Platform.environment['AIRCLONE_RCLONE'] ?? '';
  group(
    'same place with two names (real engine)',
    skip: exe.isEmpty ? 'AIRCLONE_RCLONE' : false,
    () {
      late FakeS3 fake;
      late Directory temp;
      late HttpRcloneClient raw;
      late _Log client;
      late ProviderContainer c;

      setUp(() async {
        HttpOverrides.global = _RealHttpOverrides();
        SharedPreferences.setMockInitialValues({});
        bigFolderFallthrough = const Duration(milliseconds: 30);
        fake = FakeS3();
        await fake.start();
        for (var i = 0; i < 50000; i++) {
          fake.put('b', 'big/f${i.toString().padLeft(5, '0')}', [1]);
        }
        fake.put('b', 'big/x', utf8.encode('mine'));
        fake.put('b', 'big/sub/inside.txt', utf8.encode('folder'));
        fake.put('c', 'big/x', utf8.encode('other'));
        fake.put('c', 'big/sub/inside.txt', utf8.encode('other-folder'));
        temp = Directory.systemTemp.createTempSync('airclone-sameplace-');
        final config = File('${temp.path}/r.conf')
          ..writeAsStringSync('''
[one]
type = s3
provider = Other
endpoint = ${fake.endpoint}
access_key_id = x
secret_access_key = y
force_path_style = true
list_version = 2

[two]
type = s3
provider = Other
endpoint = ${fake.endpoint}
access_key_id = x
secret_access_key = y
force_path_style = true
list_version = 2
''');
        raw = HttpRcloneClient(
          instanceTag: 'sameplace',
          rclonePath: exe,
          configPath: config.path,
        );
        await raw.start();
        client = _Log(raw);
        c = ProviderContainer(
          overrides: [
            engineControllerProvider.overrideWith(() => _Engine(client)),
            engineFlagsProvider.overrideWith(_Flags.new),
          ],
        );
      });

      tearDown(() async {
        c.dispose();
        await raw.quit();
        await fake.close();
        temp.deleteSync(recursive: true);
        bigFolderFallthrough = const Duration(seconds: 8);
      });

      Future<void> openPartial(Remote remote, bool second) async {
        final ctrl = c.read(
          (second ? browserBProvider : browserAProvider).notifier,
        );
        unawaited(ctrl.open(remote, path: 'b/big'));
        final sw = Stopwatch()..start();
        while (sw.elapsed < const Duration(seconds: 20)) {
          final s = c.read(second ? browserBProvider : browserAProvider);
          if (s.entries.length == 5000 && s.bigFolder?.incomplete == true) {
            return;
          }
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        fail('partial folder did not load');
      }

      Future<Job> transfer({
        required String srcPath,
        required String dstPath,
        required JobType type,
        required bool replaces,
        required bool sourcePartial,
        required bool destinationPartial,
        Remote src = _one,
        Remote dst = _two,
      }) async {
        final id = await c
            .read(transferServiceProvider)
            .transfer(
              srcRemote: src,
              srcPath: srcPath,
              dstRemote: dst,
              dstPath: dstPath,
              type: type,
              replaces: replaces,
              sourcePartial: sourcePartial,
              destinationPartial: destinationPartial,
            );
        final sw = Stopwatch()..start();
        while (sw.elapsed < const Duration(seconds: 20)) {
          final jobs = c.read(jobsControllerProvider);
          final job = jobs.where((j) => j.id == id).firstOrNull;
          if (job != null && job.isFinished) return job;
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        fail('transfer job did not finish');
      }

      void resetCounts() {
        fake.queries.clear();
        fake.requests.clear();
        client.calls.clear();
      }

      void expectNoFullListAndNoMarks(String what) {
        expect(_marks(fake), isEmpty, reason: '$what left a mark object');
        final markRequests = fake.requests
            .where((r) => r.$2.contains('airclone-check-'))
            .toList();
        expect(
          markRequests.any((r) => r.$1 == 'PUT'),
          isTrue,
          reason: '$what made no mark object',
        );
        expect(
          markRequests.any((r) => r.$1 == 'DELETE'),
          isTrue,
          reason: '$what did not remove its mark object',
        );
        for (final q in fake.queries) {
          final prefix = q.queryParameters['prefix'] ?? '';
          // No list of the huge folder (or bucket root) may happen. Small
          // item folders (big/sub) and max-keys=1 checks are fine.
          expect(
            prefix,
            isNot(anyOf('', 'big', 'big/')),
            reason: '$what listed $prefix: ${fake.queries}',
          );
        }
        // ignore: avoid_print
        print(
          'same-place $what: ListObjects=${fake.queries.length} '
          'prefixes=${fake.queries.map((q) => q.queryParameters["prefix"]).toSet().toList()} '
          'markPut=${markRequests.where((r) => r.$1 == 'PUT').length} '
          'markDelete=${markRequests.where((r) => r.$1 == 'DELETE').length}',
        );
      }

      void expectZeroMarks(String what) {
        final markRequests = fake.requests
            .where((r) => r.$2.contains('airclone-check-'))
            .toList();
        final markCalls = client.calls
            .where(
              (c) => c.$2.values.any(
                (v) => v.toString().contains('airclone-check-'),
              ),
            )
            .toList();
        expect(
          markRequests,
          isEmpty,
          reason: '$what mark requests=$markRequests',
        );
        expect(markCalls, isEmpty, reason: '$what mark calls=$markCalls');
        expect(_marks(fake), isEmpty, reason: '$what left a mark object');
        // ignore: avoid_print
        print(
          'same-place $what: marks=0 ListObjects=${fake.queries.length} '
          'prefixes=${fake.queries.map((q) => q.queryParameters["prefix"]).toSet().toList()}',
        );
      }

      test(
        'new files from a disk and from another S3 remote enter a huge folder without marks',
        () async {
          await openPartial(_two, true);
          Directory('${temp.path}/upload/big').createSync(recursive: true);
          File(
            '${temp.path}/upload/big/new-disk.txt',
          ).writeAsStringSync('new-disk');
          fake.put('c', 'big/new-s3.txt', utf8.encode('new-s3'));
          var markAttempts = 0;
          fake.intercept = (r, bucket, key) async {
            if (r.uri.toString().contains('airclone-check-')) {
              markAttempts++;
              r.response.statusCode = HttpStatus.forbidden;
              r.response.headers.contentType = ContentType(
                'application',
                'xml',
              );
              r.response.write(
                '<?xml version="1.0" encoding="UTF-8"?>'
                '<Error><Code>AccessDenied</Code><Message>mark not writable'
                '</Message></Error>',
              );
              return true;
            }
            return false;
          };
          final local = Remote(
            name: 'local',
            type: 'local',
            fs: '${temp.path}/upload/',
            isLocal: true,
          );
          resetCounts();
          final disk = await transfer(
            src: local,
            srcPath: 'big/new-disk.txt',
            dstPath: 'b/big/new-disk.txt',
            type: JobType.copy,
            replaces: false,
            sourcePartial: false,
            destinationPartial: true,
          );
          expect(disk.status, JobStatus.success, reason: disk.error);
          expect(_text(fake, 'b', 'big/new-disk.txt'), 'new-disk');
          expectZeroMarks('new disk file');
          expect(markAttempts, 0);

          resetCounts();
          final s3 = await transfer(
            src: _one,
            srcPath: 'c/big/new-s3.txt',
            dstPath: 'b/big/new-s3.txt',
            type: JobType.copy,
            replaces: false,
            sourcePartial: false,
            destinationPartial: true,
          );
          expect(s3.status, JobStatus.success, reason: s3.error);
          expect(_text(fake, 'b', 'big/new-s3.txt'), 'new-s3');
          expectZeroMarks('new S3 file');
          expect(markAttempts, 0);
        },
      );

      test(
        'uploading folder photos and a file into huge big leaves no marks',
        () async {
          await openPartial(_two, true);
          Directory('${temp.path}/upload/photos').createSync(recursive: true);
          File(
            '${temp.path}/upload/photos/inside.txt',
          ).writeAsStringSync('inside');
          File(
            '${temp.path}/upload/photos/photo.jpg',
          ).writeAsStringSync('photo');
          final local = Remote(
            name: 'local',
            type: 'local',
            fs: '${temp.path}/upload/',
            isLocal: true,
          );
          resetCounts();
          final folder = await transfer(
            src: local,
            srcPath: 'photos',
            dstPath: 'b/big/photos',
            type: JobType.copy,
            replaces: false,
            sourcePartial: false,
            destinationPartial: true,
          );
          expect(folder.status, JobStatus.success, reason: folder.error);
          expect(_text(fake, 'b', 'big/photos/inside.txt'), 'inside');
          expectZeroMarks('folder photos');

          resetCounts();
          final file = await transfer(
            src: local,
            srcPath: 'photos/photo.jpg',
            dstPath: 'b/big/photo.jpg',
            type: JobType.copy,
            replaces: false,
            sourcePartial: false,
            destinationPartial: true,
          );
          expect(file.status, JobStatus.success, reason: file.error);
          expect(_text(fake, 'b', 'big/photo.jpg'), 'photo');
          expectZeroMarks('file into big');
        },
      );

      test(
        '100 files with Replace into huge big of the same name use at most one mark pair',
        () async {
          await openPartial(_two, true);
          final upload = Directory('${temp.path}/upload/big')
            ..createSync(recursive: true);
          for (var i = 0; i < 100; i++) {
            final name = 'replace-${i.toString().padLeft(3, '0')}.txt';
            File('${upload.path}/$name').writeAsStringSync('new-$i');
            fake.put('b', 'big/$name', utf8.encode('old-$i'));
          }
          final local = Remote(
            name: 'local',
            type: 'local',
            fs: '${temp.path}/upload/',
            isLocal: true,
          );
          resetCounts();
          for (var i = 0; i < 100; i++) {
            final name = 'replace-${i.toString().padLeft(3, '0')}.txt';
            final job = await transfer(
              src: local,
              srcPath: 'big/$name',
              dstPath: 'b/big/$name',
              type: JobType.copy,
              replaces: true,
              sourcePartial: false,
              destinationPartial: true,
            );
            expect(job.status, JobStatus.success, reason: job.error);
            expect(_text(fake, 'b', 'big/$name'), 'new-$i');
          }
          final markRequests = fake.requests
              .where((r) => r.$2.contains('airclone-check-'))
              .toList();
          final puts = markRequests.where((r) => r.$1 == 'PUT').length;
          final deletes = markRequests.where((r) => r.$1 == 'DELETE').length;
          // ignore: avoid_print
          print(
            'same-place 100 files Replace same name: markRequests='
            '${markRequests.length} markPut=$puts markDelete=$deletes '
            'marksLeft=${_marks(fake).length} ListObjects=${fake.queries.length}',
          );
          expect(puts, lessThanOrEqualTo(1), reason: 'mark PUTs $markRequests');
          expect(
            deletes,
            lessThanOrEqualTo(1),
            reason: 'mark DELETEs $markRequests',
          );
          expect(_marks(fake), isEmpty);
        },
        timeout: const Timeout(Duration(minutes: 3)),
      );

      test(
        'a) move file onto itself replace with destination partial',
        () async {
          await openPartial(_two, true);
          resetCounts();
          final job = await transfer(
            srcPath: 'b/big/x',
            dstPath: 'b/big/x',
            type: JobType.move,
            replaces: true,
            sourcePartial: false,
            destinationPartial: true,
          );
          expect(job.status, JobStatus.failed);
          expect(job.error, contains('the same file under two names'));
          expect(job.error, contains('Nothing was changed'));
          expect(_text(fake, 'b', 'big/x'), 'mine');
          expectNoFullListAndNoMarks('a');
        },
      );

      test(
        'b) move folder onto itself replace with destination partial',
        () async {
          await openPartial(_two, true);
          resetCounts();
          final job = await transfer(
            srcPath: 'b/big/sub',
            dstPath: 'b/big/sub',
            type: JobType.move,
            replaces: true,
            sourcePartial: false,
            destinationPartial: true,
          );
          expect(job.status, JobStatus.failed);
          expect(job.error, contains('the same folder under two names'));
          expect(job.error, contains('Nothing was changed'));
          expect(_text(fake, 'b', 'big/sub/inside.txt'), 'folder');
          expectNoFullListAndNoMarks('b');
        },
      );

      test('c) copy folder into itself with source partial', () async {
        await openPartial(_one, false);
        resetCounts();
        final job = await transfer(
          srcPath: 'b/big/sub',
          dstPath: 'b/big/sub/inner',
          type: JobType.copy,
          replaces: false,
          sourcePartial: true,
          destinationPartial: false,
        );
        expect(job.status, JobStatus.failed);
        expect(job.error, contains('inside the folder itself'));
        expect(job.error, contains('Nothing was changed'));
        expect(_text(fake, 'b', 'big/sub/inside.txt'), 'folder');
        expect(fake.object('b', 'big/sub/inner/inside.txt'), isNull);
        expectNoFullListAndNoMarks('c');
      });

      test(
        'd) same names in two really different buckets still work',
        () async {
          await openPartial(_two, true);
          resetCounts();
          final job = await transfer(
            srcPath: 'b/big/x',
            dstPath: 'c/big/x',
            type: JobType.move,
            replaces: true,
            sourcePartial: false,
            destinationPartial: true,
          );
          expect(job.status, JobStatus.success, reason: job.error);
          expect(fake.object('b', 'big/x'), isNull);
          expect(_text(fake, 'c', 'big/x'), 'mine');
          expectNoFullListAndNoMarks('d');
        },
      );

      test('e) source partial then destination partial each refuse', () async {
        await openPartial(_one, false);
        resetCounts();
        final srcJob = await transfer(
          srcPath: 'b/big/x',
          dstPath: 'b/big/x',
          type: JobType.move,
          replaces: true,
          sourcePartial: true,
          destinationPartial: false,
        );
        expect(srcJob.status, JobStatus.failed);
        expect(srcJob.error, contains('the same file under two names'));
        expect(_text(fake, 'b', 'big/x'), 'mine');
        expectNoFullListAndNoMarks('e-source');

        // The same with the source folder partial, for an item folder.
        resetCounts();
        final srcFolder = await transfer(
          srcPath: 'b/big/sub',
          dstPath: 'b/big/sub',
          type: JobType.move,
          replaces: true,
          sourcePartial: true,
          destinationPartial: false,
        );
        expect(srcFolder.status, JobStatus.failed);
        expect(srcFolder.error, contains('the same folder under two names'));
        expect(_text(fake, 'b', 'big/sub/inside.txt'), 'folder');
        expectNoFullListAndNoMarks('e-source-folder');

        await openPartial(_two, true);
        resetCounts();
        final dstJob = await transfer(
          srcPath: 'b/big/sub',
          dstPath: 'b/big/sub',
          type: JobType.move,
          replaces: true,
          sourcePartial: false,
          destinationPartial: true,
        );
        expect(dstJob.status, JobStatus.failed);
        expect(dstJob.error, contains('the same folder under two names'));
        expect(_text(fake, 'b', 'big/sub/inside.txt'), 'folder');
        expectNoFullListAndNoMarks('e-dest');
      });
    },
  );
}

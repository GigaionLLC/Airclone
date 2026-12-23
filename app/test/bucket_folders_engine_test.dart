/// Folders on S3 with the real engine. Opt-in: set AIRCLONE_RCLONE to an rclone
/// executable. Runs it with a config of its own, in a temp folder.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/bucket_folders.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/file_ops.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/state/transfer_service.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// flutter_test's binding also defines `EnginePhase`; hide it so ours wins.
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

/// The part of S3 that this needs: keys and their contents, and nothing that is
/// a folder. With [readOnly] it refuses every change.
class _S3 {
  final buckets = <String, Map<String, List<int>>>{'photos': {}};
  bool readOnly = false;
  late HttpServer server;

  Map<String, List<int>> get photos => buckets['photos']!;

  Future<void> start() async {
    server = await HttpServer.bind('127.0.0.1', 0);
    server.listen((r) async {
      try {
        await _answer(r);
      } finally {
        await r.response.close();
      }
    });
  }

  static String _x(String s) => const HtmlEscape().convert(s);

  static void _error(HttpResponse out, int status, String code) => out
    ..statusCode = status
    ..write('<Error><Code>$code</Code><Message>$code</Message></Error>');

  Future<void> _answer(HttpRequest r) async {
    final body = await r.fold(<int>[], (all, part) => all..addAll(part));
    final out = r.response
      ..headers.contentType = ContentType('text', 'xml', charset: 'utf-8');
    final way = r.uri.path.split('/').skip(1).map(Uri.decodeComponent).toList();
    final name = way.first;
    final key = way.skip(1).join('/');
    final query = r.uri.queryParameters;
    if (readOnly && r.method != 'GET' && r.method != 'HEAD') {
      return _error(out, 403, 'AccessDenied');
    }
    if (name.isEmpty) {
      return out.write(
        '<ListAllMyBucketsResult><Buckets>${[for (final b in buckets.keys) '<Bucket><Name>$b</Name><CreationDate>2026-01-01T00:00:00Z</CreationDate></Bucket>'].join()}</Buckets></ListAllMyBucketsResult>',
      );
    }
    if (key.isEmpty && r.method == 'PUT') {
      if (name == 'taken') return _error(out, 409, 'BucketAlreadyExists');
      buckets.putIfAbsent(name, () => {});
      return;
    }
    final files = buckets[name];
    if (files == null) return _error(out, 404, 'NoSuchBucket');
    if (key.isEmpty && r.method == 'POST') {
      for (final m in RegExp(
        '<Key>(.*?)</Key>',
      ).allMatches(utf8.decode(body))) {
        files.remove(m[1]);
      }
      return out.write('<DeleteResult></DeleteResult>');
    }
    if (key.isEmpty) {
      final prefix = query['prefix'] ?? '';
      final delimiter = query['delimiter'] ?? '';
      final rows = <String>{};
      for (final k in files.keys.toList()..sort()) {
        if (!k.startsWith(prefix)) continue;
        final cut = delimiter.isEmpty ? -1 : k.indexOf('/', prefix.length);
        rows.add(
          cut >= 0
              ? '<CommonPrefixes><Prefix>${_x(k.substring(0, cut + 1))}</Prefix></CommonPrefixes>'
              : '<Contents><Key>${_x(k)}</Key><Size>${files[k]!.length}</Size><LastModified>2026-01-01T00:00:00Z</LastModified><ETag>"x"</ETag></Contents>',
        );
      }
      return out.write(
        '<ListBucketResult><IsTruncated>false</IsTruncated>${rows.join()}</ListBucketResult>',
      );
    }
    switch (r.method) {
      case 'PUT':
        final from = r.headers.value('x-amz-copy-source');
        if (from != null) {
          final at = Uri.decodeComponent(from).split('/')
            ..removeWhere((p) => p.isEmpty);
          files[key] = buckets[at.first]![at.skip(1).join('/')]!;
          out.write('<CopyObjectResult><ETag>"x"</ETag></CopyObjectResult>');
        } else {
          files[key] =
              '${r.headers.value('content-encoding')}'.contains('aws-chunked')
              ? _unchunked(body)
              : body;
          out.headers.set('ETag', '"x"');
        }
      case 'DELETE':
        files.remove(key);
        out.statusCode = 204;
      default:
        final file = files[key];
        if (file == null) return _error(out, 404, 'NoSuchKey');
        out.headers
          ..set('ETag', '"x"')
          ..set('Last-Modified', 'Thu, 01 Jan 2026 00:00:00 GMT')
          ..contentLength = file.length;
        if (r.method == 'GET') out.add(file);
    }
  }

  static List<int> _unchunked(List<int> body) {
    final out = <int>[];
    for (var i = 0; i < body.length;) {
      final end = body.indexOf(13, i);
      final head = ascii.decode(body.sublist(i, end)).split(';').first;
      final size = int.parse(head, radix: 16);
      if (size == 0) break;
      out.addAll(body.sublist(end + 2, end + 2 + size));
      i = end + 2 + size + 2;
    }
    return out;
  }
}

class _Ready extends EngineController {
  _Ready(this._client);
  final RcloneClient _client;
  @override
  EngineUi build() => EngineUi(phase: EnginePhase.ready, client: _client);
}

Remote _remote(String fs) => Remote(name: fs, type: '', fs: fs);

void main() {
  final exe = Platform.environment['AIRCLONE_RCLONE'] ?? '';
  group('the real engine', skip: exe.isEmpty ? 'AIRCLONE_RCLONE' : false, () {
    late Directory home;
    late String root;
    late _S3 s3;
    late HttpRcloneClient client;
    late ProviderContainer c;
    late FileOps ops;
    late Remote disk;

    setUpAll(() async {
      SharedPreferences.setMockInitialValues({});
      home = Directory.systemTemp.createTempSync('airclone-s3');
      root = home.path.replaceAll(r'\', '/');
      s3 = _S3();
      await s3.start();
      final secret = await Process.run(exe, ['obscure', 'test']);
      String server(int port) =>
          'type = s3\nprovider = Other\naccess_key_id = accesskey\n'
          'secret_access_key = secretkey\nendpoint = http://127.0.0.1:$port\n';
      Directory('$root/served/photos').createSync(recursive: true);
      // Both at once, or the second one could be the first one again.
      final free = [
        for (var i = 0; i < 2; i++) await ServerSocket.bind('127.0.0.1', 0),
      ];
      final [port, davPort] = [for (final s in free) s.port];
      for (final s in free) {
        await s.close();
      }
      final config = File('$root/r.conf')
        ..writeAsStringSync(
          '[plain]\n${server(s3.server.port)}\n'
          '[served]\n${server(port)}\n'
          '[secret]\ntype = crypt\nremote = plain:photos/secret\n'
          'password = ${'${secret.stdout}'.trim()}\n'
          '[both]\ntype = combine\nupstreams = "my s3=plain:photos" '
          'disk=$root/disk\n'
          '[dav]\ntype = webdav\nurl = http://127.0.0.1:$davPort\n',
        );
      Directory('$root/disk/kept').createSync(recursive: true);
      for (final args in [
        [
          ...['s3', '$root/served', '--addr', '127.0.0.1:$port'],
          ...['--auth-key', 'accesskey,secretkey'],
        ],
        [
          ...['webdav', '$root/disk', '--addr', '127.0.0.1:$davPort'],
          '--read-only',
        ],
      ]) {
        final p = await Process.start(exe, [
          'serve',
          ...args,
          ...['--config', '$root/none.conf'],
        ]);
        unawaited(p.stdout.drain<void>());
        unawaited(p.stderr.drain<void>());
        addTearDown(p.kill);
      }
      client = HttpRcloneClient(
        instanceTag: 'foldertest',
        rclonePath: exe,
        configPath: config.path,
        extraArgs: const ['--retries', '1', '--low-level-retries', '1'],
      );
      await client.start();
      addTearDown(client.quit);
      c = ProviderContainer(
        overrides: [
          engineControllerProvider.overrideWith(() => _Ready(client)),
        ],
      );
      addTearDown(c.dispose);
      ops = c.read(fileOpsProvider);
      disk = Remote(name: 'd', type: 'local', fs: '$root/disk/', isLocal: true);
      for (var i = 0; i < 100; i++) {
        try {
          await RcApi(client).operations.list('served:photos', '');
          await RcApi(client).operations.list('dav:', '');
          break;
        } catch (_) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      }
    });
    tearDownAll(() async {
      await s3.server.close(force: true);
      for (var i = 0; i < 20; i++) {
        try {
          home.deleteSync(recursive: true);
          break;
        } catch (_) {
          await Future<void>.delayed(const Duration(milliseconds: 200));
        }
      }
    });
    setUp(() {
      s3
        ..readOnly = false
        ..photos.clear();
    });

    Future<Job> send(
      Remote from,
      String path,
      Remote to,
      String target, {
      bool move = false,
    }) async {
      await c
          .read(transferServiceProvider)
          .transfer(
            srcRemote: from,
            srcPath: path,
            dstRemote: to,
            dstPath: target,
            type: move ? JobType.move : JobType.copy,
          );
      for (var i = 0; i < 200; i++) {
        final job = c.read(jobsControllerProvider).last;
        if (job.isFinished) return job;
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      fail('The job did not end.');
    }

    Future<Set<String>> files(String fs) async => {
      for (final f in await RcApi(
        client,
      ).operations.list(fs, '', opt: const {'recurse': true}))
        f.isDir ? '${f.path}/' : f.path,
    };

    Matcher failsWith(String why) => throwsA(
      isA<RcloneException>().having((e) => e.message, 'why', contains(why)),
    );

    RcloneFile folder(String name) =>
        RcloneFile(name: name, path: name, size: -1, isDir: true);

    for (final fs in ['plain:', 'served:']) {
      test('$fs a folder is made, renamed, moved, copied, deleted', () async {
        final r = _remote(fs);
        final top = '${fs}photos';
        await ops.newFolder(r, 'photos', 'Trips');
        expect(await files(top), {'Trips/', 'Trips/.airclone'});
        if (fs == 'plain:') {
          expect(utf8.decode(s3.photos.values.single), kFolderKeeperText);
          expect(await ops.newFolderNote(r, 'photos'), kFolderKeeperNote);
          expect(await ops.newFolderNote(r, ''), contains('new bucket'));
        }
        expect((await ops.folderSize('$top/Trips')).$1, 0);
        expect(await ops.isRootEmpty('$top/Trips'), isTrue);

        await ops.rename(r, 'photos/Trips', '2026');
        expect(await files(top), {'2026/', '2026/.airclone'});
        var job = await send(r, 'photos/2026', disk, 'from-$fs'.split(':')[0]);
        expect(job.status, JobStatus.success, reason: job.error);
        job = await send(r, 'photos/2026', r, 'photos/in/2026', move: true);
        expect(job.status, JobStatus.success, reason: job.error);
        expect(await files(top), {'in/', 'in/2026/', 'in/2026/.airclone'});
        await ops.deleteEntry(r, folder('in'), 'photos');
        expect(await files(top), isEmpty);

        // Empty folders of a disk, by themselves and inside another one.
        Directory('$root/disk/t/none').createSync(recursive: true);
        File('$root/disk/t/a.txt').writeAsStringSync('a');
        Directory('$root/disk/e').createSync();
        for (final (path, move) in [('t', false), ('e', true)]) {
          job = await send(disk, path, r, 'photos/$path', move: move);
          expect(job.status, JobStatus.success, reason: job.error);
        }
        expect(await files(top), {
          ...{'t/', 't/a.txt', 't/none/', 't/none/.airclone'},
          ...{'e/', 'e/.airclone'},
        });
        expect(Directory('$root/disk/e').existsSync(), isFalse);

        // The last file goes: no other one is written, and the folder that is
        // open lists as empty, not as an error.
        await ops.deleteEntry(
          r,
          const RcloneFile(name: '.airclone', path: '', size: 1, isDir: false),
          'photos/e',
        );
        expect(await RcApi(client).operations.list(fs, 'photos/e'), isEmpty);
        await ops.deleteEntry(r, folder('t'), 'photos');
        expect((await files(top)).where((f) => !f.endsWith('/')), isEmpty);
      });
    }

    test('through a crypt and a combine', () async {
      await ops.newFolder(_remote('secret:'), '', 'New');
      expect(await files('secret:'), {'New/', 'New/.airclone'});
      expect(s3.photos.keys.single, isNot(contains('.airclone')));
      // The size is not that of the content, which is still found to be ours.
      await ops.rename(_remote('secret:'), 'New', 'Newer');
      expect(await files('secret:'), {'Newer/', 'Newer/.airclone'});
      s3.photos.clear();
      final both = _remote('both:');
      await ops.newFolder(both, 'my s3', 'New');
      expect(s3.photos.keys, ['New/.airclone']);
      await ops.newFolder(both, 'disk', 'New');
      expect(Directory('$root/disk/New').listSync(), isEmpty);
    });

    test('markers of other tools do not hold a folder', () async {
      void put() => s3.photos.addAll({
        for (final k in ['m/', 'm/sub/', 'm/sub/a', 'other/']) k: <int>[],
      });
      for (final (fs, parent) in [('plain:', 'photos'), ('both:', 'my s3')]) {
        put();
        await ops.deleteEntry(_remote(fs), folder('m'), parent);
        expect(s3.photos.keys, ['other/'], reason: fs);
      }
      s3.photos.addAll({'m/': [], 'm/none/': [], 'm/a': []});
      await ops.rename(_remote('plain:'), 'photos/m', 'n');
      expect(s3.photos.keys.toSet(), {'other/', 'n/a', 'n/none/.airclone'});
    });

    test('a file of ours that is left behind goes, any other stays', () async {
      final ours = utf8.encode(kFolderKeeperText);
      for (final (text, stays) in [
        (ours, false),
        (List.filled(ours.length, 0x20), true),
      ]) {
        s3.photos
          ..clear()
          ..addAll({'a/.airclone': text, 'b/a/.airclone': utf8.encode('x')});
        final r = _remote('plain:');
        final job = await send(r, 'photos/a', r, 'photos/b/a', move: true);
        expect(job.error, stays ? contains('Not everything') : isNull);
        expect(s3.photos.containsKey('a/.airclone'), stays);
        expect(utf8.decode(s3.photos['b/a/.airclone']!), 'x');
      }
    });

    test('what cannot be made is said', () async {
      await expectLater(
        ops.newFolder(_remote('plain:'), '', 'taken'),
        failsWith('The service made no bucket. The name may belong to'),
      );
      await expectLater(
        ops.newFolder(_remote('served:'), '', 'NO'),
        failsWith('This name is not allowed for a bucket.'),
      );
      s3.readOnly = true;
      await expectLater(
        ops.newFolder(_remote('plain:'), 'photos', 'New'),
        failsWith('You do not have the right to write here.'),
      );
      s3.photos['mark/'] = [];
      await expectLater(
        ops.rename(_remote('plain:'), 'photos/mark', 'new', isDir: true),
        failsWith('"mark" was not renamed'),
      );
      expect(s3.photos.keys, ['mark/']);
      File('$root/disk/name').writeAsStringSync('a');
      await expectLater(
        ops.newFolder(disk, '', 'name'),
        failsWith('There is a file with this name already.'),
      );
      expect(File('$root/disk/name').readAsStringSync(), 'a');
      // The engine calls this one a success.
      await expectLater(
        ops.newFolder(_remote('dav:'), '', 'New'),
        failsWith('not have the right to'),
      );
    });
  });
}

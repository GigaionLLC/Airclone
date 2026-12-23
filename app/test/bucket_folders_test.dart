/// Folders on storage that has none: S3 and the like keep files only, and call
/// making a folder a success.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/bucket_folders.dart';
import 'package:airclone/src/state/delete_service.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/file_ops.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/state/name_conflict.dart';
import 'package:airclone/src/state/remote_nature.dart';
import 'package:airclone/src/state/transfer_service.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// flutter_test's binding also defines `EnginePhase`; hide it so ours wins.
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

/// An engine with a bucket service `s3:`, a drive `gd:`, and remotes that lead
/// to them. What the bucket service has is `s3:bucket/path: contents`; a name
/// that ends in a slash is the marker of another tool, which the engine shows as
/// a folder and otherwise leaves alone.
class _Engine implements RcloneClient, ObjectUploader {
  final files = <String, String>{};
  final folders = <String>{'s3:bk', 's3:other'};
  final config = <String, Map<String, String>>{
    's3': {'type': 's3'},
    'gd': {'type': 'drive'},
    'dav': {'type': 'webdav'},
    'al': {'type': 'alias', 'remote': 's3:bk/top'},
    'cr': {'type': 'crypt', 'remote': 's3:bk/enc'},
    'all': {'type': 'combine', 'upstreams': '"my s3=s3:bk" gd=gd:'},
  };
  final calls = <(String, Map<String, dynamic>)>[];

  /// By method, what it fails with.
  final fails = <String, String>{};

  /// Remotes that call everything a success and change nothing.
  final readOnly = <String>{};
  late HttpServer server;
  int _transfers = 0;

  /// Whether a file and a folder can have the same name.
  bool twins = false;

  List<Map<String, dynamic>> sent(String method) => [
    for (final (m, p) in calls)
      if (m == method) p,
  ];

  /// Where [path] on [fs] really is, and whether markers are to be seen.
  (String, bool) _at(String fs, [String path = '']) {
    final end = remoteEnd(fs);
    final (:name, :options) = Natures.partsOf(fs.substring(0, end));
    final all = {...config[name]!, ...options};
    final way = [
      fs.substring(end),
      path,
    ].join('/').split('/').where((p) => p.isNotEmpty).toList();
    if (all['upstreams'] != null) {
      if (way.isEmpty) return ('all:', false);
      final up = way.first == 'gd' ? 'gd:' : 's3:bk';
      return _at(up, way.skip(1).join('/'));
    }
    if (all['remote'] case final inner?) {
      final (root, marked) = _at(inner);
      return ([root, ...way].join('/'), marked);
    }
    return ('$name:${way.join('/')}', options['directory_markers'] == 'true');
  }

  static bool _isBucket(String at) => at.startsWith('s3:');
  static String _slash(String at) => at.endsWith(':') ? at : '$at/';

  List<Map<String, dynamic>> _list(String at, {bool recurse = false}) {
    final top = _slash(at);
    final out = <String, Map<String, dynamic>>{};
    void add(String path, {String? text}) => out[path] = {
      'Name': path.split('/').last,
      'Path': path,
      'IsDir': text == null,
      'Size': text?.length ?? -1,
    };
    for (final full in [...files.keys, ...folders]) {
      if (!full.startsWith(top) || full == top) continue;
      final parts = full.substring(top.length).split('/');
      for (var i = 1; i < parts.length; i++) {
        add(parts.take(i).join('/'));
      }
      if (parts.last.isNotEmpty) add(parts.join('/'), text: files[full]);
    }
    return [
      for (final e in out.values)
        if (recurse || !'${e['Path']}'.contains('/')) e,
    ];
  }

  Map<String, dynamic>? _stat(String at) {
    if (files[at] case final text?) {
      return {'Name': at, 'Path': at, 'IsDir': false, 'Size': text.length};
    }
    return folders.contains(at) ||
            files.keys.followedBy(folders).any((f) => f.startsWith('$at/'))
        ? {'Name': at, 'Path': at, 'IsDir': true, 'Size': -1}
        : null;
  }

  void _send(Map<String, dynamic> p, {required bool move}) {
    final (from, _) = _at(p['srcFs'] as String);
    final (to, _) = _at(p['dstFs'] as String);
    final keeps = (p['_config'] as Map?)?['IgnoreExisting'] == true;
    _transfers = 0;
    for (final full in [...files.keys]) {
      if (!full.startsWith('$from/') || full.endsWith('/')) continue;
      final target = '$to${full.substring(from.length)}';
      if (keeps && files.containsKey(target)) continue;
      files[target] = files[full]!;
      _transfers++;
      if (move) files.remove(full);
    }
    for (final full in [...folders]) {
      if (full != from && !full.startsWith('$from/')) continue;
      if (!_isBucket(to) && p['createEmptySrcDirs'] == true) {
        folders.add('$to${full.substring(from.length)}');
      }
      if (move && p['deleteEmptySrcDirs'] == true && full != from) {
        folders.remove(full);
      }
    }
  }

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    final p = params ?? const <String, dynamic>{};
    calls.add((method, p));
    if (fails[method] case final why?) throw RcloneException(method, why);
    final fs = p['fs'] as String? ?? '';
    final (at, marked) = fs.isEmpty
        ? ('', false)
        : _at(fs, p['remote'] as String? ?? '');
    switch (method) {
      case 'config/get':
        return config[p['name']]!;
      case 'config/listremotes':
        return {'remotes': config.keys.toList()};
      case 'operations/fsinfo':
        final bucket = _isBucket(at);
        return {
          'Name': fs,
          'Features': {
            'BucketBased': bucket,
            'CanHaveEmptyDirectories': !bucket && at != 'all:' || marked,
            'CaseInsensitive': false,
            'Move': !bucket,
          },
        };
      case 'operations/list':
        final opt = p['opt'] as Map? ?? const {};
        final below = p['remote'] as String;
        final list = [
          for (final e in _list(at, recurse: opt['recurse'] == true))
            if (opt['dirsOnly'] != true || e['IsDir'] == true)
              {...e, 'Path': below.isEmpty ? e['Path'] : '$below/${e['Path']}'},
        ];
        return {'list': list};
      case 'operations/stat':
        final item = _stat(at);
        if ((p['opt'] as Map?)?['dirsOnly'] == true &&
            item?['IsDir'] == false) {
          return {
            'item': twins ? {...item!, 'IsDir': true} : null,
          };
        }
        return {'item': item};
      case 'operations/mkdir':
        if (readOnly.contains(fs)) return {};
        if (files.containsKey(at) && !twins) return {};
        if (marked) files['$at/'] = '';
        // A bucket itself is made, a folder in it is not.
        if (!_isBucket(at) || !at.contains('/')) folders.add(at);
      case 'operations/rmdir':
        if (marked) files.remove('$at/');
        if (!_isBucket(at)) {
          if (_list(at).isNotEmpty) {
            throw RcloneException(method, 'directory not empty');
          }
          folders.remove(at);
        }
      case 'operations/purge':
        files.removeWhere((f, _) => f.startsWith('$at/') && !f.endsWith('/'));
        folders.removeWhere((f) => f == at || f.startsWith('$at/'));
      case 'operations/deletefile':
        if (files.remove(at) == null) {
          throw RcloneException(method, 'object not found');
        }
      case 'sync/copy':
        _send(p, move: false);
      case 'sync/move':
        _send(p, move: true);
      case 'core/stats':
        return {'transfers': _transfers};
      case 'job/status':
        return {'finished': true, 'success': true, 'error': ''};
    }
    return p['_async'] == true ? {'jobid': calls.length} : {};
  }

  @override
  Future<void> putObject(
    String fs,
    String remote,
    Stream<List<int>> bytes, {
    int? length,
  }) async {
    calls.add(('put', {'fs': fs, 'remote': remote}));
    if (fails['put'] case final why?) throw RcloneException('put', why);
    final text = await utf8.decodeStream(bytes);
    if (!readOnly.contains(fs)) files[_at(fs, remote).$1] = text;
  }

  @override
  ObjectRef objectRef(String fs, String remote) => ObjectRef(
    'http://127.0.0.1:${server.port}/${Uri.encodeComponent(_at(fs, remote).$1)}',
    const {},
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Ready extends EngineController {
  _Ready(this._client);
  final RcloneClient _client;
  @override
  EngineUi build() => EngineUi(phase: EnginePhase.ready, client: _client);
}

Remote _remote(String fs) =>
    Remote(name: fs.split(':').first, type: '', fs: fs);
final _s3 = _remote('s3:');
final _gd = _remote('gd:');

void main() {
  late _Engine engine;
  late ProviderContainer c;
  late FileOps ops;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    engine = _Engine()..server = await HttpServer.bind('127.0.0.1', 0);
    engine.server.listen((r) {
      final text = engine.files[Uri.decodeComponent(r.uri.path.substring(1))];
      r.response
        ..statusCode = text == null ? 404 : 200
        ..write(text ?? '')
        ..close();
    });
    c = ProviderContainer(
      overrides: [engineControllerProvider.overrideWith(() => _Ready(engine))],
    );
    ops = c.read(fileOpsProvider);
  });
  tearDown(() async {
    c.dispose();
    await engine.server.close(force: true);
  });

  Future<Job> send(
    Remote from,
    String path,
    Remote to,
    String target, {
    bool move = false,
    bool replaces = false,
  }) async {
    await c
        .read(transferServiceProvider)
        .transfer(
          srcRemote: from,
          srcPath: path,
          dstRemote: to,
          dstPath: target,
          type: move ? JobType.move : JobType.copy,
          replaces: replaces,
        );
    for (var i = 0; i < 100; i++) {
      final job = c.read(jobsControllerProvider).last;
      if (job.isFinished) return job;
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    fail('The job did not end.');
  }

  Matcher failsWith(String why) => throwsA(
    isA<RcloneException>().having((e) => e.message, 'message', contains(why)),
  );

  group('a new folder', () {
    test('on a bucket gets a small file, and no marker', () async {
      await ops.newFolder(_s3, 'bk', 'Trips');
      expect(engine.files, {'s3:bk/Trips/.airclone': kFolderKeeperText});
      final text = jsonDecode(kFolderKeeperText) as Map;
      expect(text['airclone'], 1);
      expect(text['note'], endsWith('You can delete this file.'));
      expect(engine.sent('operations/mkdir'), isEmpty);
    });

    test('is made the same way through other remotes', () async {
      for (final (fs, folder, at) in [
        ('al:', '', 's3:bk/top/New/.airclone'),
        ('cr:', 'in', 's3:bk/enc/in/New/.airclone'),
        ('all:', 'my s3', 's3:bk/New/.airclone'),
        ('s3:bk', '', 's3:bk/New/.airclone'),
      ]) {
        engine.files.clear();
        await ops.newFolder(_remote(fs), folder, 'New');
        expect(engine.files, {at: kFolderKeeperText}, reason: fs);
        expect(
          await ops.newFolderNote(_remote(fs), folder),
          kFolderKeeperNote,
          reason: fs,
        );
      }
    });

    test('is a plain one where there are folders', () async {
      for (final (r, folder) in [(_gd, ''), (_remote('all:'), 'gd')]) {
        await ops.newFolder(r, folder, 'New');
        expect(engine.folders, contains('gd:New'));
        expect(await ops.newFolderNote(r, folder), isNull);
        engine.folders.remove('gd:New');
      }
      expect(engine.files, isEmpty);
    });

    test('is no success where a file has the name', () async {
      // This server calls it one, as rclone does for WebDAV.
      engine.files['dav:notes'] = 'text';
      await expectLater(
        ops.newFolder(_remote('dav:'), '', 'notes'),
        failsWith('There is a file with this name already.'),
      );
      // Another says something about paths.
      engine.fails['operations/mkdir'] =
          r'mkdir \\?\C:\notes: The system cannot find the path specified.';
      await expectLater(
        ops.newFolder(_remote('dav:'), '', 'notes'),
        failsWith('There is a file with this name already.'),
      );
      expect(engine.files, {'dav:notes': 'text'});
    });

    test('is one where a file and a folder can share a name', () async {
      engine.files['gd:notes'] = 'text';
      engine.twins = true;
      await ops.newFolder(_gd, '', 'notes');
      expect(engine.folders, contains('gd:notes'));
    });

    test('is right after its remote was replaced by another', () async {
      engine.config['new'] = {'type': 'alias', 'remote': 'gd:x'};
      final r = _remote('new:');
      await ops.newFolder(r, '', 'one');
      expect(await ops.newFolderNote(r, ''), isNull);
      engine.config['new'] = {'type': 'alias', 'remote': 's3:bk'};
      expect(await ops.newFolderNote(r, ''), kFolderKeeperNote);
      await ops.newFolder(r, '', 'two');
      expect(engine.files.keys, ['s3:bk/two/.airclone']);
    });

    test('leaves a file of that name alone', () async {
      engine.files['s3:bk/a/.airclone'] = 'mine';
      await ops.newFolder(_s3, 'bk', 'a');
      expect(engine.files, {'s3:bk/a/.airclone': 'mine'});
    });

    test('at the top is a bucket, with nothing in it', () async {
      await ops.newFolder(_s3, '', 'photos');
      expect(engine.folders, contains('s3:photos'));
      expect(engine.files, isEmpty);
      final note = (await ops.newFolderNote(_s3, ''))!;
      expect(note, contains('new bucket'));
      expect(note, isNot(contains('.airclone')));
      expect('. '.allMatches('$note ').length, lessThanOrEqualTo(2));
    });

    test('that is not there afterwards is no success', () async {
      engine.readOnly.addAll(['dav:', 's3:']);
      await expectLater(
        ops.newFolder(_remote('dav:'), '', 'New'),
        failsWith('the folder is not there'),
      );
      await expectLater(
        ops.newFolder(_s3, 'bk', 'New'),
        failsWith('the folder is not there'),
      );
      await expectLater(
        ops.newFolder(_s3, '', 'taken'),
        failsWith('The service made no bucket'),
      );
    });

    test('that is refused says why', () async {
      engine.fails['put'] =
          'operation error S3: PutObject, https response error StatusCode: '
          '403, RequestID: 1, api error AccessDenied: Access Denied.';
      await expectLater(
        ops.newFolder(_s3, 'bk', 'New'),
        failsWith('You do not have the right to write here.'),
      );
      engine.fails['operations/mkdir'] =
          'api error BucketAlreadyExists: The requested name is not available';
      await expectLater(
        ops.newFolder(_s3, '', 'photos'),
        failsWith('Somebody else has a bucket with this name already.'),
      );
    });
  });

  test('reasons in plain words', () {
    for (final (said, path, plain) in [
      (r'mkdir C:\x: Access is denied.', 'x', 'the right'),
      ('mkdir /mnt/x: read-only file system', 'x', 'can only be read'),
      ('mkdir /mnt/x: no space left on device', 'x', 'no room'),
      (
        r'mkdir C:\a:b: The filename, directory name, or volume label syntax '
            'is incorrect.',
        'a:b',
        'name is not allowed',
      ),
      (r'mkdir C:\Permissions\x: no route', r'Permissions/x', 'no route'),
      ('api error SlowDown: Please wait', 'x', 'Please wait'),
      (
        r'mkdir \\?\Q:\ab: The system cannot find the path specified.',
        'ab',
        'is not there',
      ),
      (
        'Propfind "http://nas/x": dial tcp: lookup nas: no such host',
        'x',
        'could not be reached',
      ),
      (
        'upload failed: {"error":"The upload did not complete."}',
        'x',
        'could not be written',
      ),
    ]) {
      expect(BucketFolders.plainReason(said, path), contains(plain));
    }
    expect(
      BucketFolders.bucketTrouble('bucket', 'api error InvalidBucketName: no'),
      contains('3 to 63'),
    );
  });

  group('empty folders go along', () {
    test('to a bucket, each with the file, and nowhere else', () async {
      engine.folders.addAll(['gd:t', 'gd:t/none', 'gd:t/deep', 'gd:t/deep/no']);
      engine.files['gd:t/sub/a.txt'] = 'a';
      final job = await send(_gd, 't', _s3, 'bk/t');
      expect(job.status, JobStatus.success, reason: job.error);
      expect(engine.files.keys.where((f) => f.startsWith('s3:')).toSet(), {
        's3:bk/t/sub/a.txt',
        's3:bk/t/none/.airclone',
        's3:bk/t/deep/no/.airclone',
      });
    });

    for (final move in [false, true]) {
      test('an empty one by itself, move: $move', () async {
        engine.folders.add('gd:t');
        final job = await send(_gd, 't', _s3, 'bk/t', move: move);
        expect(job.status, JobStatus.success, reason: job.error);
        expect(engine.files, {'s3:bk/t/.airclone': kFolderKeeperText});
        expect(engine.folders.contains('gd:t'), !move);
      });
    }

    test('and a move that could not make it leaves the old one', () async {
      engine.folders.add('gd:t');
      engine.fails['put'] = 'AccessDenied';
      final job = await send(_gd, 't', _s3, 'bk/t', move: true);
      expect(job.error, contains('could not be made'));
      expect(engine.folders, contains('gd:t'));
    });

    test('that cannot be renamed is not said to be elsewhere', () async {
      engine.files['s3:bk/m/'] = '';
      engine.fails['put'] = 'api error AccessDenied: Access Denied.';
      await expectLater(
        ops.rename(_s3, 'bk/m', 'n', isDir: true),
        failsWith('"m" was not renamed'),
      );
      expect(engine.files, {'s3:bk/m/': ''});
    });

    test('with a rename, also those that another tool has made', () async {
      engine.files.addAll({
        's3:bk/old/a.txt': 'a',
        's3:bk/old/': '',
        's3:bk/old/none/': '',
        's3:bk/old/kept/.airclone': 'my settings',
      });
      await ops.rename(_s3, 'bk/old', 'new');
      expect(engine.files, {
        's3:bk/new/a.txt': 'a',
        's3:bk/new/none/.airclone': kFolderKeeperText,
        's3:bk/new/kept/.airclone': 'my settings',
      });
    });
  });

  group('the file', () {
    test('goes with its folder to a disk too: nothing is filtered', () async {
      engine.files['s3:bk/a/.airclone'] = 'my settings';
      final job = await send(_s3, 'bk/a', _gd, 'a', move: true);
      expect(job.status, JobStatus.success, reason: job.error);
      expect(engine.files, {'gd:a/.airclone': 'my settings'});
      expect(engine.sent('sync/move').single, isNot(contains('_filter')));
    });

    test('is not left behind where there is one already', () async {
      engine.files.addAll({
        's3:bk/a/.airclone': kFolderKeeperText,
        's3:bk/a/x': 'x',
        's3:other/a/.airclone': 'settings',
      });
      final job = await send(_s3, 'bk/a', _s3, 'other/a', move: true);
      expect(job.status, JobStatus.success, reason: job.error);
      expect(engine.files, {
        's3:other/a/.airclone': 'settings',
        's3:other/a/x': 'x',
      });
    });

    test("stays, and is said to, when its content is somebody's", () async {
      // As long as ours, so that the size alone does not tell.
      final mine = 'x' * kFolderKeeperText.length;
      for (final text in ['mine', mine]) {
        engine.files
          ..clear()
          ..addAll({
            's3:bk/a/.airclone': text,
            's3:other/a/.airclone': kFolderKeeperText,
          });
        final job = await send(_s3, 'bk/a', _s3, 'other/a', move: true);
        expect(job.error, contains('Not everything was moved'));
        expect(engine.files['s3:bk/a/.airclone'], text);
      }
    });

    test('does not count, and its folder is no source for a sync', () async {
      engine.files['s3:bk/a/.airclone'] = kFolderKeeperText;
      expect(await ops.isRootEmpty('s3:bk/a'), isTrue);
      engine.files['s3:bk/a/x'] = 'x';
      expect(await ops.isRootEmpty('s3:bk/a'), isFalse);
      await ops.folderSize('s3:bk/a');
      expect(engine.sent('operations/size').single['_filter'], {
        'FilterRule': ['- .airclone'],
      });
    });

    test('is not written when the last file of a folder goes', () async {
      engine.files.addAll({'s3:bk/a/x': 'x', 's3:bk/b/y': 'y'});
      await c.read(deleteServiceProvider).deleteAll(_s3, [
        (
          parentPath: 'bk/a',
          file: const RcloneFile(name: 'x', path: 'x', size: 1, isDir: false),
        ),
      ], explain: (_) => null);
      await send(_s3, 'bk/b/y', _gd, 'y', move: true);
      expect(engine.sent('put'), isEmpty);
    });
  });

  test('a folder with the markers of another tool can be deleted', () async {
    for (final (r, path) in [
      (_s3, 'bk/top/old'),
      (_remote('al:'), 'old'),
      (_remote('all:'), 'my s3/top/old'),
    ]) {
      engine.files.addAll({
        's3:bk/top/old/': '',
        's3:bk/top/old/sub/': '',
        's3:bk/top/old/sub/a': 'a',
        's3:bk/top/stays/': '',
      });
      final (:folder, :name) = splitPlace(path);
      await ops.deleteEntry(
        r,
        RcloneFile(name: name, path: name, size: -1, isDir: true),
        folder.replaceFirst(RegExp(r'/$'), ''),
      );
      expect(engine.files, {'s3:bk/top/stays/': ''}, reason: r.fs);
    }
  });
}

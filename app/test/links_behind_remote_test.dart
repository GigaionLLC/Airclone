// An alias, a crypt or a union can lead to a disk of this computer that is set to
// follow links (`copy_links`). A link that is deleted there takes nothing from
// the folder it leads to. Most of it needs an engine: set AIRCLONE_RCLONE to an
// rclone executable. It runs with a config of its own, in a temp folder.
import 'dart:io';

import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/delete_service.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/engine_flags.dart';
import 'package:airclone/src/state/file_ops.dart';
import 'package:airclone/src/state/follows_links.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/state/transfer_service.dart';
import 'package:airclone/src/webui/webui_param_guards.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// flutter_test's binding also defines `EnginePhase`; hide it so ours wins.
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;

class _Ready extends EngineController {
  _Ready(this._client);
  final RcloneClient _client;
  @override
  EngineUi build() => EngineUi(phase: EnginePhase.ready, client: _client);
}

class _Flags extends EngineFlags {
  _Flags(this.value);
  final String value;
  @override
  String build() => value;
}

/// An engine with [configs], where a folder has something in it.
class _Client implements RcloneClient {
  _Client(this.configs, {this.os = 'linux'});
  final String os;
  final Map<String, Map<String, Object?>> configs;
  final asked = <String>[];

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    if (method == 'core/version') return {'os': os, 'version': 'v1.76.1'};
    asked.add('$method ${params?['fs'] ?? params?['name']}');
    return switch (method) {
      'config/get' => {...?configs[params!['name']]},
      'operations/rmdir' => throw RcloneException(
        method,
        'remove a: directory not empty',
      ),
      _ => {},
    };
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

ProviderContainer _box(
  RcloneClient client, {
  String flags = '',
  Map<String, String> env = const {},
}) {
  final box = ProviderContainer(
    overrides: [
      engineControllerProvider.overrideWith(() => _Ready(client)),
      engineFlagsProvider.overrideWith(() => _Flags(flags)),
      hostEnvironmentProvider.overrideWithValue(env),
    ],
  );
  addTearDown(box.dispose);
  return box;
}

/// Counts what the app asks the real engine.
class _Counted implements RcloneClient, ObjectUploader {
  _Counted(this.inner);
  final HttpRcloneClient inner;
  final calls = <(String, Map<String, dynamic>)>[];

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) {
    calls.add((method, {...?params}));
    return inner.rpc(method, params);
  }

  @override
  Future<void> putObject(
    String fs,
    String remote,
    Stream<List<int>> bytes, {
    int? length,
  }) => (inner as ObjectUploader).putObject(fs, remote, bytes, length: length);

  @override
  Future<void> start() => inner.start();
  @override
  Future<void> quit() => inner.quit();
  @override
  Future<void> restart() => inner.restart();
  @override
  Future<EngineStatus> status() => inner.status();
  @override
  ObjectRef objectRef(String fs, String remote) => inner.objectRef(fs, remote);
}

RcloneFile _folder(String name) =>
    RcloneFile(name: name, path: name, size: -1, isDir: true);

Remote _remote(String name, [String type = 'alias']) =>
    Remote(name: name, type: type, fs: '$name:');

void main() {
  /// What the engine is asked for the delete of a folder on [name].
  Future<List<String>> asked(
    String name,
    Map<String, Map<String, Object?>> configs, {
    String os = 'linux',
  }) async {
    final client = _Client(configs, os: os);
    await _box(
      client,
    ).read(fileOpsProvider).deleteEntry(_remote(name), _folder('a'), '');
    // After the delete it is looked for what other tools leave in a bucket.
    final end = client.asked.indexWhere((a) => a.contains('/purge '));
    // The web version lets it through too.
    expect(fsValueViolation(client.asked[end].split(' ').last), isNull);
    return client.asked.sublist(0, end + 1);
  }

  test('a cloud is asked nothing more', () async {
    const drive = {'type': 'drive'};
    expect(await asked('work', {'work': drive}), [
      'config/get work',
      'operations/purge work:',
    ]);
    expect(
      await asked('all', {
        'all': {'type': 'union', 'upstreams': 'work:a work:b'},
        'work': drive,
      }),
      ['config/get all', 'config/get work', 'operations/purge all:'],
    );
  });

  test('one that leads to a disk is asked one thing more', () async {
    const own = 'my,remote="real,copy_links=false:/a":';
    expect(
      await asked('my', {
        'my': {'type': 'alias', 'remote': 'real:/a'},
        'real': {'type': 'local', 'copy_links': 'true'},
      }),
      [
        'config/get my',
        'config/get real',
        'operations/rmdir $own',
        'operations/purge $own',
      ],
    );
  });

  test('one letter is a drive on Windows, and a remote elsewhere', () async {
    const configs = {
      'my': {'type': 'alias', 'remote': 'D:/a'},
      'D': {'type': 'drive'},
    };
    expect(
      (await asked('my', configs, os: 'windows')).last,
      'operations/purge my,remote=":local,copy_links=false:D:/a":',
    );
    expect((await asked('my', configs)).last, 'operations/purge my:');
    expect((await asked('D', configs)).last, 'operations/purge D:');
  });

  test('a kind that is not known: only links that are followed stop', () async {
    Map<String, Map<String, Object?>> on(Map<String, Object?> disk) => {
      'my': {'type': 'new', 'remote': 'real:/a'},
      'real': {'type': 'local', ...disk},
    };
    expect((await asked('my', on({}))).last, 'operations/purge my:');
    final client = _Client(on({'copy_links': 'true'}));
    await expectLater(
      _box(
        client,
      ).read(fileOpsProvider).deleteEntry(_remote('my'), _folder('a'), ''),
      throwsA(
        isA<RcloneException>().having(
          (e) => e.message,
          'why',
          contains('Could not find out whether there are links'),
        ),
      ),
    );
    expect(client.asked, everyElement(startsWith('config/get')));
  });

  final exe = Platform.environment['AIRCLONE_RCLONE'] ?? '';
  final skip = exe.isEmpty
      ? 'AIRCLONE_RCLONE'
      : Platform.isWindows
      ? 'links need rights there'
      : false;

  group('the real engine', skip: skip, () {
    late Directory home;
    late HttpRcloneClient client;
    late ProviderContainer box;

    Future<void> start([
      List<String> args = const [],
      Map<String, String> env = const {},
    ]) async {
      client = HttpRcloneClient(
        instanceTag: 'links-behind',
        rclonePath: exe,
        configPath: '${home.path}/r.conf',
        extraArgs: args,
        extraEnv: env,
      );
      await client.start();
      addTearDown(client.quit);
      box = _box(client, flags: args.join(' '), env: env);
    }

    setUp(() {
      home = Directory.systemTemp.createTempSync('airclone-behind');
      addTearDown(() => home.deleteSync(recursive: true));
      final d = '${home.path}/d';
      for (final p in ['d', 'other', 'out']) {
        Directory('${home.path}/$p').createSync();
      }
      File('${home.path}/r.conf').writeAsStringSync('''
[real]
type = local
copy_links = true
[seen]
type = alias
remote = real:$d
[whole]
type = alias
remote = real:/
[twice]
type = alias
remote = seen:
[plain]
type = alias
remote = $d
[local]
type = local
[names]
type = crypt
remote = real:$d
password = ${Process.runSync(exe, ['obscure', 'x']).stdout.toString().trim()}
[mixed]
type = combine
upstreams = "a=real:$d" b=${home.path}/other
[both]
type = union
upstreams = real:$d ${home.path}/other:nc
[parts]
type = chunker
remote = real:$d
[sums]
type = hasher
remote = real:$d
''');
    });

    /// How [path] on [r] is called on the disk.
    Future<String> own(Remote r, String path) async {
      final below = r.name == 'mixed' ? path.substring(2) : path;
      if (r.name != 'names') return '${home.path}/d/$below';
      final out = await client.rpc('backend/command', {
        'command': 'encode',
        'fs': r.fs,
        'arg': [below],
      });
      return '${home.path}/d/${(out['result'] as List).single}';
    }

    Future<void> put(Remote r, String path) async {
      final file = File('${home.path}/one')..writeAsStringSync(path);
      await RcApi(client).operations.copyFile(
        srcFs: home.path,
        srcRemote: 'one',
        dstFs: r.fs,
        dstRemote: path,
      );
      file.deleteSync();
    }

    /// In [top]: a folder `real` with files, a link `way` to it, a folder `dir`
    /// with a link in it and one further down, and a folder without any.
    Future<void> fill(Remote r, String top) async {
      for (final p in ['real/k', 'real/sub/k', 'dir/f', 'dir/x/f', 'full/f']) {
        await put(r, '$top$p');
      }
      final real = await own(r, '${top}real');
      for (final p in ['way', 'dir/in', 'dir/x/in']) {
        Link(await own(r, '$top$p')).createSync(real);
      }
      Link(
        await own(r, '${top}dir/file'),
      ).createSync(await own(r, '${top}real/k'));
    }

    Future<void> kept(Remote r, String top) async {
      for (final p in ['real/k', 'real/sub/k']) {
        expect(File(await own(r, '$top$p')).existsSync(), isTrue, reason: p);
      }
    }

    Future<bool> gone(Remote r, String path) async =>
        FileSystemEntity.typeSync(await own(r, path), followLinks: false) ==
        FileSystemEntityType.notFound;

    for (final (name, top, args) in const [
      ('seen', '', <String>[]),
      ('twice', '', <String>[]),
      ('plain', '', ['--copy-links']),
      ('names', '', <String>[]),
      ('mixed', 'a/', <String>[]),
      ('both', '', <String>[]),
      ('parts', '', <String>[]),
      ('sums', '', <String>[]),
    ]) {
      final r = _remote(name);
      for (final what in ['way', 'dir', 'full']) {
        test('$name: $what goes, what a link leads to stays', () async {
          await start(args);
          await fill(r, top);
          final parent = top.isEmpty ? '' : top.substring(0, top.length - 1);
          await box.read(fileOpsProvider).deleteEntry(r, _folder(what), parent);
          expect(await gone(r, '$top$what'), isTrue);
          await kept(r, top);
        });
      }

      test('$name: several at once', () async {
        await start(args);
        await fill(r, top);
        final parent = top.isEmpty ? '' : top.substring(0, top.length - 1);
        final report = await box.read(deleteServiceProvider).deleteAll(r, [
          for (final n in ['way', 'dir', 'full'])
            (parentPath: parent, file: _folder(n)),
        ], explain: (_) => null);
        expect(report.failed, isEmpty, reason: '${report.firstError}');
        for (final n in ['way', 'dir', 'full']) {
          expect(await gone(r, '$top$n'), isTrue, reason: n);
        }
        await kept(r, top);
      });

      // What tidies up after a folder was replaced.
      test('$name: a folder that is emptied', () async {
        await start(args);
        await fill(r, top);
        await box.read(fileOpsProvider).removeFolder(r, '${top}dir');
        expect(await gone(r, '${top}dir'), isTrue);
        await kept(r, top);
      });
    }

    test('a link that cannot be removed stops the delete', () async {
      await start();
      final r = _remote('seen');
      await fill(r, '');
      Process.runSync('chmod', ['555', '${home.path}/d']);
      try {
        await expectLater(
          box.read(fileOpsProvider).deleteEntry(r, _folder('way'), ''),
          throwsA(
            isA<RcloneException>().having(
              (e) => e.message,
              'why',
              allOf(
                contains('is a link to another folder, and it could not be'),
                contains('no file was deleted'),
              ),
            ),
          ),
        );
      } finally {
        Process.runSync('chmod', ['755', '${home.path}/d']);
      }
      expect(await gone(r, 'way'), isFalse);
      await kept(r, '');
    });

    test('a folder and its links on a disk that follows none', () async {
      await start();
      final r = _remote('plain');
      await fill(r, '');
      // As before: the engine does not see the links, and says it is not empty.
      await expectLater(
        box.read(fileOpsProvider).deleteEntry(r, _folder('dir'), ''),
        throwsA(isA<RcloneException>()),
      );
      expect(await gone(r, 'dir/in'), isFalse);
      await kept(r, '');
    });

    Future<Job> move(Remote r, String from, Remote to, String path) async {
      await box
          .read(transferServiceProvider)
          .transfer(
            srcRemote: r,
            srcPath: from,
            dstRemote: to,
            dstPath: path,
            type: JobType.move,
          );
      for (var i = 0; i < 300; i++) {
        final job = box.read(jobsControllerProvider).lastOrNull;
        if (job != null && job.isFinished) return job;
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      throw StateError('it does not end');
    }

    Remote out() => Remote(
      name: 'out',
      type: 'local',
      fs: '${home.path}/out/',
      isLocal: true,
    );

    for (final r in [
      _remote('seen'),
      _remote('names', 'crypt'),
      _remote('sums', 'hasher'),
    ]) {
      for (final what in ['way', 'dir']) {
        test('${r.name}: moving $what away empties nothing', () async {
          await start();
          await fill(r, '');
          final job = await move(r, what, out(), 'moved');
          expect(job.status, JobStatus.failed);
          expect(job.error, contains('link to another folder'));
          expect(await gone(r, what), isFalse);
          await kept(r, '');
        });
      }

      test('${r.name}: moved and renamed on it, links go along', () async {
        await start();
        await fill(r, '');
        final job = await move(r, 'dir', r, 'full/dir');
        expect(job.error, isNull);
        final ops = box.read(fileOpsProvider);
        await ops.rename(r, 'way', 'path', isDir: true);
        await ops.rename(r, 'full/dir', 'dir2', isDir: true);
        expect(Link(await own(r, 'path')).existsSync(), isTrue);
        expect(Link(await own(r, 'full/dir2/in')).existsSync(), isTrue);
        await kept(r, '');
      });
    }

    // The engine cannot rename there, and moves file by file.
    final other = Directory('/dev/shm');
    test('from one drive to another on it', () async {
      await start();
      final r = _remote('whole');
      await fill(_remote('seen'), '');
      final to = other.createTempSync('airclone-behind');
      addTearDown(() => to.deleteSync(recursive: true));
      await move(
        r,
        '${home.path}/d/dir'.substring(1),
        r,
        '${to.path}/dir'.substring(1),
      );
      await kept(_remote('seen'), '');
      expect(File('${to.path}/dir/f').existsSync(), isTrue);
      expect(Link('${home.path}/d/dir/in').existsSync(), isTrue);
    }, skip: other.existsSync() ? null : 'needs a second drive');

    test('a disk with a name of its own, moved away', () async {
      await start();
      await fill(_remote('seen'), '');
      final r = Remote(name: 'real', type: 'local', fs: 'real:${home.path}/d/');
      final job = await move(r, 'dir', out(), 'moved');
      expect(job.error, contains('link to another folder'));
      await kept(_remote('seen'), '');
    });

    test('without a link in it a folder moves away', () async {
      await start();
      final r = _remote('seen');
      await fill(r, '');
      final job = await move(r, 'full', out(), 'moved');
      expect(job.error, isNull);
      expect(File('${home.path}/out/moved/f').existsSync(), isTrue);
    });

    // The engine then moves file by file, and goes into links.
    test('a rename with a filter in the engine flags', () async {
      await start(['--exclude', 'Thumbs.db']);
      final r = _remote('seen');
      await fill(r, '');
      for (final what in ['way', 'dir']) {
        await expectLater(
          box.read(fileOpsProvider).rename(r, what, 'new', isDir: true),
          throwsA(
            isA<RcloneException>().having(
              (e) => e.message,
              'why',
              contains('link to another folder'),
            ),
          ),
        );
      }
      await kept(r, '');
    });

    // A disk path is followed by the engine's own flag on every kind of disk.
    final diskKinds = <(String, Remote Function())>[
      (
        'bare disk path',
        () => Remote(
          name: 'disk',
          type: 'local',
          fs: '${home.path}/d/',
          isLocal: true,
        ),
      ),
      (
        'local remote',
        () => Remote(name: 'local', type: 'local', fs: 'local:${home.path}/d/'),
      ),
      ('alias to a disk', () => _remote('plain')),
    ];
    bool isLink(String path) =>
        FileSystemEntity.typeSync(path, followLinks: false) ==
        FileSystemEntityType.link;

    for (final (label, remote) in diskKinds) {
      test('$label: without --copy-links a move keeps its link', () async {
        await start();
        final r = remote();
        await fill(r, '');
        final job = await move(r, 'dir', out(), 'moved');
        expect(job.error, isNull);
        expect(File('${home.path}/out/moved/f').existsSync(), isTrue);
        expect(isLink('${home.path}/out/moved/in'), isTrue);
        await kept(r, '');
      });

      test(
        '$label: without --copy-links a single rename keeps its link',
        () async {
          await start();
          final r = remote();
          await fill(r, '');
          await box.read(fileOpsProvider).rename(r, 'dir', 'dir2', isDir: true);
          expect(isLink(await own(r, 'dir2/in')), isTrue);
          expect(await gone(r, 'dir'), isTrue);
          await kept(r, '');
        },
      );

      test(
        '$label: with --copy-links a single rename keeps its link',
        () async {
          await start(['--copy-links']);
          final r = remote();
          await fill(r, '');
          await box.read(fileOpsProvider).rename(r, 'dir', 'dir2', isDir: true);
          expect(isLink(await own(r, 'dir2/in')), isTrue);
          expect(await gone(r, 'dir'), isTrue);
          await kept(r, '');
        },
      );

      test(
        '$label: with --copy-links moving dir away empties nothing',
        () async {
          await start(['--copy-links', '--exclude', 'Thumbs.db']);
          final r = remote();
          await fill(r, '');
          final job = await move(r, 'dir', out(), 'moved');
          expect(job.status, JobStatus.failed);
          expect(job.error, contains('link to another folder'));
          expect(isLink(await own(r, 'dir/in')), isTrue);
          expect(Directory('${home.path}/out/moved').existsSync(), isFalse);
          await kept(r, '');
        },
      );

      test(
        '$label: with --copy-links a rename with a filter empties nothing',
        () async {
          await start(['--copy-links', '--exclude', 'Thumbs.db']);
          final r = remote();
          await fill(r, '');
          await expectLater(
            box.read(fileOpsProvider).rename(r, 'dir', 'dir2', isDir: true),
            throwsA(
              isA<RcloneException>().having(
                (e) => e.message,
                'why',
                contains('link to another folder'),
              ),
            ),
          );
          expect(isLink(await own(r, 'dir/in')), isTrue);
          expect(await gone(r, 'dir2'), isTrue);
          await kept(r, '');
        },
      );

      test(
        '$label: with --copy-links moved and renamed, links go along',
        () async {
          await start(['--copy-links']);
          final r = remote();
          await fill(r, '');
          final job = await move(r, 'dir', r, 'full/dir');
          expect(job.error, isNull);
          await box
              .read(fileOpsProvider)
              .rename(r, 'full/dir', 'dir2', isDir: true);
          expect(isLink(await own(r, 'full/dir2/in')), isTrue);
          await kept(r, '');
        },
      );
    }

    test('without the flag a move from a disk scans no links', () async {
      await start(['--exclude', 'Thumbs.db']);
      final r = _remote('plain');
      await fill(r, '');
      final counted = _Counted(client);
      box = _box(counted, flags: '--exclude Thumbs.db');
      final job = await move(r, 'full', out(), 'moved');
      expect(job.error, isNull);
      final scans = counted.calls.where(
        (c) => c.$1 == 'operations/list' && c.$2['_group'] == 'airclone/links',
      );
      expect(scans, isEmpty);
      expect(
        counted.calls.where(
          (c) =>
              c.$1 == 'operations/stat' &&
              c.$2['fs'].toString().startsWith(':local,copy_links=false:'),
        ),
        isEmpty,
      );
    });

    test('without the flag a rename from a disk scans no links', () async {
      await start(['--exclude', 'Thumbs.db']);
      final r = _remote('plain');
      await fill(r, '');
      final counted = _Counted(client);
      box = _box(counted, flags: '--exclude Thumbs.db');
      try {
        await box.read(fileOpsProvider).rename(r, 'full', 'full2', isDir: true);
      } on RcloneException {
        // The engine moves file by file with the filter; the scan is what
        // matters here.
      }
      final scans = counted.calls.where(
        (c) => c.$1 == 'operations/list' && c.$2['_group'] == 'airclone/links',
      );
      expect(scans, isEmpty);
    });

    for (final (name, args, env) in [
      ('-L', ['-L', '--exclude', 'Thumbs.db'], const <String, String>{}),
      (
        'RCLONE_COPY_LINKS',
        ['--exclude', 'Thumbs.db'],
        const {'RCLONE_COPY_LINKS': '1'},
      ),
    ]) {
      test('$name still checks a disk folder for links', () async {
        await start(args, env);
        final r = _remote('plain');
        await fill(r, '');
        final job = await move(r, 'dir', out(), 'moved');
        expect(job.status, JobStatus.failed);
        expect(job.error, contains('link to another folder'));
        expect(await gone(r, 'dir'), isFalse);
        await kept(r, '');
      });
    }

    test('the undo of a move that has got a link since', () async {
      await start();
      final r = _remote('seen');
      await fill(r, '');
      final other = Directory('${home.path}/out/back')..createSync();
      File('${other.path}/f').writeAsStringSync('f');
      final there = await move(out(), 'back', r, 'back');
      expect(there.error, isNull);
      Link('${home.path}/d/back/in').createSync('${home.path}/d/real');
      final undone = await move(r, 'back', out(), 'back');
      expect(undone.error, contains('link to another folder'));
      await kept(r, '');
    });
  });
}

// Links to folders and files that are copied and moved by themselves. The second
// half needs an engine: set AIRCLONE_RCLONE to an rclone executable. It runs
// with a config of its own, in a temp folder.
import 'dart:io';

import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/disk_identity.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/state/transfer_service.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// flutter_test's binding also defines `EnginePhase`; hide it so ours wins.
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

class _Ready extends EngineController {
  _Ready(this._client);
  final RcloneClient _client;
  @override
  EngineUi build() => EngineUi(phase: EnginePhase.ready, client: _client);
}

/// A disk with a link, of which the plain address says [itself].
class _Disk implements RcloneClient {
  _Disk(this.itself, {this.shown = const {'IsDir': true, 'Size': -1}});
  final Map<String, Object?>? itself;
  final Map<String, Object?>? shown;
  final sent = <String>[];

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    final p = params ?? const {};
    switch (method) {
      case 'operations/stat' when p['remote'] == 'link':
        final item = '${p['fs']}'.contains('copy_links=true') ? shown : itself;
        return {
          'item': item == null
              ? null
              : {'Name': 'link', 'Path': 'link', ...item},
        };
      case 'operations/stat':
        return {'item': null};
      case 'sync/copy' || 'sync/move':
        sent.add('$method ${p['srcFs']}');
        return {'jobid': 1};
      case 'operations/copyfile' || 'operations/movefile':
        sent.add('$method ${p['srcFs']} ${p['srcRemote']}');
        return {'jobid': 1};
      case 'job/status':
        return {'finished': true, 'success': true};
    }
    return {};
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const c = Remote(name: 'C', type: 'local', fs: 'C:/', isLocal: true);
  const d = Remote(name: 'D', type: 'local', fs: 'D:/', isLocal: true);
  const cloud = Remote(name: 'box', type: 'dropbox', fs: 'box:');
  const aFile = {'IsDir': false, 'Size': 0};
  const real = {
    'C:/link': 'E:/real',
    'D:/new': 'D:/new',
    'D:/in': 'E:/real/in',
  };

  /// What the engine was told, or why it was not.
  Future<String> sent(
    _Disk client, {
    Remote to = cloud,
    String target = 'new',
    bool move = false,
    bool replaces = false,
    Map<String, String> known = real,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer(
      overrides: [
        engineControllerProvider.overrideWith(() => _Ready(client)),
        realPathProvider.overrideWithValue((path) async => known[path]),
      ],
    );
    addTearDown(container.dispose);
    await container
        .read(transferServiceProvider)
        .transfer(
          srcRemote: c,
          srcPath: 'link',
          dstRemote: to,
          dstPath: target,
          type: move ? JobType.move : JobType.copy,
          replaces: replaces,
        );
    for (var i = 0; i < 100; i++) {
      final job = container.read(jobsControllerProvider).last;
      if (client.sent.isNotEmpty) return client.sent.single;
      if (job.status == JobStatus.failed) return job.error!;
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    fail('Nothing was sent.');
  }

  // A junction or link, and a folder that OneDrive looks after.
  for (final itself in [aFile, null]) {
    test('a linked folder is sent as a folder, a moved link as it is '
        '${itself == null}', () async {
      expect(await sent(_Disk(itself)), 'sync/copy C:/link/');
      expect(await sent(_Disk(itself), to: d), 'sync/copy C:/link/');
      expect(
        await sent(_Disk(itself), move: true),
        'operations/movefile C:/ link',
      );
    });
  }

  test('a linked folder is refused where it could go into itself', () async {
    expect(
      await sent(_Disk(aFile), to: d, target: 'in'),
      contains('is inside the folder'),
    );
    for (final known in [
      const {'C:/link': 'E:/real'},
      const {'D:/new': 'D:/new'},
    ]) {
      expect(
        await sent(_Disk(aFile), to: d, known: known),
        contains('cannot tell'),
      );
    }
    // Nothing on the disk can lead into a cloud.
    expect(await sent(_Disk(aFile), known: const {}), 'sync/copy C:/link/');
  });

  test('a link to a file is sent as the file', () async {
    _Disk file() => _Disk(aFile, shown: const {'IsDir': false, 'Size': 9});
    const listed = 'operations/copyfile :local,copy_links=true:C:/ link';
    expect(await sent(file()), listed);
    expect(await sent(file(), move: true), 'operations/movefile C:/ link');
    expect(await sent(file(), to: d, known: const {}), listed);
    // It could be the very file that is replaced.
    expect(
      await sent(file(), to: d, known: const {}, replaces: true),
      contains('cannot tell'),
    );
    // No link at all.
    expect(
      await sent(_Disk(aFile, shown: aFile)),
      'operations/copyfile C:/ link',
    );
  });

  final exe = Platform.environment['AIRCLONE_RCLONE'] ?? '';
  group('the real engine', skip: exe.isEmpty ? 'AIRCLONE_RCLONE' : false, () {
    late Directory home;
    late String root;
    late ProviderContainer c;
    late Remote disk;
    // Another remote on the same disk, which is what another disk looks like.
    late Remote other;

    setUp(() async {
      // The binding answers every request with 400 otherwise.
      HttpOverrides.global = null;
      SharedPreferences.setMockInitialValues({});
      home = Directory.systemTemp.createTempSync('airclone-linked');
      // Written as the system writes it: the temp folder can have a short name.
      root = home.resolveSymbolicLinksSync().replaceAll(r'\', '/');
      for (final (path, text) in [
        ('disk/target/precious.txt', 'airclone'),
        ('disk/target/sub/deep.txt', 'deep'),
        ('other/kept.txt', 'kept'),
      ]) {
        File('$root/$path')
          ..createSync(recursive: true)
          ..writeAsStringSync(text);
      }
      final config = File('$root/r.conf')
        ..writeAsStringSync(
          '[far]\ntype = combine\nupstreams = up=$root/other\n'
          '[hidden]\ntype = crypt\nremote = $root/other\n'
          'filename_encryption = off\npassword = '
          '${'${(await Process.run(exe, ['obscure', 'x'])).stdout}'.trim()}\n',
        );
      final client = HttpRcloneClient(
        instanceTag: 'linkedtest',
        rclonePath: exe,
        configPath: config.path,
      );
      await client.start();
      c = ProviderContainer(
        overrides: [
          engineControllerProvider.overrideWith(() => _Ready(client)),
        ],
      );
      addTearDown(() async {
        c.dispose();
        await client.quit();
        home.deleteSync(recursive: true);
      });
      disk = Remote(name: 'd', type: 'local', fs: '$root/disk/', isLocal: true);
      other = const Remote(name: 'far', type: 'combine', fs: 'far:');
    });

    void link(String name, String to) {
      if (!Platform.isWindows) return Link('$root/$name').createSync(to);
      // A junction, which needs no rights.
      final made = Process.runSync('cmd', [
        ...['/c', 'mklink', '/J'],
        ...[
          for (final p in ['$root/$name', to]) p.replaceAll('/', r'\'),
        ],
      ]);
      expect(made.exitCode, 0, reason: '${made.stderr}');
    }

    Future<Job> ended() async {
      for (var i = 0; i < 200; i++) {
        final job = c.read(jobsControllerProvider).last;
        if (job.isFinished) return job;
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      fail('The job did not end.');
    }

    Future<Job> send(
      String path,
      Remote to,
      String target, {
      bool move = false,
      bool replaces = false,
    }) async {
      await c
          .read(transferServiceProvider)
          .transfer(
            srcRemote: disk,
            srcPath: path,
            dstRemote: to,
            dstPath: target,
            type: move ? JobType.move : JobType.copy,
            replaces: replaces,
          );
      return ended();
    }

    /// Everything in [folder], links with a mark.
    Set<String> tree(String folder) => {
      for (final e in Directory(
        '$root/$folder',
      ).listSync(recursive: true, followLinks: false))
        '${e.path.replaceAll(r'\', '/').substring('$root/$folder/'.length)}'
            '${e is Link ? '@' : ''}',
    };
    const whole = {'precious.txt', 'sub', 'sub/deep.txt'};

    test('a linked folder is copied as what is in it', () async {
      link('disk/linked', '$root/disk/target');
      for (final (to, target, at) in [
        (disk, 'new', 'disk/new'),
        (disk, 'linked (2)', 'disk/linked (2)'),
        (other, 'up/linked', 'other/linked'),
      ]) {
        final job = await send('linked', to, target);
        expect((job.status, job.error), (JobStatus.success, null));
        expect(tree(at), whole);
      }
      expect(tree('disk/target'), whole);
    });

    // The engine refuses both, and shows neither in a listing.
    test('one to its own parent, one to nothing', () async {
      link('disk/target/loop', '$root/disk/target');
      link('disk/nothing', '$root/disk/gone');
      for (final from in ['target/loop', 'nothing']) {
        for (final target in ['new', 'target/loop (2)']) {
          final job = await send(from, disk, target);
          expect(job.status, JobStatus.failed);
          expect(tree('disk/target'), {...whole, 'loop@'});
          expect(Directory('$root/disk/new').existsSync(), isFalse);
        }
      }
    });

    test('never into itself, whatever name leads there', () async {
      link('disk/linked', '$root/disk/target');
      link('disk/target/loop', '$root/disk/target');
      link('disk/inside', '$root/disk/target/sub');
      for (final (from, target) in [
        ('linked', 'linked/new'),
        ('linked', 'target/new/deeper'),
        ('linked', 'inside/new'),
        ('linked', 'target'),
        ('linked', 'linked'),
      ]) {
        for (final replaces in [false, true]) {
          final job = await send(from, disk, target, replaces: replaces);
          expect(job.status, JobStatus.failed, reason: '$from to $target');
          expect(job.error, contains('Nothing was c'));
          expect(tree('disk/target'), {...whole, 'loop@'});
        }
      }
    });

    test('where it cannot be told, nothing is copied', () async {
      link('disk/linked', '$root/disk/target');
      const hidden = Remote(name: 'hidden', type: 'crypt', fs: 'hidden:');
      final job = await send('linked', hidden, 'new');
      expect(job.status, JobStatus.failed);
      expect(job.error, contains('Nothing was copied'));
      expect(tree('other'), {'kept.txt'});
    });

    test('a move takes the link, not what it leads to', () async {
      link('disk/linked', '$root/disk/target');
      final job = await send('linked', disk, 'sub/moved', move: true);
      expect((job.status, job.error), (JobStatus.success, null));
      expect(tree('disk/target'), whole);
      expect(tree('disk/sub'), {'moved@'});

      link('disk/again', '$root/disk/target');
      final far = await send('again', other, 'up/again', move: true);
      expect(far.status, JobStatus.failed);
      expect(tree('disk/target'), whole);
      expect(tree('other'), {'kept.txt'});
    });

    test('a link to a file is copied as the file', () async {
      try {
        Link('$root/disk/one.txt').createSync('$root/disk/target/precious.txt');
      } on FileSystemException {
        markTestSkipped('This account may not make one.');
        return;
      }
      for (final (to, target, at) in [
        (disk, 'new.txt', 'disk/new.txt'),
        (other, 'up/new.txt', 'other/new.txt'),
      ]) {
        for (final replaces in [false, true]) {
          final job = await send('one.txt', to, target, replaces: replaces);
          expect((job.status, job.error), (JobStatus.success, null));
          expect(File('$root/$at').readAsStringSync(), 'airclone');
          expect(FileSystemEntity.isLinkSync('$root/$at'), isFalse);
        }
      }
      final job = await send(
        'one.txt',
        disk,
        'target/precious.txt',
        replaces: true,
      );
      expect(job.status, JobStatus.failed);
      expect(job.error, contains('same file'));
      expect(
        File('$root/disk/target/precious.txt').readAsStringSync(),
        'airclone',
      );
      final moved = await send('one.txt', disk, 'moved.txt', move: true);
      // An engine on Windows does not move this kind of link.
      final done = moved.status == JobStatus.success;
      expect(done || Platform.isWindows, isTrue, reason: moved.error);
      final at = done ? 'moved.txt' : 'one.txt';
      expect(FileSystemEntity.isLinkSync('$root/disk/$at'), isTrue);
      expect(
        File('$root/disk/target/precious.txt').readAsStringSync(),
        'airclone',
      );
    });
  });
}

// Links to folders and files that are copied and moved by themselves. The second
// half needs an engine: set AIRCLONE_RCLONE to an rclone executable. It runs
// with a config of its own, in a temp folder.
import 'dart:io';

import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/disk_identity.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/file_ops.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/state/set_aside.dart';
import 'package:airclone/src/state/transfer_options.dart';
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
    if (method == 'core/version') return {'version': 'v1.76.1'};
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

/// Moves and copies folders at once, leaves a folder in the old one, and looks
/// into a whole tree until it is told to stop.
class _Slow implements RcloneClient {
  final asked = <String>[];
  final looking = <int>{};
  final stopped = <Object?>{};
  bool moved = true;
  var _last = 0;

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    if (method == 'core/version') return {'version': 'v1.76.1'};
    final p = params ?? const {};
    switch (method) {
      case 'operations/stat':
        return {
          'item': {'Name': 'x', 'Path': 'x', 'IsDir': true, 'Size': -1},
        };
      case 'operations/list' when p['_async'] != true:
        return {
          'list': [
            {'Name': 'sub', 'Path': 'sub', 'IsDir': true, 'Size': -1},
          ],
        };
      case 'operations/list' || 'operations/size':
        asked.add('$method ${p['fs']}');
        looking.add(++_last);
        return {'jobid': _last};
      case 'operations/rmdir':
        throw RcloneException(method, 'directory not empty');
      case 'job/status':
        final looks = looking.contains(p['jobid']);
        final off = stopped.contains(p['jobid']);
        return {
          'finished': looks ? off : moved || off,
          'success': !off,
          'error': off ? 'context canceled' : '',
        };
      case 'job/stop':
        stopped.add(p['jobid']);
    }
    return p['_async'] == true ? {'jobid': ++_last} : {};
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

  group('looking for links takes long', () {
    late _Slow client;
    late ProviderContainer container;
    Job job() => container.read(jobsControllerProvider).last;
    Future<void> until(bool Function() what) async {
      for (var i = 0; i < 150 && !what(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(what(), isTrue, reason: '${job().status} ${job().error}');
    }

    Future<void> send(JobType type, {Remote from = c, bool replaces = false}) {
      SharedPreferences.setMockInitialValues({});
      client = _Slow();
      container = ProviderContainer(
        overrides: [
          engineControllerProvider.overrideWith(() => _Ready(client)),
          realPathProvider.overrideWithValue((path) async => path),
        ],
      );
      addTearDown(container.dispose);
      return container
          .read(transferServiceProvider)
          .transfer(
            srcRemote: from,
            srcPath: 'old',
            dstRemote: from.isLocal ? cloud : d,
            dstPath: 'new',
            type: type,
            replaces: replaces,
          );
    }

    Future<void> stop() =>
        container.read(jobsControllerProvider.notifier).stop(job().id);

    for (final replaces in [false, true]) {
      test('Stop does not make a move complete $replaces', () async {
        await send(JobType.move, replaces: replaces);
        await until(() => client.looking.isNotEmpty);
        expect(job().status, JobStatus.running);
        await stop();
        await until(() => job().isFinished);
        expect(job().status, JobStatus.failed);
        expect(job().error, contains('Not everything was moved'));
        expect(job().error, contains('Look into it before you delete it'));
        await until(() => client.stopped.containsAll(client.looking));
        expect(client.asked, hasLength(1));
      });

      test('nor when the engine was done just before it $replaces', () async {
        await send(JobType.move, replaces: replaces);
        await until(() => job().jobid != null);
        expect(client.looking, isEmpty);
        await stop();
        await until(() => job().status == JobStatus.failed);
        expect(job().error, contains('Not everything was moved'));
        expect(client.looking, isEmpty);
      });
    }

    test('a copy is done, and says what is not known', () async {
      await send(JobType.copy);
      await until(() => client.looking.isNotEmpty);
      await stop();
      await until(() => job().isFinished);
      expect((job().status, job().error), (JobStatus.success, null));
      expect(job().notice, contains('before Airclone had looked for links'));
      await until(() => client.stopped.containsAll(client.looking));
    });

    test('a cloud has no links and is not looked through', () async {
      await send(JobType.move, from: cloud);
      await until(() => job().isFinished);
      expect(job().error, contains('may have a file with the same name'));
      expect(client.asked, isEmpty);
    });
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
          '[here]\ntype = local\ncopy_links = true\n'
          '[far]\ntype = combine\nupstreams = up=$root/other\n'
          '[same]\ntype = combine\nupstreams = up=$root/disk\n'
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
      Remote? from,
    }) async {
      await c
          .read(transferServiceProvider)
          .transfer(
            srcRemote: from ?? disk,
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

    // Another remote on the same disk has the folder under both names.
    test('never into itself through another remote either', () async {
      Directory('$root/disk/target/empty/in').createSync(recursive: true);
      link('disk/linked', '$root/disk/target');
      link('disk/second', '$root/disk/target');
      const same = Remote(name: 'same', type: 'combine', fs: 'same:');
      const all = {...whole, 'empty', 'empty/in'};
      for (final from in ['linked', 'target']) {
        for (final folder in [
          'target',
          if (from == 'linked') ...[from, 'second'],
        ]) {
          for (final inside in [
            ...['new', 'sub/new'],
            if (from == 'linked') ...['empty/in/new', 'no/such'],
          ]) {
            final to = 'up/$folder/$inside';
            final job = await send(from, same, to);
            expect(job.status, JobStatus.failed, reason: '$from to $to');
            expect(job.error, contains('inside the folder'), reason: to);
            expect(tree('disk/target'), all);
          }
        }
      }
      for (final target in ['up/linked', 'up/target']) {
        final job = await send('linked', same, target, replaces: true);
        expect(job.status, JobStatus.failed, reason: target);
        expect(job.error, contains('same folder'));
        expect(tree('disk/target'), all);
      }
      // With nothing in it, the copy would go on in what it has just made.
      Directory('$root/disk/hollow').createSync();
      link('disk/leads', '$root/disk/hollow');
      for (final target in ['up/leads/new', 'up/hollow/new']) {
        final job = await send('leads', same, target);
        expect(job.status, JobStatus.failed, reason: target);
        expect(job.error, contains('inside the folder'));
        expect(tree('disk/hollow'), isEmpty);
      }
      // Beside it is another place, even one with the same name.
      for (final (target, at) in [
        ('up/linked (2)', 'disk/linked (2)'),
        ('up/box/linked', 'disk/box/linked'),
      ]) {
        final job = await send('linked', same, target);
        expect((job.status, job.error), (JobStatus.success, null));
        expect(tree(at), containsAll(whole));
      }
      expect(tree('disk/target'), all);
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
      expect(far.error, contains('A link can only be moved within one disk'));
      expect(far.error, contains('Copy it instead'));
      expect(far.error, isNot(contains('being updated')));
      expect(tree('disk/target'), whole);
      expect(tree('other'), {'kept.txt'});
      // Neither is a file that cannot be moved for another reason.
      File('$root/disk/plain.txt').writeAsStringSync('plain');
      File('$root/other/plain.txt').writeAsStringSync('another');
      final file = await send('plain.txt', other, 'up/plain.txt', move: true);
      expect(file.status, JobStatus.failed);
      expect(file.error, isNot(contains('link')));
    });

    /// Two links, a file that only looks like one, and files.
    void mixed() {
      File('$root/disk/mixed/sub/a.txt').createSync(recursive: true);
      File('$root/disk/mixed/real.txt.rclonelink').createSync();
      link('disk/mixed/inner', '$root/disk/target');
      link('disk/mixed/sub/up', '$root/disk/mixed');
    }

    const files = {'sub', 'sub/a.txt', 'real.txt.rclonelink'};

    test('a copy of a folder says which links it left out', () async {
      mixed();
      link('disk/linked', '$root/disk/mixed');
      for (final (path, to, target, at) in [
        ('mixed', disk, 'new', 'disk/new'),
        ('mixed', other, 'up/new', 'other/new'),
        // A second time, when everything is there.
        ('mixed', disk, 'new', 'disk/new'),
        ('linked', disk, 'more', 'disk/more'),
      ]) {
        final job = await send(path, to, target);
        expect((job.status, job.error), (JobStatus.success, null));
        expect(job.notice, contains('2 links'), reason: '$path $target');
        expect(job.notice, contains('inner, sub/up.'));
        expect(tree(at), files);
      }
      final none = await send('target', disk, 'without');
      expect((none.status, none.notice), (JobStatus.success, null));
      // Only what looks like one.
      File('$root/disk/target/b.rclonelink').createSync();
      final still = await send('target', disk, 'without');
      expect((still.status, still.notice), (JobStatus.success, null));
    });

    // Windows makes such links in Documents and other places, for old programs.
    test('the links that Windows itself makes are nobody\'s loss', () async {
      link('disk/target/My Music', '$root/other');
      final its = '$root/disk/target/My Music'.replaceAll('/', r'\');
      void run(String program, List<String> options) =>
          expect(Process.runSync(program, options).exitCode, 0);
      run('attrib', ['+h', '+s', its, '/l']);
      // One that the user has hidden can be opened.
      final hidden = await send('target', disk, 'new');
      expect(hidden.notice, contains('1 link in it: My Music'));
      run('icacls', [its, '/deny', '*S-1-1-0:(RD)', '/l']);
      try {
        final job = await send('target', disk, 'new');
        expect((job.status, job.error), (JobStatus.success, null));
        expect(job.notice, isNull);
        link('disk/target/mine', '$root/other');
        final both = await send('target', disk, 'new');
        expect(both.notice, contains('1 link in it: mine.'));
      } finally {
        run('icacls', [its, '/remove:d', '*S-1-1-0', '/l']);
      }
    }, skip: exe.isEmpty || !Platform.isWindows);

    test('an engine that was told to follow links leaves none out', () async {
      link('disk/target/out', '$root/other');
      final follows = Remote(name: 'here', type: 'local', fs: 'here:$root/');
      final job = await send('disk/target', disk, 'new', from: follows);
      expect((job.status, job.notice), (JobStatus.success, null));
      expect(tree('disk/new'), {...whole, 'out', 'out/kept.txt'});
    });

    test('a move says which links stayed, and does not guess', () async {
      mixed();
      final job = await send('mixed', other, 'up/new', move: true);
      expect(job.status, JobStatus.failed);
      expect(job.error, contains('2 links are still in the old folder'));
      expect(job.error, contains('inner, sub/up.'));
      expect(job.error, isNot(contains('same name')));
      expect(job.error, isNot(contains('gain')));
      expect(tree('other/new'), files);
      expect(tree('disk/mixed'), {'sub', 'inner@', 'sub/up@'});
      // Something else is left as well.
      File('$root/disk/mixed/sub/a.txt').writeAsStringSync('another');
      final both = await send('mixed', other, 'up/new', move: true);
      expect(both.status, JobStatus.failed);
      expect(both.error, contains('may have a file with the same name'));
      expect(both.error, contains('2 links are still in the old folder'));
      expect(tree('disk/mixed'), contains('sub/a.txt'));
    });

    // An encrypted remote shows neither a link nor a file that is not encrypted.
    test('a move does not guess about what cannot be seen', () async {
      File('$root/other/box/a.txt').createSync(recursive: true);
      link('other/box/inner', '$root/disk/target');
      const hidden = Remote(name: 'hidden', type: 'crypt', fs: 'hidden:');
      for (final replaces in [false, true]) {
        final job = await send(
          'box',
          disk,
          'new',
          from: hidden,
          move: true,
          replaces: replaces,
        );
        expect(job.status, JobStatus.failed);
        expect(job.error, contains('sees no more files in the old folder'));
        expect(job.error, contains('before you delete it'));
        expect(job.error, isNot(contains('same name')));
        expect(job.error, isNot(contains('gain')));
        expect(tree('other/box'), {'a.txt', 'inner@'});
      }
    });

    test('the transfer dialog and a task say it too', () async {
      mixed();
      Future<Job> run(TransferOptions options, String to) async {
        await c
            .read(transferServiceProvider)
            .transferAdvanced(
              srcRemote: disk,
              srcPath: 'mixed',
              dstRemote: disk,
              dstPath: to,
              options: options,
            );
        return ended();
      }

      const copy = TransferOptions();
      expect((await run(copy, 'new')).notice, contains('2 links'));
      final dry = await run(copy.copyWith(dryRun: true), 'dry');
      expect((dry.status, dry.notice), (JobStatus.success, null));
      final moved = await run(copy.copyWith(mode: TransferMode.move), 'new');
      expect(moved.status, JobStatus.success);
      expect(moved.notice, contains('2 links are still in the old folder'));
    });

    /// What is at [path]: where a link leads, or the text of a file.
    String? at(String path) =>
        switch (FileSystemEntity.typeSync('$root/$path', followLinks: false)) {
          FileSystemEntityType.link => '-> ${Link('$root/$path').targetSync()}',
          FileSystemEntityType.file => File('$root/$path').readAsStringSync(),
          FileSystemEntityType.directory => 'folder',
          _ => null,
        };

    // On Windows only some accounts may make these.
    final needsLinks = Platform.isWindows ? 'needs links to files' : null;
    const kinds = {
      'folder': '/disk/target',
      'file': '/disk/target/precious.txt',
      'dead': '/nowhere',
      'relative': 'target',
      'itself': 'l',
    };
    String leads(String to) => to.startsWith('/') ? '$root$to' : to;
    void clean(Iterable<String> paths) {
      for (final p in paths) {
        if (at(p) case final there?) {
          there == 'folder'
              ? Directory('$root/$p').deleteSync()
              : there.startsWith('-> ')
              ? Link('$root/$p').deleteSync()
              : File('$root/$p').deleteSync();
        }
      }
    }

    test(
      'every kind of link moves as itself, onto nothing or what is to be '
      'replaced',
      () async {
        for (final MapEntry(key: kind, value: to) in kinds.entries) {
          final link = '-> ${leads(to)}';
          // Each job takes a second.
          final all = kind == 'folder' || kind == 'dead';
          for (final there in [
            null,
            'file',
            if (all) 'link',
            if (all) 'folder',
          ]) {
            for (final replaces in [false, true]) {
              final why = '$kind onto $there, $replaces';
              Link('$root/disk/l').createSync(leads(to));
              final old = switch (there) {
                'file' => 'old',
                'link' => '-> $root/disk/target/sub',
                _ => there,
              };
              switch (there) {
                case 'file':
                  File('$root/disk/new').writeAsStringSync('old');
                case 'link':
                  Link('$root/disk/new').createSync('$root/disk/target/sub');
                case 'folder':
                  Directory('$root/disk/new').createSync();
              }
              final job = await send(
                'l',
                disk,
                'new',
                move: true,
                replaces: replaces,
              );
              final goes = there == null || replaces && there != 'folder';
              expect(
                job.status,
                goes ? JobStatus.success : JobStatus.failed,
                reason: '$why: ${job.error}',
              );
              expect(at('disk/l'), goes ? null : link, reason: why);
              expect(at('disk/new'), goes ? link : old, reason: why);
              expect(tree('disk/target'), whole, reason: why);
              expect(at('disk/target/precious.txt'), 'airclone');
              clean(['disk/l', 'disk/new']);
              // Nothing that was set aside is left either.
              expect(tree('disk'), {
                'target',
                for (final p in whole) 'target/$p',
              }, reason: why);
            }
          }
        }
      },
      skip: needsLinks,
      timeout: const Timeout.factor(4),
    );

    test('a link that was set aside is put back, or goes when the new one is '
        'there', () async {
      final client = c.read(engineControllerProvider).client!;
      SetAside aside() => SetAside(client, disk.fs, 'l', 'abcdefgh1');
      for (final to in kinds.values) {
        final link = '-> ${leads(to)}';
        Link('$root/disk/l').createSync(leads(to));
        expect(await aside().take(), isTrue);
        expect((at('disk/l'), at('disk/${aside().aside}')), (null, link));
        expect(await aside().putBack(), isNull);
        expect((at('disk/l'), at('disk/${aside().aside}')), (link, null));
        await aside().take();
        // Something else has come, which nobody was asked about.
        Link('$root/disk/l').createSync('other');
        expect(await aside().putBack(), contains('is now called'));
        expect(at('disk/l'), '-> other');
        expect(await aside().putBack(asLink: true), isNull);
        expect((at('disk/l'), at('disk/${aside().aside}')), ('-> other', null));
        expect(tree('disk/target'), whole);
        clean(['disk/l']);
      }
    }, skip: needsLinks);

    test(
      'a link stays when it would have to be sent',
      () async {
        final shm = Directory('/dev/shm');
        if (!shm.existsSync() ||
            shm.statSync().type != FileSystemEntityType.directory) {
          return markTestSkipped('There is no second disk here.');
        }
        final far = shm.createTempSync('airclone-linked');
        addTearDown(() => far.deleteSync(recursive: true));
        if (await diskIdentity(far.path) case final id?
            when id.split(':').first ==
                (await diskIdentity(root))?.split(':').first) {
          return markTestSkipped('That is the same disk.');
        }
        final second = Remote(
          name: 's',
          type: 'local',
          fs: '${far.path}/',
          isLocal: true,
        );
        for (final MapEntry(key: kind, value: to) in kinds.entries) {
          for (final replaces in [false, true]) {
            Link('$root/disk/l').createSync(leads(to));
            if (replaces) File('${far.path}/l').writeAsStringSync('old');
            final job = await send(
              'l',
              second,
              'l',
              move: true,
              replaces: replaces,
            );
            expect(job.status, JobStatus.failed, reason: kind);
            expect(
              job.error,
              allOf(
                contains('A link can only be moved within one disk.'),
                isNot(contains('max transfer')),
              ),
            );
            expect(at('disk/l'), '-> ${leads(to)}');
            expect(
              [for (final e in far.listSync()) e.path],
              [if (replaces) '${far.path}/l'],
              reason: kind,
            );
            if (replaces) {
              expect(File('${far.path}/l').readAsStringSync(), 'old');
              File('${far.path}/l').deleteSync();
            }
            clean(['disk/l']);
          }
        }
        // Nothing of that limit stays behind for what is sent next.
        expect(
          (await send('target/precious.txt', second, 'x')).status,
          JobStatus.success,
        );
      },
      skip: needsLinks,
      timeout: const Timeout.factor(4),
    );

    test(
      'no file replaces a link that nobody was asked about',
      () async {
        for (final MapEntry(key: kind, value: to) in kinds.entries) {
          for (final move in [false, true]) {
            File('$root/disk/mine').writeAsStringSync('mine');
            Link('$root/disk/l').createSync(leads(to));
            final job = await send('mine', disk, 'l', move: move);
            expect(job.status, JobStatus.failed, reason: kind);
            expect(job.error, contains('It was not replaced'));
            expect(at('disk/mine'), 'mine');
            expect(at('disk/l'), '-> ${leads(to)}');
            // With a yes it takes the place of the link, not of what it leads to.
            final yes = await send(
              'mine',
              disk,
              'l',
              move: move,
              replaces: true,
            );
            expect((yes.status, yes.error), (JobStatus.success, null));
            expect(at('disk/l'), 'mine');
            expect(tree('disk/target'), whole);
            expect(at('disk/target/precious.txt'), 'airclone');
            clean(['disk/mine', 'disk/l']);
            expect(tree('disk').where((p) => p.contains('airclone-')), isEmpty);
          }
        }
        // A file whose name only looks like that of a link is none.
        File('$root/disk/mine').writeAsStringSync('mine');
        File('$root/disk/l.rclonelink').writeAsStringSync('text');
        expect((await send('mine', disk, 'l')).status, JobStatus.success);
        expect(at('disk/l.rclonelink'), 'text');
      },
      skip: needsLinks,
      timeout: const Timeout.factor(4),
    );

    test(
      'a link is renamed as itself, and never over another one',
      () async {
        final ops = c.read(fileOpsProvider);
        for (final MapEntry(key: kind, value: to) in kinds.entries) {
          final link = '-> ${leads(to)}';
          Link('$root/disk/l').createSync(leads(to));
          await ops.rename(disk, 'l', 'new', isDir: kind == 'folder');
          expect((at('disk/l'), at('disk/new')), (null, link), reason: kind);
          expect(await ops.isThere(disk, '', 'new'), isTrue, reason: kind);
          File('$root/disk/mine').writeAsStringSync('mine');
          await expectLater(
            ops.rename(disk, 'mine', 'new'),
            throwsA(isA<RcloneException>()),
            reason: kind,
          );
          expect((at('disk/mine'), at('disk/new')), ('mine', link));
          await expectLater(
            ops.rename(disk, 'new', 'mine'),
            throwsA(isA<RcloneException>()),
            reason: kind,
          );
          expect((at('disk/mine'), at('disk/new')), ('mine', link));
          expect(tree('disk/target'), whole);
          clean(['disk/mine', 'disk/new']);
        }
      },
      skip: needsLinks,
      timeout: const Timeout.factor(4),
    );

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
      final far = await send('one.txt', other, 'up/far.txt', move: true);
      expect(far.status, JobStatus.failed);
      expect(far.error, contains('A link can only be moved within one disk'));
      expect(File('$root/other/far.txt').existsSync(), isFalse);
      expect(FileSystemEntity.isLinkSync('$root/disk/one.txt'), isTrue);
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

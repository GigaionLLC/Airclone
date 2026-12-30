/// Links on a real SFTP server with the real engine: what is deleted or moved is
/// the link, never the folder it leads to. Opt-in, see [_server].
library;

import 'dart:io';

import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/backup_prune.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/file_ops.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone/src/state/server_links.dart';
import 'package:airclone/src/state/transfer_options.dart';
import 'package:airclone/src/state/transfer_service.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// flutter_test's binding also defines `EnginePhase`; hide it so ours wins.
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

/// The name of a container with an SFTP server, from AIRCLONE_SFTP_DOCKER. The
/// account in it is made for this test:
///
///     docker run -d --name airclone-sftp -p 127.0.0.1::22 alpine:3 sh -c '
///       apk add --no-cache openssh && ssh-keygen -A &&
///       adduser -D test && echo test:airclone-test | chpasswd &&
///       echo "PasswordAuthentication yes" >> /etc/ssh/sshd_config &&
///       exec /usr/sbin/sshd -D -e'
///
/// Every test makes a folder of its own there and leaves it.
final _server = Platform.environment['AIRCLONE_SFTP_DOCKER'] ?? '';
final _exe = Platform.environment['AIRCLONE_RCLONE'] ?? '';

class _Ready extends EngineController {
  _Ready(this._client);
  final RcloneClient _client;
  @override
  EngineUi build() => EngineUi(phase: EnginePhase.ready, client: _client);
}

String _run(String script) {
  final done = Process.runSync('docker', ['exec', _server, 'sh', '-c', script]);
  if (done.exitCode != 0) throw StateError('${done.stderr}');
  return '${done.stdout}';
}

RcloneFile _entry(String name, {bool isDir = true}) =>
    RcloneFile(name: name, path: name, size: 0, isDir: isDir);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final skip = _server.isEmpty || _exe.isEmpty
      ? 'AIRCLONE_SFTP_DOCKER, AIRCLONE_RCLONE'
      : false;
  group('a real SFTP server', skip: skip, () {
    late Directory home;
    late String top;
    late HttpRcloneClient client;
    late ProviderContainer box;
    var count = 0;

    /// Everything below [path] on the server, links as links.
    Set<String> there(String path) => {
      for (final line in _run('cd /home/test/$top; find $path').split('\n'))
        if (line.isNotEmpty) line,
    };
    final real = {'real', 'real/keep.txt', 'real/sub', 'real/sub/deep.txt'};

    Future<void> start(String conf, [List<String> flags = const []]) async {
      client = HttpRcloneClient(
        instanceTag: 'sftplinks',
        rclonePath: _exe,
        configPath: conf,
        extraArgs: flags,
      );
      await client.start();
      box = ProviderContainer(
        overrides: [
          engineControllerProvider.overrideWith(() => _Ready(client)),
        ],
      );
    }

    setUp(() async {
      HttpOverrides.global = null; // The binding answers every call with 400.
      SharedPreferences.setMockInitialValues({});
      top = 't${DateTime.now().microsecondsSinceEpoch}-${count++}';
      _run('''
set -e
mkdir /home/test/$top; cd /home/test/$top
mkdir -p box/dir/nest box/dir/void box/plain/x real/sub other/dir empty
echo keep > real/keep.txt; echo deep > real/sub/deep.txt
echo a > box/dir/a.txt; echo n > box/dir/nest/n.txt; echo p > box/plain/x/p.txt
echo o > other/dir/o.txt
ln -s /home/test/$top/real box/toplink; ln -s ../../real box/dir/lnk
ln -s ../../real/keep.txt box/dir/filelnk; ln -s nowhere box/dir/broken
ln -s .. box/dir/up; ln -s ../../../real/sub box/dir/nest/in
ln -s ../empty box/emptylink
chown -hR test:test .
''');
      home = Directory.systemTemp.createTempSync('airclone-sftp');
      final conf = File('${home.path}/r.conf');
      final port = Process.runSync('docker', [
        'port',
        _server,
        '22',
      ]).stdout.toString().trim().split('\n').first.split(':').last.trim();
      final pass = Process.runSync(_exe, [
        'obscure',
        'airclone-test',
      ]).stdout.toString().trim();
      // rclone before 1.76 reads "none" as the name of a file. Without the
      // line it asks nothing about the host, which is what the newer one is
      // told here.
      final version = Process.runSync(_exe, ['version']).stdout.toString();
      final noHosts = version.startsWith('rclone v1.76')
          ? 'known_hosts_file = none\n'
          : '';
      conf.writeAsStringSync('''
[srv]
type = sftp
host = 127.0.0.1
port = $port
user = test
pass = $pass
$noHosts
[alias]
type = alias
remote = srv:$top/box

[crypt]
type = crypt
remote = srv:$top/box
password = $pass
filename_encryption = off
directory_name_encryption = false
suffix = none

[union]
type = union
upstreams = srv:$top/box srv:$top/other

[combine]
type = combine
upstreams = "one=srv:$top/box" "two=alias:"

[part]
type = combine
upstreams = "one=srv:$top/box" mixed=mixed:

[mixed]
type = union
upstreams = srv:$top/box mem:bucket

[mem]
type = memory

[names]
type = crypt
remote = union:
password = $pass

[chunker]
type = chunker
remote = srv:$top/box

[compress]
type = compress
remote = srv:$top/box

[hasher]
type = hasher
remote = srv:$top/box
hashes = md5
''');
      await start(conf.path);
    });
    tearDown(() async {
      box.dispose();
      await client.quit();
      if (home.existsSync()) home.deleteSync(recursive: true);
    });

    /// The same folder by all the ways that lead to it.
    final ways = <(Remote Function(), String)>[
      (() => const Remote(name: 'srv', type: 'sftp', fs: 'srv:'), 'box'),
      for (final (type, at) in [
        ('alias', ''),
        ('crypt', ''),
        ('union', ''),
        ('combine', 'one'),
        ('combine', 'two'),
        ('chunker', ''),
        ('compress', ''),
        ('hasher', ''),
      ])
        (() => Remote(name: type, type: type, fs: '$type:'), at),
    ];
    String on(Remote r, String at, String path) => [
      r.name == 'srv' ? top : '',
      at,
      path,
    ].where((p) => p.isNotEmpty).join('/');
    for (final (remote, at) in ways) {
      final r = remote();
      test(
        'a link goes, the folder it leads to stays: ${r.name} $at',
        () async {
          final ops = box.read(fileOpsProvider);
          await ops.deleteEntry(r, _entry('toplink'), on(r, at, ''));
          await ops.deleteEntry(r, _entry('emptylink'), on(r, at, ''));
          expect(there('real'), real);
          expect(there('empty'), {'empty'});
          expect(there('box -maxdepth 1'), {'box', 'box/dir', 'box/plain'});
        },
      );

      // A compress has no names for files that it did not write.
      test('and with the folder it is in: ${r.name} $at', () async {
        final ops = box.read(fileOpsProvider);
        Object? error;
        try {
          await ops.deleteEntry(r, _entry('dir'), on(r, at, ''));
        } catch (e) {
          error = e;
        }
        expect(there('real'), real);
        expect(there('empty'), {'empty'});
        expect(there('box/plain'), {
          'box/plain',
          'box/plain/x',
          'box/plain/x/p.txt',
        });
        if (r.name == 'compress') return;
        expect(error, isNull);
        expect(there('box -maxdepth 1'), {
          ...{'box', 'box/plain', 'box/toplink', 'box/emptylink'},
        });
      });
    }

    const srv = Remote(name: 'srv', type: 'sftp', fs: 'srv:');

    test('a folder in one half of a union, a link in the other', () async {
      _run('''
cd /home/test/$top
mkdir -p other/dir/lnk other/toplink; echo x > other/dir/lnk/x.txt
chown -R test other
''');
      const r = Remote(name: 'union', type: 'union', fs: 'union:');
      final ops = box.read(fileOpsProvider);
      await ops.deleteEntry(r, _entry('dir'), '');
      await ops.deleteEntry(r, _entry('toplink'), '');
      expect(there('real'), real);
      expect(there('other'), {'other'});
      expect(there('box -maxdepth 1'), {'box', 'box/emptylink', 'box/plain'});
    });

    test('names that are encrypted, on top of a union', () async {
      const r = Remote(name: 'names', type: 'crypt', fs: 'names:');
      final ops = box.read(fileOpsProvider);
      await ops.newFolder(r, '', 'in');
      await ops.newFolder(r, 'in', 'folder');
      final (all, folder) = (
        there('box -maxdepth 1').difference({
          ...{'box', 'box/dir', 'box/plain', 'box/toplink', 'box/emptylink'},
        }).single,
        there(
          'box -mindepth 2 -maxdepth 2',
        ).where((p) => !RegExp('^box/(dir|plain|toplink)').hasMatch(p)).single,
      );
      _run('''
cd /home/test/$top
mv "$folder" encrypted; ln -s ../../encrypted "$folder"; touch encrypted/a
''');
      expect(
        await ServerLinks(client).linkIn((fs: 'names:', path: '')),
        'in/folder',
      );
      await ops.deleteEntry(r, _entry('in'), '');
      expect(there('encrypted'), {'encrypted', 'encrypted/a'});
      expect(there('box -maxdepth 1'), isNot(contains(all)));
    });

    test('copies are looked for without links, behind anything', () async {
      for (final (remote, at) in ways) {
        final r = remote();
        // It shows only what it wrote.
        if (r.name == 'compress') continue;
        final listed = await RcApi(client).operations.list(
          await ServerLinks(client).without(r.fs),
          r.name == 'srv' ? '$top/box' : at,
          opt: const {'recurse': true, 'showHash': true},
        );
        expect(
          {
            for (final f in listed)
              if (!f.isDir) f.name,
          },
          {
            ...{'a.txt', 'n.txt', 'p.txt'},
            if (r.name == 'union') 'o.txt',
          },
          reason: r.fs,
        );
      }
    });

    test('links to files, and to nothing', () async {
      final ops = box.read(fileOpsProvider);
      for (final name in ['filelnk', 'broken']) {
        await ops.deleteEntry(srv, _entry(name, isDir: false), '$top/box/dir');
      }
      expect(there('real'), real);
      expect(there('box/dir -maxdepth 1'), {
        ...{'box/dir', 'box/dir/a.txt', 'box/dir/lnk', 'box/dir/nest'},
        ...{'box/dir/up', 'box/dir/void'},
      });
    });

    test('a link that may not be removed stops all of it', () async {
      _run('chown root:root /home/test/$top/box/dir/nest');
      await expectLater(
        box.read(fileOpsProvider).deleteEntry(srv, _entry('dir'), '$top/box'),
        throwsA(
          isA<RcloneException>().having(
            (e) => e.message,
            'message',
            contains('nest/in'),
          ),
        ),
      );
      expect(there('real'), real);
      expect(there('box/dir'), contains('box/dir/a.txt'));
      expect(there('box/dir'), contains('box/dir/nest/n.txt'));
    });

    test('a link is not renamed: the engine would move the folder', () async {
      final ops = box.read(fileOpsProvider);
      await expectLater(
        ops.rename(srv, '$top/box/toplink', 'other', isDir: true),
        throwsA(isA<RcloneException>()),
      );
      expect(there('real'), real);
      expect(there('box -maxdepth 1'), contains('box/toplink'));
      await ops.rename(srv, '$top/box/dir', 'dir2', isDir: true);
      expect(there('real'), real);
      expect(there('box/dir2'), contains('box/dir2/nest/in'));
    });

    Future<Job> ended() async {
      for (var i = 0; i < 600; i++) {
        final job = box.read(jobsControllerProvider).lastOrNull;
        if (job != null && job.isFinished) return job;
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      throw StateError('it does not end');
    }

    Future<Job> move(String from, Remote to, String path) async {
      await box
          .read(transferServiceProvider)
          .transfer(
            srcRemote: srv,
            srcPath: '$top/$from',
            dstRemote: to,
            dstPath: path,
            type: JobType.move,
          );
      return ended();
    }

    Remote disk() => Remote(
      name: 'disk',
      type: 'local',
      fs: '${home.path.replaceAll(r'\', '/')}/',
      isLocal: true,
    );

    for (final from in ['box/toplink', 'box/dir', 'box/dir/nest']) {
      test('moving $from away empties nothing', () async {
        final job = await move(from, disk(), 'moved');
        expect(there('real'), real);
        expect(job.status, JobStatus.failed);
        expect(job.error, contains('link'));
      });
    }

    test('a move on the server takes the links along', () async {
      final job = await move('box/dir', srv, '$top/box/there');
      expect(job.error, isNull);
      expect(there('real'), real);
      expect(there('box/there'), contains('box/there/nest/in'));
      expect(there('box -maxdepth 1'), isNot(contains('box/dir')));
    });

    test('but not into a folder that is there', () async {
      _run('cd /home/test/$top; mkdir box/there; chown test box/there');
      final job = await move('box/dir', srv, '$top/box/there');
      expect(there('real'), real);
      expect(there('box/dir'), contains('box/dir/a.txt'));
      expect(job.status, JobStatus.failed);
    });

    /// A folder with a link in it that a move file by file gets to the end of.
    void simple() => _run('''
cd /home/test/$top
mkdir box/simple; echo s > box/simple/s.txt; ln -s ../../real box/simple/lnk
chown -hR test:test box/simple
''');
    final kept = {'box/simple', 'box/simple/s.txt', 'box/simple/lnk'};
    final namesLink = throwsA(
      isA<RcloneException>().having((e) => e.message, 'why', contains('"lnk"')),
    );

    /// Without a link in it nothing has changed: it moves the files. The engine
    /// then leaves the old folder there, empty, and that is said.
    Future<void> moved(Remote r, String path) async {
      try {
        await box.read(fileOpsProvider).rename(r, path, 'new', isDir: true);
      } on RcloneException catch (e) {
        expect(e.message, contains('Not everything was moved'));
      }
      expect(there('box/new'), contains('box/new/x/p.txt'));
      expect(there('box/plain'), {'box/plain'});
    }

    // With any filter the engine renames nothing at once, but goes in.
    test('with a filter in the engine flags', () async {
      simple();
      box.dispose();
      await client.quit();
      await start('${home.path}/r.conf', ['--exclude', 'Thumbs.db']);
      final job = await move('box/simple', srv, '$top/box/there');
      expect(there('real'), real);
      expect(job.error, contains('"lnk"'));
      final ops = box.read(fileOpsProvider);
      await expectLater(
        ops.rename(srv, '$top/box/simple', 'new', isDir: true),
        namesLink,
      );
      expect(there('real'), real);
      expect(there('box/simple'), kept);
      expect(there('box -maxdepth 1'), isNot(contains('box/there')));
      await moved(srv, '$top/box/plain');
    });

    for (final (name, at) in [('mixed', ''), ('part', 'mixed/')]) {
      test('a rename that not all of $name can do at once', () async {
        simple();
        final r = Remote(name: name, type: name, fs: '$name:');
        final ops = box.read(fileOpsProvider);
        await expectLater(
          ops.rename(r, '${at}simple', 'new', isDir: true),
          namesLink,
        );
        expect(there('real'), real);
        expect(there('box/simple'), kept);
        await moved(r, '${at}plain');
      });
    }

    test('a rename takes the links along, behind the others too', () async {
      for (final (remote, at) in ways) {
        final r = remote();
        simple();
        await box
            .read(fileOpsProvider)
            .rename(r, on(r, at, 'simple'), 'new', isDir: true);
        expect(there('real'), real, reason: r.fs);
        expect(there('box/new'), contains('box/new/lnk'), reason: r.fs);
        _run('rm -r /home/test/$top/box/new');
      }
    }, timeout: const Timeout(Duration(minutes: 3)));

    Future<Job> task(TransferOptions options, String from, String to) async {
      await box
          .read(transferServiceProvider)
          .transferAdvancedRaw(
            srcFs: from,
            dstFs: to,
            srcLabel: 'from',
            dstLabel: 'to',
            options: options,
          );
      return ended();
    }

    test('a sync does not empty what is behind a link', () async {
      final from = Directory('${home.path}/from')..createSync();
      File('${from.path}/new.txt').writeAsStringSync('new');
      const sync = TransferOptions(mode: TransferMode.sync);
      final job = await task(sync, from.path, 'srv:$top/box/dir');
      expect(there('real'), real);
      expect(there('box/dir'), contains('box/dir/a.txt'));
      expect(job.status, JobStatus.failed);
      expect(job.error, contains('link'));
      box.read(jobsControllerProvider.notifier).clearFinished();
      // With the links left out it goes on.
      final left = await task(
        sync.copyWith(filters: ['- /lnk/**', '- /up/**', '- /nest/**']),
        from.path,
        'srv:$top/box/dir',
      );
      expect(left.error, isNull);
      expect(there('real'), real);
      expect(there('box/dir'), contains('box/dir/new.txt'));
      expect(there('box/dir'), isNot(contains('box/dir/a.txt')));
    });

    // The engine cannot look into it either, and deletes nothing in it.
    test('a folder that may not be read does not stop a sync', () async {
      _run('''
cd /home/test/$top
mkdir -p dst/lost+found dst/old/in; echo x > dst/lost+found/x; echo o > dst/old/o
chown -R test dst; chown root dst/lost+found; chmod 700 dst/lost+found
''');
      final from = Directory('${home.path}/from')..createSync();
      File('${from.path}/new.txt').writeAsStringSync('new');
      const sync = TransferOptions(mode: TransferMode.sync);
      final job = await task(sync, from.path, 'srv:$top/dst');
      expect(_run('ls /home/test/$top/dst'), contains('new.txt'));
      expect(job.error, isNot(contains('ListJSON')));
      // But a link next to it does.
      _run(
        'cd /home/test/$top; mkdir -p dst/old; ln -s ../../real dst/old/lnk',
      );
      File('${from.path}/more.txt').writeAsStringSync('more');
      box.read(jobsControllerProvider.notifier).clearFinished();
      final stopped = await task(sync, from.path, 'srv:$top/dst');
      expect(stopped.error, contains('"old/lnk" is a link'));
      expect(_run('ls /home/test/$top/dst'), isNot(contains('more.txt')));
      expect(there('real'), real);
      // And deleting the folder is still all or nothing.
      await expectLater(
        box.read(fileOpsProvider).deleteEntry(srv, _entry('dst'), top),
        throwsA(isA<RcloneException>()),
      );
      expect(_run('ls /home/test/$top/dst'), contains('new.txt'));
      expect(there('real'), real);
    });

    test('a move by a task empties nothing either', () async {
      const move = TransferOptions(mode: TransferMode.move);
      final job = await task(move, 'srv:$top/box/dir', '${home.path}/moved');
      expect(there('real'), real);
      expect(job.status, JobStatus.failed);
    });

    test('old versions behind a link are not cleaned up', () async {
      _run('''
cd /home/test/$top
touch real/sub/a.txt real/sub/a.replaced.txt box/dir/nest/b.txt
touch box/dir/nest/b.replaced.txt; chown -R test real box/dir/nest
''');
      final done = await box
          .read(backupPrunerProvider)
          .prune(
            fs: 'srv:$top/box/dir/nest',
            retentionDays: 0,
            includeUnstamped: true,
            now: DateTime.now().add(const Duration(days: 2)),
          );
      expect(done.error, isNull);
      expect(done.candidates.map((f) => f.path), ['b.replaced.txt']);
    });
  });
}

/// Links on a real SFTP server, where nothing says what is one: set
/// AIRCLONE_RCLONE, and AIRCLONE_SFTP_DOCKER to the container that
/// server_links_engine_test.dart describes, started with
/// `--tmpfs /small:size=1m,mode=1777` for the disk that is full.
library;

import 'dart:io';

import 'package:airclone/src/assistant/activity_log.dart';
import 'package:airclone/src/assistant/errors.dart';
import 'package:airclone/src/assistant/settings.dart';
import 'package:airclone/src/rclone/models/job.dart';
import 'package:airclone/src/state/jobs_controller.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'assistant_rig.dart';

final _server = Platform.environment['AIRCLONE_SFTP_DOCKER'] ?? '';
final _exe = Platform.environment['AIRCLONE_RCLONE'] ?? '';

String _done(String program, List<String> args) {
  final done = Process.runSync(program, args);
  if (done.exitCode != 0) throw StateError('${done.stderr}');
  return '${done.stdout}'.trim();
}

/// An engine with that server as `srv`, its folder [top]/box as `al`,
/// and a folder on a disk of 1 MiB as `full`.
Future<HttpRcloneClient> _start(String top) async {
  final home = Directory.systemTemp.createTempSync('airclone-sftp');
  addTearDown(() => home.deleteSync(recursive: true));
  final port = _done('docker', ['port', _server, '22']).split('\n').first;
  final conf = File('${home.path}/r.conf')
    ..writeAsStringSync('''
[srv]
type = sftp
host = 127.0.0.1
port = ${port.split(':').last}
user = test
pass = ${_done(_exe, ['obscure', 'airclone-test'])}

[al]
type = alias
remote = srv:$top/box

[full]
type = alias
remote = srv:/small/$top
''');
  final engine = HttpRcloneClient(
    instanceTag: 'assistantsftp',
    rclonePath: _exe,
    configPath: conf.path,
  );
  await engine.start();
  addTearDown(engine.quit);
  return engine;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    HttpOverrides.global = null;
    SharedPreferences.setMockInitialValues({});
  });
  final skip = _server.isEmpty || _exe.isEmpty
      ? 'AIRCLONE_SFTP_DOCKER, AIRCLONE_RCLONE'
      : false;

  test('no command follows a link on a server', skip: skip, () async {
    final top = 'a${DateTime.now().microsecondsSinceEpoch}';
    _done('docker', [
      'exec',
      _server,
      'sh',
      '-c',
      'mkdir -p /home/test/$top/box/sub /home/test/$top/real/deep && '
          'cd /home/test/$top && echo a > box/sub/a.txt && '
          'echo secret > real/deep/s.txt && ln -s ../real box/out && '
          'ln -s ../real/deep/s.txt box/file && chown -hR test:test .',
    ]);
    final engine = await _start(top);

    for (final (place, root) in [('srv', '$top/box'), ('al', '')]) {
      final rig = AssistantRig(engine);
      final id = await rig.allow(place, {Permission.look}, root: root);
      Future<Map<String, Object?>> ask(String command, [String path = '']) =>
          rig.ask(command, {
            'place': id,
            'path': path,
            if (command == 'search') 'query': 's.txt',
          });

      for (final path in ['out', 'out/deep', 'out/deep/s.txt', 'file']) {
        for (final command in ['list', 'details', 'folder_size', 'search']) {
          await expectLater(
            ask(command, path),
            refused(AssistantCode.linkOutside),
            reason: '$place $command $path',
          );
        }
      }
      // What is in it works, and what goes into folders leaves links alone.
      final sub = await ask('list', 'sub');
      expect((sub['entries']! as List).single['name'], 'a.txt');
      final size = await ask('folder_size');
      expect((size['files'], size['bytes']), (1, 2));
      expect((await ask('search'))['hits'], isEmpty);
      // Of a link there is only the name.
      final file = ((await ask('list'))['entries']! as List).singleWhere(
        (e) => (e as Map)['name'] == 'file',
      );
      expect((file['size'], file['modTime']), (-1, null));
    }
  });

  test('changes stay in their place on a server', skip: skip, () async {
    final top = 'c${DateTime.now().microsecondsSinceEpoch}';
    String sh(String script) => _done('docker', [
      'exec',
      _server,
      'sh',
      '-c',
      'cd /home/test/$top 2>/dev/null; $script',
    ]);
    sh(
      'mkdir -p /home/test/$top/box/sub /home/test/$top/box/in '
      '/home/test/$top/real /small/$top && cd /home/test/$top && '
      'echo a > box/sub/a.txt && echo b > box/b.txt && '
      'echo secret > real/s.txt && ln -s ../../real box/sub/out && '
      'ln -s ../real box/door && ln -s ../real/s.txt box/file && '
      'head -c 3000000 /dev/urandom > box/big && '
      'chown -hR test:test . && chown test /small/$top',
    );
    String all() => sh(
      r'find . -type f -exec cksum {} + | sort -k3; find . -type l | sort',
    );
    final engine = await _start(top);
    final rig = AssistantRig(engine);
    const everything = {...Permission.values};
    final id = await rig.allow('srv', everything, root: '$top/box');
    final small = await rig.allow('full', everything);
    Map<String, Object?> fromTo(String src, String dst, [String? to]) => {
      'srcPlace': id,
      'srcPath': src,
      'dstPlace': to ?? id,
      'dstPath': dst,
    };
    Future<Job> ended(Map<String, Object?> answer) async {
      for (var i = 0; i < 400; i++) {
        final job = rig.app
            .read(jobsControllerProvider)
            .singleWhere((j) => j.id == (answer['jobId']! as int) - 1);
        if (job.isFinished) return job;
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      throw StateError('it does not end');
    }

    final before = all();
    for (final (command, args) in [
      ('copy', fromTo('door', 'x')),
      ('copy', fromTo('file', 'x')),
      ('copy', fromTo('b.txt', 'door/x')),
      ('move', fromTo('door/s.txt', 'x')),
      ('move', fromTo('file', 'x')),
      ('rename', {'place': id, 'path': 'door', 'newName': 'x'}),
      ('new_folder', {'place': id, 'parent': 'door', 'name': 'x'}),
      // It would be written to what the link leads to.
      ('copy', fromTo('b.txt', 'file')),
    ]) {
      await expectLater(
        rig.ask(command, args),
        refused(AssistantCode.linkOutside),
        reason: '$command $args',
      );
    }
    expect(all(), before);

    // A copied folder comes without the links in it.
    final copied = await ended(await rig.ask('copy', fromTo('sub', 'in/sub')));
    expect(copied.status, JobStatus.success, reason: copied.error);
    expect(sh('find box/in'), 'box/in\nbox/in/sub\nbox/in/sub/a.txt');

    await rig.ask('new_folder', {'place': id, 'parent': 'in', 'name': 'n'});
    expect(
      await rig.ask('rename', {
        'place': id,
        'path': 'b.txt',
        'newName': 'B.txt',
      }),
      {'ok': true},
    );
    expect(
      sh('cat box/B.txt; ls -d box/in/n; cat real/s.txt'),
      'b\nbox/in/n\nsecret',
    );

    // What the link in a folder leads to stays when that folder goes.
    await expectLater(
      rig.ask('delete', {
        'place': id,
        'paths': ['door'],
      }),
      refused(AssistantCode.linkOutside),
    );
    final gone = await rig.askAllowed(
      'delete',
      {
        'place': id,
        'paths': ['sub', 'in/n', 'B.txt'],
      },
      meanwhile: (q) {
        expect(q.title, 'Delete 3 items for good?');
        expect(q.about.first, 'Folder with 1 file, 2 B');
      },
    );
    expect(gone['report'], containsPair('deleted', 3));
    expect(sh('ls box; cat real/s.txt'), 'big\ndoor\nfile\nin\nsecret');

    // The disk is full: nothing half stays, and the source is still there.
    final full = await rig.ask('move', fromTo('big', 'big', small));
    expect((await ended(full)).status, JobStatus.failed);
    expect(sh('ls /small/$top; wc -c < box/big'), '3000000');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final row = (await rig.log.changes()).first;
    expect((row.outcome, row.error), (Outcome.failed, 'engine'));
    expect(sh('ls -a . box box/in | grep airclone-check || true'), '');
  });
}

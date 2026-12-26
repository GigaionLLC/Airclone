/// Links on a real SFTP server, where nothing says what is one: set
/// AIRCLONE_RCLONE, and AIRCLONE_SFTP_DOCKER to the container that
/// server_links_engine_test.dart describes.
library;

import 'dart:io';

import 'package:airclone/src/assistant/errors.dart';
import 'package:airclone/src/assistant/settings.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_test/flutter_test.dart';

import 'assistant_rig.dart';

final _server = Platform.environment['AIRCLONE_SFTP_DOCKER'] ?? '';
final _exe = Platform.environment['AIRCLONE_RCLONE'] ?? '';

String _done(String program, List<String> args) {
  final done = Process.runSync(program, args);
  if (done.exitCode != 0) throw StateError('${done.stderr}');
  return '${done.stdout}'.trim();
}

void main() {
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
''');
    final engine = HttpRcloneClient(
      instanceTag: 'assistantsftp',
      rclonePath: _exe,
      configPath: conf.path,
    );
    await engine.start();
    addTearDown(engine.quit);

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
}

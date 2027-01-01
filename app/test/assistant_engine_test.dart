/// Paths, links and sign-ins with the real engine: set AIRCLONE_RCLONE to an
/// rclone executable. It has a config of its own.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:airclone/src/assistant/errors.dart';
import 'package:airclone/src/assistant/settings.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_test/flutter_test.dart';

import 'assistant_rig.dart';

final _exe = Platform.environment['AIRCLONE_RCLONE'] ?? '';

void main() {
  group('the real engine', skip: _exe.isEmpty ? 'AIRCLONE_RCLONE' : false, () {
    late Directory disk;
    late HttpRcloneClient engine;
    late AssistantRig rig;

    void put(String path, [String text = 'x']) => File('${disk.path}/$path')
      ..createSync(recursive: true)
      ..writeAsStringSync(text);
    void link(String path, String to) =>
        Link('${disk.path}/$path')..createSync(to, recursive: true);

    /// Names in the folder [path] of [place].
    Future<List<Object?>> names(String place, [String path = '']) async => [
      for (final e
          in (await rig.ask('list', {'place': place, 'path': path}))['entries']
              as List)
        (e as Map)['name'],
    ];

    setUp(() async {
      HttpOverrides.global = null;
      disk = Directory(
        Directory.systemTemp
            .createTempSync('airclone-disk')
            .resolveSymbolicLinksSync(),
      );
      addTearDown(() => disk.deleteSync(recursive: true));
      put('shared/a.txt', 'hello');
      put('shared/sub/b.txt', 'bb');
      put('private/secret.txt', 'top secret text');
      put('private/deep/more.txt', 'more');
      link('shared/out', '../private');
      link('shared/outfile', '../private/secret.txt');
      link('shared/in', 'sub');
      link('shared/nowhere', 'gone');
      // It refuses, and repeats what it was sent.
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((r) {
        r.response
          ..statusCode = 403
          ..write('no: hunter2 somebody@example.com ${disk.path}');
        unawaited(r.response.close());
      });
      final conf = File('${disk.path}/r.conf')
        ..writeAsStringSync('''
[al]
type = alias
remote = ${disk.path}/shared

[both]
type = combine
upstreams = "one=${disk.path}/shared" two=${disk.path}/private/deep

[joined]
type = union
upstreams = ${disk.path}/shared ${disk.path}/private/deep

[loc]
type = local

[secret]
type = crypt
remote = ${disk.path}/crypt
password = ${_obscured('p1')}
filename_encryption = off
directory_name_encryption = false

[web]
type = webdav
url = http://user:hunter2@127.0.0.1:${server.port}/dav
user = somebody@example.com
pass = ${_obscured('hunter2')}
''');
      engine = HttpRcloneClient(
        instanceTag: 'assistanttest',
        rclonePath: _exe,
        configPath: conf.path,
      );
      await engine.start();
      addTearDown(engine.quit);
      rig = AssistantRig(engine, local: [folderAt('${disk.path}/shared')]);
    });

    const look = {Permission.look};

    test('a folder of a place is ticked from a terminal', () async {
      Future<List<Object?>> change(
        String action,
        String place, [
        String? path,
      ]) async =>
          (await rig.core.changeSettings(terminal, action, {
                'place': place,
                'path': ?path,
                if (action == 'mcp.allow') 'permissions': ['look'],
              })).data['places']!
              as List;

      for (final (place, path, code) in [
        ('Folder', '../private', AssistantCode.pathOutside),
        ('Folder', 'out', AssistantCode.linkOutside),
        ('Folder', 'none', AssistantCode.notFound),
        ('Folder', 'a.txt', AssistantCode.notFound),
        ('Other', 'sub', AssistantCode.notFound),
      ]) {
        await expectLater(
          change('mcp.allow', place, path),
          refused(code),
          reason: '$place $path',
        );
      }
      final now = (await change('mcp.allow', 'Folder', 'sub')).single! as Map;
      expect(now['name'], 'Folder:sub');
      expect(await names(now['id'] as String), ['b.txt']);
      expect(await change('mcp.deny', 'Folder:sub'), isEmpty);
    });

    for (final place in ['Folder', 'al']) {
      test('$place: looks at what is in it, and at nothing else', () async {
        final id = await rig.allow(place, look);
        expect(await names(id), containsAll(['a.txt', 'sub']));
        expect(await names(id, 'sub'), ['b.txt']);
        for (final path in [
          '..',
          '../private',
          'sub/../../private',
          '/etc',
          'sub//b.txt',
          'sub/',
          './sub',
          disk.path,
        ]) {
          await expectLater(
            rig.ask('list', {'place': id, 'path': path}),
            refused(AssistantCode.pathOutside),
            reason: path,
          );
        }
        await expectLater(
          rig.ask('list', {'place': id, 'path': 'none'}),
          refused(AssistantCode.notFound),
        );
      });

      test('$place: no command goes through a link out of it', () async {
        final id = await rig.allow(place, look);
        for (final path in ['out', 'out/deep', 'out/secret.txt', 'outfile']) {
          for (final (command, more) in [
            ('list', const <String, Object?>{}),
            ('details', const <String, Object?>{}),
            ('folder_size', const <String, Object?>{}),
            ('search', const {'query': 'txt'}),
          ]) {
            await expectLater(
              rig.ask(command, {'place': id, 'path': path, ...more}),
              refused(AssistantCode.linkOutside),
              reason: '$command $path',
            );
          }
        }
        // One that stays in it is fine.
        expect(await names(id, 'in'), ['b.txt']);
      });

      test('$place: what goes into folders leaves links alone', () async {
        final id = await rig.allow(place, look);
        final size = await rig.ask('folder_size', {'place': id, 'path': ''});
        expect(size, {'files': 2, 'bytes': 7, 'sizeless': 0, 'complete': true});
        final found = await rig.ask('search', {
          'place': id,
          'path': '',
          'query': 'txt',
        });
        expect([
          for (final h in found['hits']! as List) (h as Map)['path'],
        ], unorderedEquals(['a.txt', 'sub/b.txt']));
      });
    }

    test('of a link only its name is told', () async {
      final id = await rig.allow('Folder', look);
      final all = await rig.ask('list', {'place': id, 'path': ''});
      final row = (all['entries']! as List).cast<Map>().singleWhere(
        (e) => e['name'] == 'outfile',
      );
      expect(row['size'], -1);
      expect(row['modTime'], null);
    });

    test('links behind a crypt and a combine are not followed', () async {
      put('crypt/plain/f.bin', 'not really encrypted');
      link('crypt/out', '../private');
      link('crypt/plain/up', '../../private');
      final secret = await rig.allow('secret', look);
      for (final path in ['out', 'plain/up', 'out/deep']) {
        await expectLater(
          rig.ask('list', {'place': secret, 'path': path}),
          throwsA(isA<AssistantError>()),
          reason: path,
        );
      }
      expect(await names(secret), ['plain']);
      final both = await rig.allow('both', look);
      expect(await names(both), ['one', 'two']);
      expect(await names(both, 'one'), containsAll(['a.txt', 'sub']));
      await expectLater(
        rig.ask('list', {'place': both, 'path': 'one/out'}),
        throwsA(isA<AssistantError>()),
      );
      final joined = await rig.allow('joined', look);
      expect(await names(joined), containsAll(['a.txt', 'more.txt', 'sub']));
      for (final path in ['out', 'out/secret.txt', 'outfile']) {
        await expectLater(
          rig.ask('details', {'place': joined, 'path': path}),
          throwsA(isA<AssistantError>()),
          reason: path,
        );
      }
      // Told to go into links, the engine would do it here as well.
      rig.followsLinks = true;
      await expectLater(
        rig.ask('list', {'place': both, 'path': 'one'}),
        refused(AssistantCode.engine),
      );
    });

    test('a folder in a remote is the top of the place', () async {
      final id = await rig.allow('al', look, root: 'sub');
      expect(await names(id), ['b.txt']);
      final all = await rig.ask('details', {'place': id, 'path': 'b.txt'});
      expect(all['path'], 'b.txt');
      await expectLater(
        rig.ask('details', {'place': id, 'path': 'a.txt'}),
        refused(AssistantCode.notFound),
      );
    });

    for (final (place, root, code) in [
      ('al', 'sub', AssistantCode.linkOutside),
      ('both', 'one/sub', AssistantCode.notFound),
    ]) {
      test('$place: a shared folder that became a link is not used', () async {
        final id = await rig.allow(place, look, root: root);
        expect(await names(id), ['b.txt']);
        Directory('${disk.path}/shared/sub').renameSync('${disk.path}/old');
        link('shared/sub', '../private');
        for (final (command, path) in [
          ('list', ''),
          ('list', 'deep'),
          ('details', 'secret.txt'),
          ('folder_size', ''),
        ]) {
          await expectLater(
            rig.ask(command, {'place': id, 'path': path}),
            refused(code),
            reason: '$command $path',
          );
        }
      });
    }

    test('reads text, and nothing else', () async {
      const read = {Permission.read};
      put('shared/a]b/f.txt', 'right');
      put('shared/a/b/]f.txt', 'wrong');
      File('${disk.path}/shared/pic').writeAsBytesSync([0x89, 0x50, 0, 1]);
      File('${disk.path}/shared/old').writeAsBytesSync([0x63, 0xe9]);
      File('${disk.path}/shared/wide').writeAsBytesSync([0xff, 0xfe, 0x41, 0]);
      put('shared/none', '');
      link('shared/same', 'a.txt');
      expect(
        Process.runSync('mkfifo', ['${disk.path}/shared/pipe']).exitCode,
        0,
      );
      Future<Object?> text(String place, String path) async => (await rig
          .ask('read_file', {'place': place, 'path': path})
          .timeout(const Duration(seconds: 10)))['text'];

      final folder = await rig.allow('Folder', read);
      expect(await text(folder, 'a.txt'), 'hello');
      expect(await text(folder, 'a]b/f.txt'), 'right');
      expect(await text(folder, 'same'), 'hello');
      expect(await text(folder, 'old'), 'c\u00e9');
      expect(await text(folder, 'wide'), 'A');
      expect(await text(folder, 'none'), '');
      final alias = await rig.allow('al', read);
      expect(await text(alias, 'sub/b.txt'), 'bb');
      Process.runSync(_exe, [
        ...['--config', '${disk.path}/r.conf', 'copyto'],
        ...['${disk.path}/shared/a.txt', 'secret:deep/a.txt'],
      ]);
      final secret = await rig.allow('secret', read);
      expect(await text(secret, 'deep/a.txt'), 'hello');

      for (final place in [folder, alias]) {
        for (final (path, code) in [
          ('outfile', AssistantCode.linkOutside),
          ('out/secret.txt', AssistantCode.linkOutside),
          ('../private/secret.txt', AssistantCode.pathOutside),
          ('pipe', AssistantCode.notFound),
          ('nothing', AssistantCode.notFound),
          ('pic', AssistantCode.notText),
          ('sub', AssistantCode.notText),
          ('', AssistantCode.notText),
        ]) {
          await expectLater(text(place, path), refused(code), reason: path);
        }
      }
      rig.local = [folderAt('/dev', 'Dev')];
      final dev = await rig.allow('Dev', read);
      await expectLater(text(dev, 'zero'), refused(AssistantCode.notFound));
      expect(rig.log.file.readAsStringSync(), isNot(contains('hello')));
    }, skip: Platform.isWindows ? 'mkfifo' : null);

    test('odd names work as they are listed', () async {
      const odd = [
        r'back\slash',
        'co:lon',
        'dot.',
        'space ',
        'CON',
        'a,b:c=d',
        ':local:',
        '-x',
        '*.txt',
        '{a,b}',
        'line\nend',
        'ümläut',
      ];
      for (final name in odd) {
        put('shared/odd/$name/$name', '12345');
      }
      final id = await rig.allow('Folder', look);
      final listed = (await names(id, 'odd')).cast<String>();
      // The engine has a sign of its own for the end of a line.
      expect(
        listed,
        unorderedEquals([for (final n in odd) n.replaceAll('\n', '␊')]),
      );
      for (final name in listed) {
        expect(await names(id, 'odd/$name'), [name]);
        final one = await rig.ask('details', {
          'place': id,
          'path': 'odd/$name/$name',
        });
        expect(one['size'], 5, reason: name);
        final size = await rig.ask('folder_size', {
          'place': id,
          'path': 'odd/$name',
        });
        expect((size['files'], size['bytes']), (1, 5), reason: name);
      }
    }, skip: Platform.isWindows ? 'Windows has no such names' : null);

    test('pages go on where the last one ended', () async {
      for (var i = 0; i < 7; i++) {
        put('shared/many/f$i');
      }
      final id = await rig.allow('Folder', look);
      final got = <Object?>[];
      String? cursor;
      do {
        final page = await rig.core.call(assistant, 'list', {
          'place': id,
          'path': 'many',
          'limit': 3,
          'cursor': ?cursor,
        });
        got.addAll([for (final e in page.data['entries']! as List) e['name']]);
        cursor = page.cursor;
        expect(page.truncated, cursor != null);
      } while (cursor != null);
      expect(got, [for (var i = 0; i < 7; i++) 'f$i']);
    });

    test('no sign-in, address or path of this computer gets out', () async {
      await rig.cliOn();
      final said = <String>[];
      Future<void> hear(String command, Map<String, Object?> args) async {
        try {
          said.add(jsonEncode(await rig.ask(command, args, by: terminal)));
        } on AssistantError catch (e) {
          said.add('${e.code.wire} ${e.message} $e');
        }
      }

      await hear('places', const {});
      for (final p in ['web', 'secret', 'al', 'Folder', 'loc']) {
        for (final path in ['', 'nothing', 'a.txt', '../x']) {
          await hear('list', {'place': p, 'path': path});
          await hear('details', {'place': p, 'path': path});
        }
      }
      said.add(rig.log.file.readAsStringSync());
      final all = said.join('\n');
      expect(all, contains('"web"'));
      for (final hidden in [
        'hunter2',
        'somebody@example.com',
        '127.0.0.1',
        disk.path,
        rig.home.path,
        'RcloneException',
      ]) {
        expect(all, isNot(contains(hidden)));
      }
    }, timeout: const Timeout(Duration(minutes: 3)));

    test('a folder that was replaced is paused', () async {
      final id = await rig.allow('Folder', look);
      expect(await names(id), isNotEmpty);
      Directory('${disk.path}/shared').renameSync('${disk.path}/before');
      link('shared', 'private');
      await expectLater(names(id), refused(AssistantCode.notAllowedPlace));
      Link('${disk.path}/shared').deleteSync();
      Directory('${disk.path}/before').renameSync('${disk.path}/shared');
      expect(await names(id), isNotEmpty);
    });
  });
}

String _obscured(String text) =>
    '${Process.runSync(_exe, ['obscure', text]).stdout}'.trim();

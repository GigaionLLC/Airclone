/// Quick Connect with the real engine and real servers: rclone can also be a
/// server, on this computer only. Runs where AIRCLONE_RCLONE names a program, as
/// in CI.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/quick/quick_client.dart';
import 'package:airclone/src/state/quick/quick_connections.dart';
import 'package:airclone/src/state/quick/quick_login.dart';
import 'package:airclone/src/state/remotes_provider.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// flutter_test's binding also defines `EnginePhase`; hide it so ours wins.
import 'package:flutter_test/flutter_test.dart' hide EnginePhase;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/quick_rig.dart' show Asked, QuickEngineController;

final _exe = Platform.environment['AIRCLONE_RCLONE'] ?? '';

/// With signs that have a meaning in a connection string.
const _password = "Marker,Pa'55:=x\"y";

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('real servers', skip: _exe.isEmpty ? 'AIRCLONE_RCLONE' : false, () {
    late Directory home;
    late File conf;
    late HttpRcloneClient engine;
    late ProviderContainer box;
    final servers = <Process>[];

    setUp(() async {
      HttpOverrides.global = null; // The binding answers every call with 400.
      SharedPreferences.setMockInitialValues({});
      home = await Directory.systemTemp.createTemp('airclone-quick-test-');
      final files = Directory('${home.path}/files/Photos')
        ..createSync(recursive: true);
      File('${files.path}/one.txt').writeAsStringSync('hello');
      Directory('${home.path}/here').createSync();
      conf = File('${home.path}/rclone.conf')..writeAsStringSync('');
      engine = HttpRcloneClient(
        instanceTag: 'quicktest',
        rclonePath: _exe,
        configPath: conf.path,
      );
      await engine.start();
      box = ProviderContainer(
        overrides: [
          engineControllerProvider.overrideWith(
            () => QuickEngineController(engine),
          ),
        ],
      );
    });

    tearDown(() async {
      final client = box.read(engineControllerProvider).client!;
      await (client as QuickClient).closeFiles();
      box.dispose();
      await engine.quit();
      for (final s in servers) {
        s.kill();
        await s.exitCode;
      }
      servers.clear();
      await home.delete(recursive: true);
    });

    /// Starts `rclone serve [kind]` and gives its port.
    Future<int> serve(String kind, [List<String> more = const []]) async {
      final free = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = free.port;
      await free.close();
      final server = await Process.start(
        _exe,
        [
          'serve',
          kind,
          '${home.path}/files',
          '--addr',
          '127.0.0.1:$port',
          '--config',
          conf.path,
          if (kind != 's3') ...['--user', 'anna', '--pass', _password],
          ...more,
        ],
        environment: {'XDG_CACHE_HOME': '${home.path}/cache'},
      );
      servers.add(server);
      unawaited(server.stdout.drain<void>());
      unawaited(server.stderr.drain<void>());
      for (var i = 0; i < 100; i++) {
        try {
          (await Socket.connect('127.0.0.1', port)).destroy();
          return port;
        } on SocketException {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
      }
      throw StateError('rclone serve $kind did not start');
    }

    Future<QuickConnection> open(QuickLogin login, Asked asked) => box
        .read(quickActionsProvider)
        .connect(login, ask: asked.call, attempt: QuickAttempt());

    /// Lists, copies here, previews, and looks for the password.
    Future<void> useIt(QuickConnection c, String folder) async {
      final client = box.read(engineControllerProvider).client!;
      final list = await client.rpc('operations/list', {
        'fs': c.remote.fs,
        'remote': folder,
      });
      expect([for (final f in list['list'] as List) f['Name']], ['one.txt']);
      await client.rpc('operations/copyfile', {
        'srcFs': c.remote.fs,
        'srcRemote': '$folder/one.txt',
        'dstFs': '${home.path}/here',
        'dstRemote': 'one.txt',
      });
      expect(File('${home.path}/here/one.txt').readAsStringSync(), 'hello');
      final at = client.objectRef(c.remote.fs, '$folder/one.txt');
      final web = HttpClient();
      final ask = await web.getUrl(Uri.parse(at.url));
      at.headers.forEach(ask.headers.set);
      final answer = await ask.close();
      expect(await utf8.decodeStream(answer), 'hello');
      web.close();
      expect(conf.readAsStringSync(), isNot(contains('anna')));
      final moved = await client.rpc('core/transferred');
      expect('$moved', isNot(contains('pass=')));
    }

    test('SFTP: the key is asked for, and another server is refused', () async {
      final port = await serve('sftp');
      final asked = Asked();
      final login = QuickLogin(
        server: '127.0.0.1',
        port: port,
        user: 'anna',
        password: _password,
      );
      final c = await open(login, asked);
      expect(asked.questions, [QuickQuestion.newServer]);
      expect(asked.prints.single, startsWith('SHA256:'));
      await useIt(c, 'Photos');

      await expectLater(
        open(login.copyWith(password: 'wrong'), Asked()),
        throwsA(
          isA<QuickFailure>()
              .having((f) => f.wrongLogin, 'wrong login', isTrue)
              .having((f) => f.details, 'details', isNot(contains('pass='))),
        ),
      );

      // Saved, rclone opens it by itself, and still only this one.
      expect(await box.read(quickActionsProvider).save(c, 'home server'), null);
      final saved = await engine.rpc('operations/list', {
        'fs': 'home server:',
        'remote': 'Photos',
      });
      expect(saved['list'], hasLength(1));
      expect(conf.readAsStringSync(), contains('host_keys'));
      expect(conf.readAsStringSync(), isNot(contains(_password)));
      box.invalidate(remotesProvider);
      expect(
        (await box.read(remotesProvider.future)).map((r) => r.name),
        contains('home server'),
      );
    });

    test('FTP: says that it is not private', () async {
      final asked = Asked();
      final c = await open(
        QuickLogin(
          kind: QuickKind.ftp,
          server: '127.0.0.1',
          port: await serve('ftp'),
          user: 'anna',
          password: _password,
        ),
        asked,
      );
      expect(asked.questions, [QuickQuestion.notPrivate]);
      await useIt(c, 'Photos');
    });

    test('WebDAV', () async {
      final asked = Asked();
      final c = await open(
        QuickLogin(
          kind: QuickKind.webdav,
          server: 'http://127.0.0.1:${await serve('webdav')}',
          user: 'anna',
          password: _password,
        ),
        asked,
      );
      expect(asked.questions, [QuickQuestion.notPrivate]);
      await useIt(c, 'Photos');
    });

    test('S3', () async {
      final port = await serve('s3', ['--auth-key', 'anna-id,anna-secret']);
      final login = QuickLogin(
        kind: QuickKind.s3,
        server: 'http://127.0.0.1:$port',
        user: 'anna-id',
        password: 'anna-secret',
      );
      final c = await open(login, Asked());
      await useIt(c, 'Photos');
      await expectLater(
        open(login.copyWith(password: 'wrong-secret'), Asked()),
        throwsA(
          isA<QuickFailure>().having(
            (f) => f.details,
            'details',
            isNot(contains('wrong-secret')),
          ),
        ),
      );
    });

    test('nobody there', () async {
      final log = <String?>[];
      final before = debugPrint;
      debugPrint = (m, {wrapWidth}) => log.add(m);
      addTearDown(() => debugPrint = before);
      await expectLater(
        open(
          const QuickLogin(
            server: '127.0.0.1',
            port: 1,
            user: 'anna',
            password: _password,
          ),
          Asked(),
        ),
        throwsA(
          isA<QuickFailure>().having((f) => f.wrongServer, 'server', isTrue),
        ),
      );
      expect('$log', isNot(contains('Marker')));
    });
  });
}

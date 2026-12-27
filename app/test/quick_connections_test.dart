import 'dart:async';
import 'dart:io';

import 'package:airclone/src/rclone/models/remote.dart';
import 'package:airclone/src/state/browser_controller.dart';
import 'package:airclone/src/state/engine_controller.dart';
import 'package:airclone/src/state/quick/quick_client.dart';
import 'package:airclone/src/state/quick/quick_connections.dart';
import 'package:airclone/src/state/quick/quick_login.dart';
import 'package:airclone/src/state/remotes_provider.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/quick_rig.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late QuickEngine engine;
  late FakeChecks checks;
  late ProviderContainer box;
  QuickConnections all() => box.read(quickActionsProvider);

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    engine = QuickEngine();
    checks = FakeChecks();
    box = ProviderContainer(overrides: quickOverrides(engine, checks));
    addTearDown(box.dispose);
    // An open server has a temp folder for its files: let go of it first.
    addTearDown(() async {
      final client = box.read(engineControllerProvider).client;
      if (client is QuickClient) await client.closeFiles();
    });
  });

  Future<QuickConnection> open([
    QuickLogin login = kQuickLogin,
    Asked? asked,
  ]) => all().connect(
    login,
    ask: (asked ?? Asked()).call,
    attempt: QuickAttempt(),
  );

  Matcher failsWith(String title) =>
      throwsA(isA<QuickFailure>().having((f) => f.title, 'title', title));

  group('the names of servers', () {
    test('values are quoted, whatever is in them', () {
      expect(
        connectionString('sftp', {
          'user': "o'neil,ssh=calc",
          'pass': r'a"b:c\d',
        }),
        r":sftp,user='o''neil,ssh=calc',pass='a"
        '"'
        r"b:c\d'",
      );
    });

    test('are replaced only where a remote is meant', () {
      final t = QuickTable()..put('anna@home', 'sftp', {'host': 'h'});
      final to =
          t.toEngine({
                'fs': 'anna@home:',
                'remote': 'anna@home:not a remote',
                'srcFs': 'anna@home:/top',
                'dstFs': 'other:x',
                '_config': {'BackupDir': 'anna@home:old', 'Suffix': 'x'},
                'inputs': [
                  {'fs': 'anna@home:', 'command': 'x'},
                ],
              })!
              as Map;
      expect(to['fs'], ":sftp,host='h':");
      expect(to['remote'], 'anna@home:not a remote');
      expect(to['srcFs'], ":sftp,host='h':/top");
      expect(to['dstFs'], 'other:x');
      expect(to['_config'], {'BackupDir': ":sftp,host='h':old", 'Suffix': 'x'});
      expect(((to['inputs'] as List).single as Map)['fs'], ":sftp,host='h':");
      expect(t.swapped('anna@home2:'), 'anna@home2:');
    });

    test('come back in answers, and logins do not', () {
      final t = QuickTable()
        ..put(
          'anna@home',
          'sftp',
          {'host': 'h', 'pass': 'secret-1'},
          secrets: ['secret-1'],
        )
        ..learn(':sftp{1OUF8}', 'anna@home');
      expect(
        t.fromEngine({
          'fs': ":sftp,host='h',pass='secret-1':dir",
          'group': [':sftp{1OUF8}:dir', ':sftp{zzzzz}:dir'],
          'error': 'bad secret-1',
        }),
        {
          'fs': 'anna@home:dir',
          'group': ['anna@home:dir', ':sftp{zzzzz}:dir'],
          'error': 'bad •••',
        },
      );
      t.remove('anna@home');
      expect(t.clean('secret-1 :sftp{1OUF8}:'), '••• anna@home:');
    });
  });

  test('a new server asks once, and its key is given to rclone', () async {
    final first = Asked();
    final c = await open(kQuickLogin, first);
    expect(first.questions, [QuickQuestion.newServer]);
    expect(first.prints, [kHostKey.fingerprint]);
    expect(c.name, 'anna@files.example.com$kTemporaryMark');
    expect(c.remote.temporary, isTrue);
    expect(
      engine.listed.last,
      ":sftp,host='files.example.com',port='22',user='anna',"
      "host_keys='${kHostKey.line}',pass='OBSCURED-MARKER':|",
    );
    expect((await box.read(remotesProvider.future)).first.name, c.name);

    final again = Asked();
    final second = await open(kQuickLogin, again);
    expect(again.questions, isEmpty);
    expect(
      second.name.replaceAll(kTemporaryMark, '|'),
      'anna@files.example.com 2||',
    );

    checks.key = hostKey('ssh-rsa', 'two');
    final other = Asked(false);
    await expectLater(open(kQuickLogin, other), throwsA(isA<QuickStopped>()));
    expect(other.questions, [QuickQuestion.otherKey]);
  });

  test('without a yes nothing of the login leaves the app', () async {
    await expectLater(
      open(kQuickLogin, Asked(false)),
      throwsA(isA<QuickStopped>()),
    );
    expect(engine.sent('core/obscure'), isEmpty);
    expect(engine.listed, isEmpty);
    expect(box.read(quickConnectionsProvider), isEmpty);
    expect(box.read(quickRecentProvider), isEmpty);

    checks.key = null;
    final asked = Asked(false);
    await expectLater(open(kQuickLogin, asked), throwsA(isA<QuickStopped>()));
    expect(asked.questions, [QuickQuestion.noKey]);
  });

  test('FTP is encrypted when the server can, and asks when not', () async {
    const ftp = QuickLogin(
      kind: QuickKind.ftp,
      server: 'ftp.example.com',
      user: 'anna',
      password: kMarker,
    );
    final quiet = Asked();
    await open(ftp, quiet);
    expect(quiet.questions, isEmpty);
    expect(engine.listed.last, contains("explicit_tls='true'"));

    checks.encrypts = false;
    final plain = Asked();
    await open(ftp, plain);
    expect(plain.questions, [QuickQuestion.notPrivate]);
    expect(engine.listed.last, isNot(contains('tls')));

    checks.encrypts = true;
    engine.refuse = (fs, _) => fs.contains('no_check_certificate')
        ? null
        : 'tls: failed to verify certificate: x509: unknown authority';
    final home = Asked();
    await open(ftp, home);
    expect(home.questions, [QuickQuestion.noProof]);
    expect(engine.listed.last, contains("no_check_certificate='true'"));
  });

  test('an open web address asks first', () async {
    final asked = Asked(false);
    await expectLater(
      open(
        const QuickLogin(
          kind: QuickKind.webdav,
          server: 'http://a.example/dav',
          user: 'anna',
          password: kMarker,
        ),
        asked,
      ),
      throwsA(isA<QuickStopped>()),
    );
    expect(asked.questions, [QuickQuestion.notPrivate]);
    expect(engine.sent('core/obscure'), isEmpty);
    expect(engine.listed, isEmpty);
  });

  test('a folder of an address is looked for from the top', () async {
    final c = await open(
      const QuickLogin(server: 'a.example', user: 'a', folder: '/srv/pics/'),
    );
    expect(
      (c.remote.fs, c.folder),
      ('a@a.example$kTemporaryMark:/', 'srv/pics'),
    );
    expect(engine.listed.last, endsWith(':/|srv/pics'));

    engine.refuse = (_, folder) =>
        folder.isEmpty ? null : 'error in ListJSON: directory not found';
    final gone = await open(
      const QuickLogin(server: 'b.example', user: 'a', folder: '/gone'),
    );
    expect(
      (gone.remote.fs, gone.folder),
      ('a@b.example$kTemporaryMark$kTemporaryMark:', ''),
    );
  });

  group('what went wrong', () {
    for (final (said, title, login) in [
      (
        'ssh: handshake failed: ssh: unable to authenticate, attempted methods '
            '[none password]',
        'The server did not accept the user name or password.',
        true,
      ),
      (
        'knownhosts: host key mismatch',
        'This is not the server from before.',
        false,
      ),
      (
        'dial tcp 10.0.0.9:22: connect: connection refused',
        'No answer from files.example.com.',
        false,
      ),
      ('something new', 'That did not work.', false),
    ]) {
      test('is said in words: $title', () async {
        engine.refuse = (fs, _) => '$said ($fs)';
        QuickFailure? why;
        try {
          await open();
        } on QuickFailure catch (e) {
          why = e;
        }
        expect(why!.title, title);
        expect(why.wrongLogin, login);
        expect(why.details, contains('anna@files.example.com$kTemporaryMark:'));
        expect('${why.details}$why', isNot(contains('OBSCURED')));
        expect(box.read(quickConnectionsProvider), isEmpty);
        expect(box.read(quickTableProvider).isEmpty, isTrue);
      });
    }

    test('no such server, before rclone is asked', () async {
      checks.fails = const SocketException('Failed host lookup');
      await expectLater(open(), failsWith('No answer from files.example.com.'));
      expect(engine.sent('core/obscure'), isEmpty);
      expect(engine.listed, isEmpty);
    });
  });

  test('it can be stopped at any moment', () async {
    final hold = Completer<void>();
    engine.wait = hold.future;
    final attempt = QuickAttempt();
    final going = all().connect(
      kQuickLogin,
      ask: Asked().call,
      attempt: attempt,
    );
    await pumpEventQueue();
    attempt.stop();
    await expectLater(going, throwsA(isA<QuickStopped>()));
    hold.complete();
    await pumpEventQueue();
    expect(box.read(quickConnectionsProvider), isEmpty);
    expect(box.read(quickTableProvider).isEmpty, isTrue);
  });

  test('saved, it is a cloud like any other', () async {
    final c = await open();
    expect(await all().save(c, 'PHOTOS'), contains('already'));
    final pane = box.read(browserAProvider.notifier);
    await pane.open(c.remote, path: 'Photos');
    expect(await all().save(c, 'work'), isNull);
    final sent = engine.sent('config/create').single;
    expect(sent['parameters'], {
      'host': 'files.example.com',
      'port': '22',
      'user': 'anna',
      'host_keys': kHostKey.line,
      'pass': kObscured,
    });
    expect(sent['opt'], containsPair('noObscure', true));
    await pumpEventQueue();
    expect(box.read(quickConnectionsProvider), isEmpty);
    expect(box.read(browserAProvider).remote!.name, 'work');
    expect(box.read(browserAProvider).openFolder, 'Photos');
    final names = [
      for (final r in await box.read(remotesProvider.future))
        if (!r.isLocal) (r.name, r.temporary),
    ];
    expect(names, [('photos', false), ('work', false)]);
  });

  test('it is never mistaken for a cloud with the same name', () async {
    final c = await open();
    expect(await all().save(c, 'anna@files.example.com'), isNull);
    final again = await open();
    expect(again.name, isNot('anna@files.example.com'));
    // A name that was given to a cloud while a server with that name is open.
    final table = box.read(quickTableProvider);
    expect(
      table.swapped('anna@files.example.com:Photos'),
      'anna@files.example.com:Photos',
    );
    expect(table.swapped('${again.name}:'), startsWith(':sftp,'));
    expect(isTemporaryFs('${again.name}:Photos'), isTrue);
    expect(isTemporaryFs('anna@files.example.com:Photos'), isFalse);
  });

  test(
    'disconnected, the panes leave it and rclone does not know it',
    () async {
      final c = await open();
      await box.read(browserAProvider.notifier).open(c.remote);
      expect(engine.sent('fscache/clear'), isEmpty);
      await all().disconnect(c);
      expect(box.read(browserAProvider).remote, isNull);
      expect(engine.sent('fscache/clear'), hasLength(1));
      final client = QuickClient(engine, box.read(quickTableProvider));
      await client.rpc('operations/list', {'fs': '${c.name}:', 'remote': ''});
      expect(engine.listed.last, '${c.name}:|');
      // To try again it is still there, without its password.
      final recent = box.read(quickRecentProvider).single;
      expect((recent.server, recent.password), ('files.example.com', ''));
    },
  );

  test(
    'the Web UI and commands get the engine that does not know it',
    () async {
      final c = await open();
      final client = QuickClient(engine, box.read(quickTableProvider));
      final raw = engineBehind(client);
      expect(raw, same(engine));
      await raw.rpc('operations/list', {'fs': '${c.name}:', 'remote': ''});
      expect(engine.listed.last, '${c.name}:|');
    },
  );

  test('an error of the engine never has the login', () async {
    final c = await open();
    final client = QuickClient(engine, box.read(quickTableProvider));
    engine.refuse = (fs, _) => 'could not use $fs';
    await expectLater(
      client.rpc('operations/list', {'fs': '${c.name}:x', 'remote': ''}),
      throwsA(
        isA<RcloneException>().having(
          (e) => '$e',
          'text',
          allOf(contains('${c.name}:x'), isNot(contains('OBSCURED'))),
        ),
      ),
    );
  });
}

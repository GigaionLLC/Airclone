import 'dart:io';

import 'package:airclone_rc/airclone_rc.dart';
import 'package:test/test.dart';

void main() {
  test(
    'startCommand: config first, no parent RCLONE_*, password by env, stdin closed, cwd',
    () async {
      final dir = await Directory.systemTemp.createTemp('airclone_cmd_env_');
      addTearDown(() => dir.delete(recursive: true));
      final work = Directory('${dir.path}/work')..createSync();
      final script = File('${dir.path}/fake-rclone');
      script.writeAsStringSync(r'''#!/bin/sh
echo "argv:$*"
echo "RCLONE_CONFIG=${RCLONE_CONFIG-unset}"
echo "RCLONE_CONFIG_PASS=${RCLONE_CONFIG_PASS-unset}"
echo "EXTRA=${EXTRA-unset}"
echo "pwd:$(pwd)"
if read line; then echo "stdin:got"; else echo "stdin:eof"; fi
''');
      final chmod = await Process.run('chmod', ['755', script.path]);
      expect(chmod.exitCode, 0);
      final client = HttpRcloneClient(
        instanceTag: 'airclone-test',
        rclonePath: script.path,
        configPath: '/tmp/own.conf',
        configPassword: 'secret-pass',
        extraEnv: const {'EXTRA': 'yes'},
        parentEnvironment: {
          'PATH': Platform.environment['PATH'] ?? '/usr/bin:/bin',
          'HOME': dir.path,
          'RCLONE_CONFIG': '/tmp/wrong.conf',
          'rclone_pass': 'wrong-pass',
        },
      );
      final child = await client.startCommand([
        'copy',
        './a',
        'work:b',
        '--checksum',
      ], workingDirectory: work.path);
      final out = await child.stdout
          .transform(const SystemEncoding().decoder)
          .join();
      final err = await child.stderr
          .transform(const SystemEncoding().decoder)
          .join();
      expect(await child.exitCode, 0, reason: err);
      expect(
        out,
        contains('argv:--config /tmp/own.conf copy ./a work:b --checksum\n'),
      );
      expect(out, contains('RCLONE_CONFIG=unset\n'));
      expect(out, contains('RCLONE_CONFIG_PASS=secret-pass\n'));
      expect(out, contains('EXTRA=yes\n'));
      expect(out, contains('pwd:${work.resolveSymbolicLinksSync()}\n'));
      expect(out, contains('stdin:eof\n'));
    },
    skip: Platform.isWindows ? 'POSIX shell script' : false,
  );

  test(
    'rcd environment: no parent RCLONE_RC*, config and user vars stay',
    () async {
      final client = HttpRcloneClient(
        instanceTag: 'airclone-test',
        rclonePath: '/no/rclone',
        configPassword: 'secret-pass',
        extraEnv: const {'EXTRA': 'yes', 'RCLONE_RC_USER': 'from-extra'},
        parentEnvironment: {
          'PATH': Platform.environment['PATH'] ?? '/usr/bin:/bin',
          'HOME': '/tmp/home',
          'RCLONE_CONFIG': '/tmp/wrong.conf',
          'RCLONE_CONFIG_PASS': 'parent-pass',
          'RCLONE_LOCAL_NO_SET_MODTIME': 'true',
          'RCLONE_RC_NO_AUTH': '1',
          'RCLONE_RC_USER': 'parent-user',
          'rclone_rc_addr': '0.0.0.0:1',
          'RCLONE_RC': 'x',
        },
      );
      final env = client.rcdEnvironment('own-pass');
      expect(env['RCLONE_RC_PASS'], 'own-pass');
      expect(env['RCLONE_CONFIG'], '/tmp/wrong.conf');
      expect(env['RCLONE_CONFIG_PASS'], 'secret-pass');
      expect(env['RCLONE_LOCAL_NO_SET_MODTIME'], 'true');
      expect(env['EXTRA'], 'yes');
      for (final key in env.keys) {
        if (key == 'RCLONE_RC_PASS') continue;
        expect(key.toUpperCase().startsWith('RCLONE_RC'), false, reason: key);
      }
    },
  );

  final exe = Platform.environment['AIRCLONE_RCLONE'];
  test(
    'rcd child gets no parent RCLONE_RC* and keeps RCLONE_CONFIG',
    () async {
      final dir = await Directory.systemTemp.createTemp('airclone_rcd_env_');
      addTearDown(() => dir.delete(recursive: true));
      final dump = '${dir.path}/env.txt';
      final conf = File('${dir.path}/r.conf')
        ..writeAsStringSync('[real]\ntype = local\n');
      final script = File('${dir.path}/wrap-rclone');
      script.writeAsStringSync(r'''#!/bin/sh
env > "$DUMP"
exec "$REAL_RCLONE" "$@"
''');
      final chmod = await Process.run('chmod', ['755', script.path]);
      expect(chmod.exitCode, 0);
      final client = HttpRcloneClient(
        instanceTag: 'airclone-test',
        rclonePath: script.path,
        configPassword: 'secret-pass',
        extraEnv: const {'RCLONE_RC_USER': 'from-extra', 'EXTRA': 'yes'},
        parentEnvironment: {
          'PATH': Platform.environment['PATH'] ?? '/usr/bin:/bin',
          'HOME': dir.path,
          'DUMP': dump,
          'REAL_RCLONE': exe!,
          'RCLONE_CONFIG': conf.path,
          'RCLONE_CONFIG_PASS': 'parent-pass',
          'RCLONE_LOCAL_NO_SET_MODTIME': 'true',
          'RCLONE_RC_NO_AUTH': '1',
          'RCLONE_RC_USER': 'parent-user',
          'rclone_rc_addr': '0.0.0.0:1',
        },
      );
      await client.start();
      addTearDown(client.quit);
      final lines = await File(dump).readAsLines();
      String? line(String key) =>
          lines.where((l) => l.startsWith('$key=')).firstOrNull;
      expect(line('RCLONE_CONFIG'), 'RCLONE_CONFIG=${conf.path}');
      expect(
        line('RCLONE_LOCAL_NO_SET_MODTIME'),
        'RCLONE_LOCAL_NO_SET_MODTIME=true',
      );
      expect(line('EXTRA'), 'EXTRA=yes');
      expect(line('RCLONE_RC_PASS'), isNotNull);
      expect(line('RCLONE_RC_PASS'), isNot(contains('wrong')));
      expect(line('RCLONE_CONFIG_PASS'), 'RCLONE_CONFIG_PASS=secret-pass');
      for (final key in ['RCLONE_RC_NO_AUTH', 'RCLONE_RC_USER']) {
        expect(line(key), isNull, reason: key);
      }
      expect(lines.where((l) => l.contains('0.0.0.0:1')), isEmpty);
    },
    skip: Platform.isWindows
        ? 'POSIX shell script'
        : exe == null
        ? 'AIRCLONE_RCLONE is not set'
        : false,
  );
}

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
}

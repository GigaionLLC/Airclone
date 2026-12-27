import 'dart:convert';
import 'dart:io';

import 'package:airclone_rc/airclone_rc.dart';
import 'package:test/test.dart';

void main() {
  final rclone = Platform.environment['AIRCLONE_RCLONE'];
  test(
    'startCommand: same program and config first, cwd, stdin closed, exit code',
    () async {
      final dir = await Directory.systemTemp.createTemp('airclone_cmd_test_');
      addTearDown(() => dir.delete(recursive: true));
      final work = Directory('${dir.path}/work')..createSync();
      File('${work.path}/a.txt').writeAsStringSync('hello\n');
      final remotePath = work.path.replaceAll('\\', '/');
      final config = File('${dir.path}/rclone.conf')
        ..writeAsStringSync(
          '[local]\ntype = local\n\n[x]\ntype = alias\nremote = $remotePath\n',
        );
      final client = HttpRcloneClient(
        instanceTag: 'airclone-test',
        rclonePath: rclone!,
        configPath: config.path,
      );
      final list = await client.startCommand([
        'listremotes',
      ], workingDirectory: work.path);
      final out = await list.stdout.transform(utf8.decoder).join();
      final err = await list.stderr.transform(utf8.decoder).join();
      final code = await list.exitCode;
      expect(code, 0, reason: err);
      expect(out.split('\n').where((l) => l.isNotEmpty), contains('local:'));

      final cat = await client.startCommand([
        'cat',
        'a.txt',
      ], workingDirectory: work.path);
      final bytes = await cat.stdout.expand((c) => c).toList();
      expect(await cat.exitCode, 0);
      expect(utf8.decode(bytes), 'hello\n');

      final afterEnd = await client.startCommand([
        'ls',
        '--',
        'x:',
      ], workingDirectory: work.path);
      final afterOut = await afterEnd.stdout.transform(utf8.decoder).join();
      final afterErr = await afterEnd.stderr.transform(utf8.decoder).join();
      expect(await afterEnd.exitCode, 0, reason: afterErr);
      expect(afterOut, contains('a.txt'));

      final missing = await client.startCommand([
        'ls',
        'nosuch:',
      ], workingDirectory: work.path);
      await missing.stdout.drain<void>();
      await missing.stderr.drain<void>();
      expect(await missing.exitCode, isNonZero);

      final bad = await client.startCommand([
        'lsl',
        '--no-such-flag',
      ], workingDirectory: work.path);
      await bad.stdout.drain<void>();
      await bad.stderr.drain<void>();
      expect(await bad.exitCode, isNot(0));
    },
    skip: rclone == null ? 'AIRCLONE_RCLONE is not set' : false,
  );
}

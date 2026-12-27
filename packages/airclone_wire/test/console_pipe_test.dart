/// `airclone-cli console ... | head`: a closed reader ends rclone at once and
/// the program leaves quietly with the shell's broken-pipe code.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import 'support/binary.dart';
import 'support/fake_bridge.dart';

String _q(String s) => "'${s.replaceAll("'", "'\\''")}'";

void main() {
  late String binary;
  setUpAll(() async {
    binary = await compileCliBinary();
  });

  Future<({FakeBridgeApp app, Map<String, String> env, Directory temp})> start({
    required Future<void> Function(FakeSession session, String id) sendBody,
    void Function()? onCancel,
  }) async {
    final temp = await Directory.systemTemp.createTemp('airclone_pipe_test_');
    final env = await baseEnv(temp);
    final app = FakeBridgeApp(Directory(env['XDG_RUNTIME_DIR']!));
    await app.start();
    app.onCancel = (session, frame) {
      onCancel?.call();
    };
    app.onCall = (session, frame) async {
      await sendBody(session, '${frame['id']}');
    };
    addTearDown(() async {
      await app.close();
      await temp.delete(recursive: true);
    });
    return (app: app, env: env, temp: temp);
  }

  Future<void> runPipe({
    required Map<String, String> env,
    required List<String> commands,
    required String outFile,
  }) async {
    final statusFile = '${env['HOME']}/status';
    final script =
        '${commands.map((c) => c.replaceAll('@OUT@', _q(outFile))).join(' | ')}\n'
        'printf "%s" "\${PIPESTATUS[0]}" > ${_q(statusFile)}';
    final res = await Process.run(
      'bash',
      ['-c', script],
      environment: env,
      includeParentEnvironment: false,
    ).timeout(const Duration(seconds: 15));
    expect(res.exitCode, 0, reason: '${res.stderr}');
    final status = File(statusFile).readAsStringSync();
    expect(status, '141');
    final err = '${res.stderr}';
    expect(err, isNot(contains('Unhandled exception')));
    expect(err, isNot(contains('FileSystemException')));
    expect(err, isNot(contains('airclone:')));
    expect(err.trim(), isEmpty);
  }

  List<int> chunk(int size, [int byte = 65]) => List<int>.filled(size, byte);

  test(
    'stdout pipe closes during cat: 141, quiet, rclone stopped early',
    () async {
      var sent = 0;
      var cancelled = false;
      final big = chunk(64 * 1024);
      final ctx = await start(
        onCancel: () => cancelled = true,
        sendBody: (session, id) async {
          for (var i = 0; i < 4000 && !session.closed; i++) {
            try {
              await session.sendOutput(id, 'out', big);
              sent++;
            } catch (_) {
              break;
            }
          }
          try {
            await session.sendResult(id, {'exitCode': 0});
          } catch (_) {}
        },
      );
      final outFile = '${ctx.temp.path}/out';
      await runPipe(
        env: ctx.env,
        commands: ['$binary console cat big: ', 'head -c 10 > @OUT@'],
        outFile: outFile,
      );
      // The shell saw head's bytes and the CLI's 141.
      expect(File(outFile).lengthSync(), 10);
      // Not all 256 MB was sent before the reader went away.
      expect(sent, lessThan(500), reason: 'sent $sent frames');
      final deadline = DateTime.now().add(const Duration(seconds: 3));
      while (!cancelled && !ctx.app.sessions.any((s) => s.closed)) {
        if (DateTime.now().isAfter(deadline)) break;
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(
        cancelled || ctx.app.sessions.any((s) => s.closed),
        isTrue,
        reason: 'the app was not told to stop',
      );
    },
    skip: Platform.isWindows ? 'POSIX shell pipe' : false,
  );

  test(
    'stdout pipe closes during lsl | head -1: 141, quiet, stopped early',
    () async {
      var sent = 0;
      final line = utf8.encode('${'x' * 100}\n');
      final ctx = await start(
        sendBody: (session, id) async {
          for (var i = 0; i < 4000 && !session.closed; i++) {
            try {
              await session.sendOutput(id, 'out', line);
              sent++;
            } catch (_) {
              break;
            }
          }
          try {
            await session.sendResult(id, {'exitCode': 0});
          } catch (_) {}
        },
      );
      final outFile = '${ctx.temp.path}/out';
      await runPipe(
        env: ctx.env,
        commands: ['$binary console lsl big: ', 'head -1 > @OUT@'],
        outFile: outFile,
      );
      expect(File(outFile).readAsStringSync(), endsWith('\n'));
      expect(sent, lessThan(500), reason: 'sent $sent frames');
    },
    skip: Platform.isWindows ? 'POSIX shell pipe' : false,
  );

  test('stderr pipe closes: 141, quiet, rclone stopped early', () async {
    var sent = 0;
    final big = chunk(64 * 1024, 69);
    final ctx = await start(
      sendBody: (session, id) async {
        for (var i = 0; i < 4000 && !session.closed; i++) {
          try {
            await session.sendOutput(id, 'err', big);
            sent++;
          } catch (_) {
            break;
          }
        }
        try {
          await session.sendResult(id, {'exitCode': 0});
        } catch (_) {}
      },
    );
    final outFile = '${ctx.temp.path}/out';
    await runPipe(
      env: ctx.env,
      commands: [
        '$binary console cat big: 2>&1 >/dev/null ',
        'head -c 10 > @OUT@',
      ],
      outFile: outFile,
    );
    expect(File(outFile).lengthSync(), 10);
    expect(sent, lessThan(500), reason: 'sent $sent frames');
  }, skip: Platform.isWindows ? 'POSIX shell pipe' : false);
}

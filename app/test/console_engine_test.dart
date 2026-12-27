/// The real rclone program behind `console`: bytes by sha256, relative paths,
/// encrypted config, exit codes and Ctrl-C leaving no process.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:airclone/src/assistant/bridge_server.dart';
import 'package:airclone/src/assistant/errors.dart';
import 'package:airclone/src/assistant/look_actions.dart' show CallStop;
import 'package:airclone_ipc/airclone_ipc.dart';
import 'package:airclone_rc/airclone_rc.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';

import 'assistant_rig.dart';

class _RealEngine extends FakeEngine implements RcloneCommandHost {
  _RealEngine(this.real) : super((_, _) => <String, dynamic>{});

  final HttpRcloneClient real;
  final commands = <RcloneCommand>[];

  @override
  Future<RcloneCommand> startCommand(
    List<String> args, {
    String? workingDirectory,
  }) async {
    final command = await real.startCommand(
      args,
      workingDirectory: workingDirectory,
    );
    commands.add(command);
    return command;
  }
}

class _Out {
  final bytes = <int>[];
  final err = <int>[];
  Future<void> call(String stream, List<int> data) async {
    if (stream == 'out') {
      bytes.addAll(data);
    } else {
      err.addAll(data);
    }
  }
}

void main() {
  final rclone = Platform.environment['AIRCLONE_RCLONE'];
  late Directory root;
  late Directory work;
  late File config;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('airclone_real_console_');
    work = Directory('${root.path}/work')..createSync();
    final remotePath = work.path.replaceAll('\\', '/');
    config = File('${root.path}/rclone.conf')
      ..writeAsStringSync(
        '[local]\ntype = local\n\n[x]\ntype = alias\nremote = $remotePath\n',
      );
  });

  tearDown(() async {
    try {
      await root.delete(recursive: true);
    } catch (_) {}
  });

  Future<({AssistantRig rig, _RealEngine engine})> start({
    String? configPassword,
  }) async {
    final real = HttpRcloneClient(
      instanceTag: 'airclone-test',
      rclonePath: rclone!,
      configPath: config.path,
      configPassword: configPassword,
    );
    final engine = _RealEngine(real);
    final rig = AssistantRig(engine);
    await rig.consoleOn();
    return (rig: rig, engine: engine);
  }

  Future<({int code, _Out out})> run(
    AssistantRig rig,
    List<String> words, {
    CallStop? stop,
  }) async {
    final out = _Out();
    final answer = await rig.core.call(
      terminal,
      'console',
      {'words': words, 'cwd': work.path},
      stop: stop,
      output: out.call,
    );
    return (code: answer.data['exitCode'] as int, out: out);
  }

  test(
    'binary cat equals the file by sha256 and relative paths work',
    () async {
      final data = List<int>.generate(200 * 1024 + 17, (i) => (i * 31) % 256);
      final file = File('${work.path}/blob.bin')..writeAsBytesSync(data);
      File('${work.path}/small.txt').writeAsStringSync('one\ntwo\n');
      final s = await start();

      final cat = await run(s.rig, ['cat', 'blob.bin']);
      expect(
        cat.code,
        0,
        reason: utf8.decode(cat.out.err, allowMalformed: true),
      );
      expect(cat.out.bytes, data);
      expect(
        sha256.convert(cat.out.bytes).toString(),
        sha256.convert(file.readAsBytesSync()).toString(),
      );

      final ls = await run(s.rig, ['lsl', '.']);
      expect(ls.code, 0);
      final text = utf8.decode(ls.out.bytes);
      expect(text, contains('small.txt'));
      expect(text, contains('blob.bin'));

      // `--` before a remote path still works with the pinned config first.
      final afterDash = await run(s.rig, ['ls', '--', 'x:']);
      expect(afterDash.code, 0, reason: utf8.decode(afterDash.out.err));
      expect(utf8.decode(afterDash.out.bytes), contains('small.txt'));
    },
    skip: rclone == null ? 'AIRCLONE_RCLONE is not set' : false,
  );

  test('encrypted config unlocks from the environment password only', () async {
    final env = {
      'PATH': Platform.environment['PATH'] ?? '/usr/bin:/bin',
      'HOME': root.path,
      'XDG_CONFIG_HOME': '${root.path}/xdg',
    };
    final proc = await Process.start(
      rclone!,
      ['config', 'encryption', 'set', '--config', config.path],
      environment: env,
      includeParentEnvironment: false,
    );
    proc.stdin.write('secret\nsecret\n');
    await proc.stdin.close();
    await proc.stdout.drain<void>();
    await proc.stderr.drain<void>();
    expect(await proc.exitCode, 0);
    expect(config.readAsStringSync(), contains('RCLONE_ENCRYPT_V0'));
    final s = await start(configPassword: 'secret');
    final list = await run(s.rig, ['listremotes']);
    expect(
      list.code,
      0,
      reason: utf8.decode(list.out.err, allowMalformed: true),
    );
    expect(utf8.decode(list.out.bytes).split('\n'), contains('local:'));
  }, skip: rclone == null ? 'AIRCLONE_RCLONE is not set' : false);

  test('exit codes 0, 1 and 3 are passed on', () async {
    File('${work.path}/a.txt').writeAsStringSync('a');
    File('${work.path}/blocker').writeAsStringSync('x');
    final s = await start();
    expect((await run(s.rig, ['cat', 'a.txt'])).code, 0);
    final one = await run(s.rig, ['copy', 'a.txt', 'blocker/file']);
    expect(one.code, 1);
    final three = await run(s.rig, ['ls', 'no-such-dir']);
    expect(three.code, 3);
  }, skip: rclone == null ? 'AIRCLONE_RCLONE is not set' : false);

  test('Ctrl-C during a slow copy ends rclone and leaves no process', () async {
    final file = File('${work.path}/big.bin');
    file.writeAsBytesSync(List<int>.filled(1024 * 1024, 7));
    final s = await start();
    final stop = CallStop();
    final out = _Out();
    final answer = s.rig.core.call(
      terminal,
      'console',
      {
        'words': ['copy', 'big.bin', 'dst', '--bwlimit', '10k'],
        'cwd': work.path,
      },
      stop: stop,
      output: out.call,
    );
    for (var i = 0; i < 400 && s.engine.commands.isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(s.engine.commands, hasLength(1));
    final pid = s.engine.commands.single.pid;
    await Future<void>.delayed(const Duration(milliseconds: 200));
    stop.stop(AssistantCode.cancelled);
    await expectLater(answer, refused(AssistantCode.cancelled));
    if (Platform.isLinux) {
      for (var i = 0; i < 200 && Directory('/proc/$pid').existsSync(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(Directory('/proc/$pid').existsSync(), isFalse);
    }
  }, skip: rclone == null ? 'AIRCLONE_RCLONE is not set' : false);

  test(
    'real 200 MB child with a reader stopped for 20 s: memory before, during, after',
    () async {
      const totalBytes = 200 * 1024 * 1024;
      final file = File('${work.path}/huge.bin');
      final handle = await file.open(mode: FileMode.write);
      await handle.truncate(totalBytes);
      await handle.close();

      final real = HttpRcloneClient(
        instanceTag: 'airclone-test',
        rclonePath: rclone!,
        configPath: config.path,
      );
      final engine = _RealEngine(real);
      final rig = AssistantRig(engine);
      await rig.consoleOn();

      final runDir = Directory('${root.path}/run')..createSync();
      final home = Directory('${root.path}/home')..createSync();
      final localAppData = Directory('${root.path}/local')..createSync();
      if (!Platform.isWindows) {
        await Process.run('chmod', ['700', runDir.path]);
      }
      final env = <String, String>{
        'HOME': home.path,
        'XDG_RUNTIME_DIR': runDir.path,
        'LOCALAPPDATA': localAppData.path,
        'PATH': Platform.environment['PATH'] ?? '/usr/bin:/bin',
      };
      final endpoint = BridgeEndpoint.forThisUser(environment: env);
      final listener = await endpoint.listen();
      final server = BridgeServer(rig.core, listener, version: '1.4.0');
      addTearDown(server.close);
      final connection = await endpoint.connect();
      expect(connection, isNotNull);
      final conn = connection!;
      addTearDown(conn.close);

      final welcome = Completer<void>();
      final firstOutput = Completer<void>();
      final result = Completer<Map<String, Object?>>();
      var bytes = 0;
      var paused = false;
      late final StreamSubscription<Map<String, Object?>> sub;

      int decodedLength(String b64) {
        var pad = 0;
        if (b64.endsWith('==')) {
          pad = 2;
        } else if (b64.endsWith('=')) {
          pad = 1;
        }
        return (b64.length ~/ 4) * 3 - pad;
      }

      sub = conn.frames.listen(
        (frame) {
          switch (frame['op']) {
            case 'welcome':
              if (!welcome.isCompleted) welcome.complete();
            case 'output':
              final data = frame['data'];
              if (data is String) bytes += decodedLength(data);
              if (!paused) {
                paused = true;
                sub.pause();
                if (!firstOutput.isCompleted) firstOutput.complete();
              }
            case 'result':
              if (!result.isCompleted) result.complete(frame);
            case 'error':
              if (!result.isCompleted) {
                result.completeError(
                  StateError('${frame['code']}: ${frame['message']}'),
                );
              }
          }
        },
        onError: (Object e) {
          if (!result.isCompleted) result.completeError(e);
        },
      );

      await conn.send({
        'v': 1,
        'op': 'hello',
        'client': {'name': 'memory-test', 'version': '1'},
        'mode': 'cli',
        'only': null,
      });
      await welcome.future.timeout(const Duration(seconds: 10));
      final before = ProcessInfo.currentRss;
      await conn.send({
        'op': 'call',
        'id': 'c1',
        'command': 'console',
        'args': {
          'words': ['cat', 'huge.bin'],
          'cwd': work.path,
        },
      });
      await firstOutput.future.timeout(const Duration(seconds: 15));

      final during = <int>[];
      for (var i = 0; i < 4; i++) {
        await Future<void>.delayed(const Duration(seconds: 5));
        during.add(ProcessInfo.currentRss);
      }
      sub.resume();
      final answer = await result.future.timeout(const Duration(seconds: 90));
      expect((answer['data']! as Map)['exitCode'], 0);
      expect(bytes, totalBytes);
      await conn.close();
      await server.close();
      await Future<void>.delayed(const Duration(milliseconds: 300));
      final after = ProcessInfo.currentRss;
      final peakDuring = during.reduce((a, b) => a > b ? a : b);
      // ignore: avoid_print
      print(
        '200MB memory bytes before=$before during=$during peak=$peakDuring '
        'after=$after',
      );
      const mb = 1024 * 1024;
      expect(
        peakDuring - before,
        lessThan(100 * mb),
        reason: 'the app grew while the reader was stopped',
      );
      expect(
        after - before,
        lessThan(150 * mb),
        reason: 'the app kept the 200 MB after the command',
      );
    },
    skip: rclone == null ? 'AIRCLONE_RCLONE is not set' : false,
    timeout: const Timeout(Duration(minutes: 2)),
  );
}

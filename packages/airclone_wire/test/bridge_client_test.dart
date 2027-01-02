import 'dart:async';
import 'dart:io';

import 'package:airclone_wire/airclone_wire.dart';
import 'package:test/test.dart';

import 'support/binary.dart';
import 'support/fake_bridge.dart';

void main() {
  Future<
    ({
      FakeBridgeApp app,
      Directory temp,
      Map<String, String> env,
      BridgeEndpoint endpoint,
    })
  >
  setup() async {
    final temp = await Directory.systemTemp.createTemp('airclone_bridge_test_');
    final env = await baseEnv(temp);
    final app = FakeBridgeApp(Directory(env['XDG_RUNTIME_DIR']!));
    addTearDown(() async {
      await app.close();
      await temp.delete(recursive: true);
    });
    final endpoint = BridgeEndpoint.forThisUser(environment: env);
    return (app: app, temp: temp, env: env, endpoint: endpoint);
  }

  test(
    'connect returns null triggers one spawn and retries until welcome',
    () async {
      final ctx = await setup();
      ctx.app.onCall = (session, frame) async {
        await session.sendResult('${frame['id']}', {'places': <Object?>[]});
      };
      var spawns = 0;
      final client = BridgeClient(
        endpoint: ctx.endpoint,
        mode: 'cli',
        retryWindow: const Duration(seconds: 1),
        retryDelay: const Duration(milliseconds: 10),
        spawnHost: () async {
          spawns++;
          await ctx.app.start();
        },
      );
      final result = await client.call('places', {});
      expect(result.data['places'], isEmpty);
      expect(spawns, 1);
      expect(ctx.app.sessions, isNotEmpty);
      final hello = ctx.app.sessions.first.received.firstWhere(
        (f) => f['op'] == 'hello',
      );
      expect(hello['v'], 1);
      expect(hello['op'], 'hello');
      expect(hello['mode'], 'cli');
      expect(hello['only'], isNull);
      expect((hello['client'] as Map)['name'], 'airclone-cli');
      await client.close();
    },
  );

  test('gives up with could_not_start (exit 2) and spawns only once', () async {
    final ctx = await setup();
    var spawns = 0;
    final client = BridgeClient(
      endpoint: ctx.endpoint,
      mode: 'cli',
      retryWindow: const Duration(milliseconds: 60),
      retryDelay: const Duration(milliseconds: 10),
      spawnHost: () async => spawns++,
    );
    await expectLater(
      client.call('places', {}),
      throwsA(
        isA<WireError>()
            .having((e) => e.code, 'code', 'could_not_start')
            .having((e) => e.exitCode, 'exitCode', 2),
      ),
    );
    expect(spawns, 1);
  });

  test('master off in MCP mode yields code off with exit 4', () async {
    final ctx = await setup();
    ctx.app.assistant = false;
    await ctx.app.start();
    final client = BridgeClient(endpoint: ctx.endpoint, mode: 'mcp');
    await expectLater(
      client.ensureConnected(),
      throwsA(
        isA<WireError>()
            .having((e) => e.code, 'code', 'off')
            .having((e) => e.exitCode, 'exitCode', 4),
      ),
    );
    expect(ctx.app.sessions, isNotEmpty);
    final deadline = DateTime.now().add(const Duration(seconds: 2));
    while (ctx.app.sessions.first.closed == false &&
        DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(ctx.app.sessions.first.closed, isTrue);
  });

  test('client timeout sends typed cancel and fails exit 1', () async {
    final ctx = await setup();
    await ctx.app.start();
    ctx.app.onCall = (session, frame) async {
      // Never answer.
    };
    final client = BridgeClient(endpoint: ctx.endpoint, mode: 'cli');
    await expectLater(
      client.call('folder_size', {
        'place': 'p_1',
        'path': '',
      }, timeout: const Duration(milliseconds: 40)),
      throwsA(
        isA<WireError>()
            .having((e) => e.code, 'code', 'cancelled')
            .having((e) => e.exitCode, 'exitCode', 1),
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final session = ctx.app.sessions.first;
    final callFrame = session.received.firstWhere((f) => f['op'] == 'call');
    final cancel = session.received.firstWhere((f) => f['op'] == 'cancel');
    expect(cancel['id'], callFrame['id']);
    await client.close();
  });

  test(
    'connection death mid-call fails pending, next call reconnects',
    () async {
      final ctx = await setup();
      await ctx.app.start();
      var calls = 0;
      ctx.app.onCall = (session, frame) async {
        calls++;
        if (calls == 1) {
          await session.close();
          return;
        }
        await session.sendResult('${frame['id']}', {'places': <Object?>[]});
      };
      final client = BridgeClient(endpoint: ctx.endpoint, mode: 'cli');
      await expectLater(
        client.call('places', {}),
        throwsA(
          isA<WireError>()
              .having((e) => e.code, 'code', 'host_unavailable')
              .having((e) => e.exitCode, 'exitCode', 4),
        ),
      );
      final result = await client.call('places', {});
      expect(result.data['places'], isEmpty);
      expect(ctx.app.sessions.length, 2);
      await client.close();
    },
  );

  test('idle app exit: next call starts the app and connects again', () async {
    final ctx = await setup();
    await ctx.app.start();
    ctx.app.onCall = (session, frame) async {
      await session.sendResult('${frame['id']}', {'places': <Object?>[]});
      unawaited(
        Future<void>.delayed(
          const Duration(milliseconds: 30),
          () => ctx.app.close(),
        ),
      );
    };
    final secondApp = FakeBridgeApp(Directory(ctx.env['XDG_RUNTIME_DIR']!));
    addTearDown(secondApp.close);
    secondApp.onCall = (session, frame) async {
      await session.sendResult('${frame['id']}', {'places': <Object?>[]});
    };
    var spawns = 0;
    final client = BridgeClient(
      endpoint: ctx.endpoint,
      mode: 'mcp',
      retryWindow: const Duration(seconds: 1),
      retryDelay: const Duration(milliseconds: 10),
      spawnHost: () async {
        spawns++;
        await secondApp.start();
      },
    );
    final firstResult = await client.call('places', {});
    expect(firstResult.data['places'], isEmpty);
    final deadline = DateTime.now().add(const Duration(seconds: 2));
    while (client.isConnected && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(client.isConnected, isFalse);
    final secondResult = await client.call('places', {});
    expect(secondResult.data['places'], isEmpty);
    expect(spawns, 1);
    expect(secondApp.sessions, isNotEmpty);
    await client.close();
  });

  test('a welcome warning is delivered once per client', () async {
    final ctx = await setup();
    ctx.app.warning = 'The rclone v1.75.2 program is not downloaded.';
    await ctx.app.start();
    ctx.app.onCall = (session, frame) async {
      await session.sendResult('${frame['id']}', {'places': <Object?>[]});
    };
    final warnings = <String>[];
    final client = BridgeClient(
      endpoint: ctx.endpoint,
      mode: 'cli',
      onWarning: warnings.add,
    );
    await client.call('places', {});
    await client.close();
    await client.call('places', {});
    await client.close();
    expect(warnings, ['The rclone v1.75.2 program is not downloaded.']);
  });

  test('progress and asking frames are routed to callbacks', () async {
    final ctx = await setup();
    await ctx.app.start();
    ctx.app.onCall = (session, frame) async {
      await session.sendProgress(
        '${frame['id']}',
        3,
        total: 9,
        message: 'copying',
      );
      await session.sendAsking('${frame['id']}');
      await session.sendResult('${frame['id']}', {'ok': true});
    };
    final client = BridgeClient(endpoint: ctx.endpoint, mode: 'cli');
    final progress = <Map<String, Object?>>[];
    var asking = 0;
    final result = await client.call(
      'copy',
      {'srcPlace': 'a', 'srcPath': '', 'dstPlace': 'b', 'dstPath': ''},
      onProgress: progress.add,
      onAsking: () => asking++,
    );
    expect(result.data['ok'], true);
    expect(progress.single['done'], 3);
    expect(asking, 1);
    await client.close();
  });
}

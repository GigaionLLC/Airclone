import 'dart:async';

import 'package:airclone_wire/airclone_wire.dart';
import 'package:test/test.dart';

class FakeConnection implements BridgeConnection {
  final StreamController<Map<String, Object?>> _frames =
      StreamController<Map<String, Object?>>.broadcast();
  final List<Map<String, Object?>> sent = [];
  final Future<void> Function(Map<String, Object?> frame)? onSend;
  bool closed = false;

  FakeConnection({this.onSend});

  @override
  Stream<Map<String, Object?>> get frames => _frames.stream;

  @override
  Future<void> send(Map<String, Object?> frame) async {
    sent.add(frame);
    await onSend?.call(frame);
  }

  void emit(Map<String, Object?> frame) => _frames.add(frame);

  @override
  Future<void> close() async {
    closed = true;
    await _frames.close();
  }
}

class ScriptedEndpoint implements BridgeEndpoint {
  final List<BridgeConnection?> queue;
  int connects = 0;

  ScriptedEndpoint(this.queue);

  @override
  Future<BridgeConnection?> connect() async {
    connects++;
    if (queue.isEmpty) return null;
    return queue.removeAt(0);
  }

  @override
  Future<BridgeListener> listen() => throw UnimplementedError();
}

FakeConnection welcomeConnection({
  bool assistant = true,
  bool cli = true,
  void Function(FakeConnection c, Map<String, Object?> frame)? extra,
}) {
  late FakeConnection connection;
  connection = FakeConnection(
    onSend: (frame) async {
      if (frame['op'] == 'hello') {
        scheduleMicrotask(() {
          connection.emit({
            'op': 'welcome',
            'v': 1,
            'app': '1.4.0',
            'assistant': assistant,
            'cli': cli,
          });
        });
        return;
      }
      extra?.call(connection, frame);
    },
  );
  return connection;
}

void main() {
  test(
    'connect returns null triggers one spawn and retries until welcome',
    () async {
      final connection = welcomeConnection(
        extra: (c, frame) {
          if (frame['op'] == 'call') {
            scheduleMicrotask(() {
              c.emit({
                'op': 'result',
                'id': frame['id'],
                'data': {'places': <Object?>[]},
                'truncated': false,
                'cursor': null,
              });
            });
          }
        },
      );
      var spawns = 0;
      final endpoint = ScriptedEndpoint([null, null, connection]);
      final client = BridgeClient(
        endpoint: endpoint,
        mode: 'cli',
        retryWindow: const Duration(seconds: 1),
        retryDelay: const Duration(milliseconds: 5),
        spawnHost: () async => spawns++,
      );
      final result = await client.call('places', {});
      expect(result.data['places'], isEmpty);
      expect(spawns, 1);
      expect(endpoint.connects, 3);
      final hello = connection.sent.first;
      expect(hello['v'], 1);
      expect(hello['op'], 'hello');
      expect(hello['mode'], 'cli');
      expect(hello['only'], isNull);
      expect((hello['client'] as Map)['name'], 'airclone-cli');
      await client.close();
    },
  );

  test('gives up with could_not_start (exit 2) and spawns only once', () async {
    var spawns = 0;
    final endpoint = ScriptedEndpoint([]);
    final client = BridgeClient(
      endpoint: endpoint,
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
    expect(endpoint.connects, greaterThan(1));
  });

  test('master off in MCP mode yields code off with exit 4', () async {
    final connection = welcomeConnection(assistant: false);
    final client = BridgeClient(
      endpoint: ScriptedEndpoint([connection]),
      mode: 'mcp',
    );
    await expectLater(
      client.ensureConnected(),
      throwsA(
        isA<WireError>()
            .having((e) => e.code, 'code', 'off')
            .having((e) => e.exitCode, 'exitCode', 4),
      ),
    );
    expect(connection.closed, isTrue);
  });

  test('client timeout sends typed cancel and fails exit 1', () async {
    String? callId;
    final connection = welcomeConnection(
      extra: (c, frame) {
        if (frame['op'] == 'call') callId = frame['id'] as String;
      },
    );
    final client = BridgeClient(
      endpoint: ScriptedEndpoint([connection]),
      mode: 'cli',
    );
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
    await Future<void>.delayed(const Duration(milliseconds: 10));
    final cancel = connection.sent.firstWhere((f) => f['op'] == 'cancel');
    expect(cancel['id'], callId);
    await client.close();
  });

  test(
    'connection death mid-call fails pending, next call reconnects',
    () async {
      late FakeConnection first;
      first = welcomeConnection(
        extra: (c, frame) {
          if (frame['op'] == 'call') {
            scheduleMicrotask(() async {
              await c.close();
            });
          }
        },
      );
      final second = welcomeConnection(
        extra: (c, frame) {
          if (frame['op'] == 'call') {
            scheduleMicrotask(() {
              c.emit({
                'op': 'result',
                'id': frame['id'],
                'data': {'places': <Object?>[]},
                'truncated': false,
                'cursor': null,
              });
            });
          }
        },
      );
      final endpoint = ScriptedEndpoint([first, second]);
      final client = BridgeClient(endpoint: endpoint, mode: 'cli');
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
      expect(endpoint.connects, 2);
      await client.close();
    },
  );

  test('idle app exit: next call starts the app and connects again', () async {
    late FakeConnection first;
    first = welcomeConnection(
      extra: (c, frame) {
        if (frame['op'] == 'call') {
          scheduleMicrotask(() async {
            c.emit({
              'op': 'result',
              'id': frame['id'],
              'data': {'places': <Object?>[]},
              'truncated': false,
              'cursor': null,
            });
            await c.close();
          });
        }
      },
    );
    final second = welcomeConnection(
      extra: (c, frame) {
        if (frame['op'] == 'call') {
          scheduleMicrotask(() {
            c.emit({
              'op': 'result',
              'id': frame['id'],
              'data': {'places': <Object?>[]},
              'truncated': false,
              'cursor': null,
            });
          });
        }
      },
    );
    final endpoint = ScriptedEndpoint([first, null, second]);
    var spawns = 0;
    final client = BridgeClient(
      endpoint: endpoint,
      mode: 'mcp',
      retryWindow: const Duration(seconds: 1),
      retryDelay: const Duration(milliseconds: 5),
      spawnHost: () async => spawns++,
    );
    final firstResult = await client.call('places', {});
    expect(firstResult.data['places'], isEmpty);
    final deadline = DateTime.now().add(const Duration(seconds: 1));
    while (client.isConnected && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(client.isConnected, isFalse);
    final secondResult = await client.call('places', {});
    expect(secondResult.data['places'], isEmpty);
    expect(spawns, 1);
    expect(endpoint.connects, 3);
    await client.close();
  });

  test('progress and asking frames are routed to callbacks', () async {
    final connection = welcomeConnection(
      extra: (c, frame) {
        if (frame['op'] == 'call') {
          scheduleMicrotask(() async {
            c.emit({
              'op': 'progress',
              'id': frame['id'],
              'done': 3,
              'total': 9,
              'message': 'copying',
            });
            c.emit({'op': 'asking', 'id': frame['id']});
            c.emit({
              'op': 'result',
              'id': frame['id'],
              'data': {'ok': true},
              'truncated': false,
              'cursor': null,
            });
          });
        }
      },
    );
    final client = BridgeClient(
      endpoint: ScriptedEndpoint([connection]),
      mode: 'cli',
    );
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

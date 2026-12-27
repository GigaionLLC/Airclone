import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:airclone_wire/airclone_wire.dart';
import 'package:test/test.dart';

import 'support/binary.dart';
import 'support/fake_bridge.dart';

const String modernMetaProtocol = 'io.modelcontextprotocol/protocolVersion';
const String modernMetaClientCaps =
    'io.modelcontextprotocol/clientCapabilities';

Map<String, Object?> modernMeta([Map<String, Object?> extra = const {}]) => {
  modernMetaProtocol: '2026-07-28',
  modernMetaClientCaps: <String, Object?>{},
  ...extra,
};

Map<String, Object?> legacyInit(
  int id, {
  Object? clientInfo = const {'name': 'probe-client', 'version': '1.0'},
}) => {
  'jsonrpc': '2.0',
  'id': id,
  'method': 'initialize',
  'params': {
    'protocolVersion': '2025-11-25',
    'capabilities': <String, Object?>{},
    'clientInfo': ?clientInfo,
  },
};

Map<String, Object?> toolCall(
  int id,
  String name,
  Map<String, Object?> arguments, {
  Object? progressToken,
  bool modern = false,
  Map<String, Object?> extraMeta = const {},
}) => {
  'jsonrpc': '2.0',
  'id': id,
  'method': 'tools/call',
  'params': {
    'name': name,
    'arguments': arguments,
    if (progressToken != null || modern || extraMeta.isNotEmpty)
      '_meta': modern
          ? modernMeta({...extraMeta, 'progressToken': ?progressToken})
          : {'progressToken': progressToken},
  },
};

FakeSession? sessionWithCall(FakeBridgeApp app, String command) {
  for (final session in app.sessions) {
    for (final frame in session.received) {
      if (frame['op'] == 'call' && frame['command'] == command) {
        return session;
      }
    }
  }
  return null;
}

Map<String, Object?> helloOf(FakeSession session) =>
    session.received.firstWhere((f) => f['op'] == 'hello');

Map<String, Object?> contentPayload(Map<String, Object?> response) {
  final result = response['result'] as Map;
  final content = result['content'] as List;
  final text = (content.first as Map)['text'] as String;
  expect(text, startsWith('$kDataNotice\n'));
  return (jsonDecode(text.substring(kDataNotice.length + 1)) as Map)
      .cast<String, Object?>();
}

void main() {
  late String binary;

  setUpAll(() async {
    binary = await compileCliBinary();
  });

  Future<({FakeBridgeApp app, Map<String, String> env, Directory temp})>
  setUpApp([FakeFrameHandler? onCall]) async {
    final temp = await Directory.systemTemp.createTemp('airclone_mcp_test_');
    final env = await baseEnv(temp);
    final app = FakeBridgeApp(Directory(env['XDG_RUNTIME_DIR']!));
    await app.start();
    if (onCall != null) app.onCall = onCall;
    addTearDown(() async {
      await app.close();
      await temp.delete(recursive: true);
    });
    return (app: app, env: env, temp: temp);
  }

  Future<Map<String, Object?>> readUntilId(
    McpProcess mcp,
    Object? id, {
    List<Map<String, Object?>>? progress,
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (true) {
      final remaining = deadline.difference(DateTime.now());
      if (remaining.isNegative) throw TimeoutException('waiting for id $id');
      final message = await mcp.read(remaining);
      if (message['id'] == id) return message;
      if (message['method'] == 'notifications/progress') {
        progress?.add(message);
      }
    }
  }

  test(
    'legacy era: initialize echo, tools/list, call, data marking, EOF',
    () async {
      final ctx = await setUpApp((session, frame) async {
        final args = (frame['args'] as Map).cast<String, Object?>();
        switch (frame['command']) {
          case 'places':
            await session.sendResult('${frame['id']}', {
              'places': [
                {
                  'id': 'p_3fa9c2d18a01',
                  'name': 'Google Drive',
                  'kind': 'cloud',
                  'type': 'drive',
                  'roots': ['Backups'],
                  'permissions': ['look', 'read'],
                },
              ],
            });
          case 'read_file':
            await session.sendResult('${frame['id']}', {
              'path': args['path'],
              'bytes': 11,
              'mime': 'text/plain',
              'text': 'hello\n"world"',
              'truncated': false,
            });
          case 'list':
            await session.sendResult('${frame['id']}', {
              'place': args['place'],
              'path': args['path'],
              'entries': [
                {
                  'name': 'Photos',
                  'isDir': true,
                  'size': 0,
                  'modTime': '2026-12-20T12:00:00Z',
                  'mime': '',
                },
              ],
            });
        }
      });
      final mcp = await McpProcess.start(binary, ['--mcp'], ctx.env);
      addTearDown(() => mcp.kill());

      mcp.send(legacyInit(1));
      final init = await readUntilId(mcp, 1);
      final initResult = init['result'] as Map;
      expect(initResult['protocolVersion'], '2025-11-25');
      expect((initResult['serverInfo'] as Map)['name'], 'airclone');
      expect((initResult['capabilities'] as Map)['tools'], isNotNull);
      expect((initResult['instructions'] as String).split('\n').length, 4);

      mcp.send({'jsonrpc': '2.0', 'method': 'notifications/initialized'});
      mcp.send({'jsonrpc': '2.0', 'id': 2, 'method': 'tools/list'});
      final listed = await readUntilId(mcp, 2);
      final listResult = listed['result'] as Map;
      expect(listResult.containsKey('ttlMs'), isFalse);
      final tools = (listResult['tools'] as List).cast<Map>();
      expect(tools.map((t) => t['name']).toList(), [
        'places',
        'list',
        'search',
        'details',
        'folder_size',
        'open_in_airclone',
        'read_file',
        'new_folder',
        'copy',
        'move',
        'rename',
        'transfers',
        'tasks',
        'delete',
      ]);
      final deleteTool = tools.firstWhere((t) => t['name'] == 'delete');
      expect(
        deleteTool['description'],
        'Delete entries inside a shared place. Always asks you in an Airclone window. A place set to dry run only plans; nothing changes.',
      );
      expect(deleteTool['annotations'], {
        'title': 'Delete files or folders',
        'readOnlyHint': false,
        'destructiveHint': true,
        'idempotentHint': false,
        'openWorldHint': false,
      });
      for (final tool in tools) {
        final schema = tool['inputSchema'] as Map;
        expect(schema['type'], 'object');
        expect(schema['additionalProperties'], false);
      }

      mcp.send(toolCall(3, 'places', {}));
      final places = await readUntilId(mcp, 3);
      final placesResult = places['result'] as Map;
      expect(placesResult['isError'] ?? false, false);
      final placesPayload = contentPayload(places);
      expect(placesPayload['places'], [
        {
          'id': 'p_3fa9c2d18a01',
          'name': 'Google Drive',
          'kind': 'cloud',
          'type': 'drive',
          'roots': ['Backups'],
          'permissions': ['look', 'read'],
        },
      ]);
      expect(placesResult['structuredContent'], placesPayload);

      mcp.send(
        toolCall(9, 'list', {'place': 'p_3fa9c2d18a01', 'path': 'Backups'}),
      );
      final listResponse = await readUntilId(mcp, 9);
      final listStructured =
          (listResponse['result'] as Map)['structuredContent'] as Map;
      expect(listStructured.keys.toSet(), {'entries', 'truncated'});
      expect(listStructured['truncated'], isFalse);
      expect((listStructured['entries'] as List), hasLength(1));

      mcp.send(
        toolCall(4, 'read_file', {
          'place': 'p_3fa9c2d18a01',
          'path': 'Notes/a.txt',
        }),
      );
      final read = await readUntilId(mcp, 4);
      final readResult = read['result'] as Map;
      expect(readResult['isError'] ?? false, false);
      final readPayload = contentPayload(read);
      expect(readPayload['untrusted'], true);
      expect(readPayload['text'], 'hello\n"world"');
      expect(
        (readResult['structuredContent'] as Map)['text'],
        'hello\n"world"',
      );

      // The raw stdout line has no embedded newline inside JSON strings.
      expect(mcp.stderrBuffer.toString(), isEmpty);

      final hello = [
        for (final s in ctx.app.sessions)
          for (final f in s.received)
            if (f['op'] == 'hello') f,
      ].first;
      expect(hello['mode'], 'mcp');
      expect(hello['only'], isNull);
      final callFrame = [
        for (final session in ctx.app.sessions)
          for (final f in session.received)
            if (f['op'] == 'call') f,
      ].firstWhere((f) => f['command'] == 'places');
      expect(callFrame['command'], 'places');
      expect(callFrame['args'], isEmpty);
      expect((callFrame['id'] as String).length, lessThanOrEqualTo(64));

      await mcp.closeStdin();
      final code = await mcp.finish();
      expect(code, 0);
      expect(mcp.stderrBuffer.toString(), isEmpty);
      await mcp.waitStreamDone();
    },
  );

  test('modern era: discovery, tools/list cache fields, stateless call', () async {
    final ctx = await setUpApp((session, frame) async {
      if (frame['command'] == 'places') {
        await session.sendResult('${frame['id']}', {
          'places': [
            {
              'id': 'p_3fa9c2d18a01',
              'name': 'Google Drive',
              'kind': 'cloud',
              'type': 'drive',
              'roots': ['Backups'],
              'permissions': ['look'],
            },
          ],
        });
      } else {
        await session.sendError(
          '${frame['id']}',
          'not_allowed_place',
          'Not allowed: this place is not shared with assistants. Change this in Airclone Settings → Assistant access.',
        );
      }
    });
    final mcp = await McpProcess.start(binary, ['--mcp'], ctx.env);
    addTearDown(() => mcp.kill());

    mcp.send({
      'jsonrpc': '2.0',
      'id': 1,
      'method': 'server/discover',
      'params': {'_meta': modernMeta()},
    });
    final discover = await readUntilId(mcp, 1);
    final discoverResult = discover['result'] as Map;
    expect(discoverResult['resultType'], 'complete');
    expect(
      (discoverResult['supportedVersions'] as List).contains('2026-07-28'),
      isTrue,
    );
    expect((discoverResult['capabilities'] as Map)['tools'], isNotNull);
    expect((discoverResult['instructions'] as String).split('\n').length, 4);

    mcp.send({
      'jsonrpc': '2.0',
      'id': 2,
      'method': 'tools/list',
      'params': {'_meta': modernMeta()},
    });
    final listed = await readUntilId(mcp, 2);
    final listResult = listed['result'] as Map;
    expect(listResult['resultType'], 'complete');
    expect(listResult['ttlMs'], isA<int>());
    expect(listResult['cacheScope'], 'private');
    expect((listResult['tools'] as List).length, 14);

    mcp.send(toolCall(3, 'places', {}, modern: true));
    final places = await readUntilId(mcp, 3);
    final placesResult = places['result'] as Map;
    expect(placesResult['resultType'], 'complete');
    expect(placesResult['isError'] ?? false, false);
    expect(
      ((placesResult['_meta'] as Map)['io.modelcontextprotocol/serverInfo']
          as Map)['name'],
      'airclone',
    );
    expect(contentPayload(places)['places'], hasLength(1));

    mcp.send(
      toolCall(4, 'list', {'place': 'p_missing', 'path': ''}, modern: true),
    );
    final refused = await readUntilId(mcp, 4);
    final refusedResult = refused['result'] as Map;
    expect(refusedResult['isError'], true);
    expect(refusedResult['structuredContent'], {
      'error': {
        'code': 'not_allowed_place',
        'message':
            'Not allowed: this place is not shared with assistants. Change this in Airclone Settings → Assistant access.',
      },
    });
    final text = ((refusedResult['content'] as List).first as Map)['text'];
    expect(
      text,
      'Not allowed: this place is not shared with assistants. Change this in Airclone Settings → Assistant access.',
    );
    expect(text, isNot(contains(kDataNotice)));

    final hello = [
      for (final s in ctx.app.sessions)
        for (final f in s.received)
          if (f['op'] == 'hello') f,
    ].first;
    expect(hello['mode'], 'mcp');
    await mcp.closeStdin();
    expect(await mcp.finish(), 0);
    await mcp.waitStreamDone();
  });

  test('unknown tools and malformed arguments are JSON-RPC -32602', () async {
    final called = <String>[];
    final ctx = await setUpApp((session, frame) async {
      called.add('${frame['command']}');
      await session.sendResult('${frame['id']}', {'ok': true});
    });
    final mcp = await McpProcess.start(binary, ['--mcp'], ctx.env);
    addTearDown(() => mcp.kill());
    mcp.send(legacyInit(1));
    await readUntilId(mcp, 1);
    mcp.send({'jsonrpc': '2.0', 'method': 'notifications/initialized'});

    final badCalls = <(String, Map<String, Object?>)>[
      ('nope', {}),
      ('places', {'extra': true}),
      ('list', {'place': 'p_1'}),
      ('list', {'place': 'p_1', 'path': '', 'limit': 501}),
      ('list', {'place': 'p_1', 'path': '', 'cursor': 5}),
      ('search', {'place': 'p_1', 'path': '', 'query': '', 'limit': 101}),
      ('folder_size', {'place': 'p_1', 'path': '', 'timeout': 301}),
      ('read_file', {'place': 'p_1', 'path': '', 'maxBytes': 262145}),
      ('delete', {'place': 'p_1', 'paths': []}),
      ('delete', {'place': 'p_1', 'paths': List.generate(101, (i) => 'f$i')}),
      ('transfers', {'action': 'stop'}),
      ('transfers', {'action': 'bogus'}),
      ('tasks', {'action': 'run'}),
    ];
    var id = 10;
    for (final entry in badCalls) {
      mcp.send(toolCall(id, entry.$1, entry.$2));
      final response = await readUntilId(mcp, id);
      expect(response['error'], isNotNull, reason: '${entry.$1} ${entry.$2}');
      expect(
        (response['error'] as Map)['code'],
        -32602,
        reason: '${entry.$1} ${entry.$2}',
      );
      id++;
    }
    expect(called, isEmpty);

    await mcp.closeStdin();
    expect(await mcp.finish(), 0);
  });

  test('progress is forwarded and always strictly increasing', () async {
    final ctx = await setUpApp((session, frame) async {
      final id = '${frame['id']}';
      await session.sendProgress(id, 1, total: 3, message: 'one');
      await Future<void>.delayed(const Duration(milliseconds: 60));
      await session.sendProgress(id, 1, total: 3, message: 'again');
      await Future<void>.delayed(const Duration(milliseconds: 320));
      await session.sendProgress(id, 3, total: 3, message: 'three');
      await Future<void>.delayed(const Duration(milliseconds: 30));
      await session.sendResult(id, {
        'files': 1,
        'bytes': 2,
        'sizeless': 0,
        'complete': true,
      });
    });
    final mcp = await McpProcess.start(binary, ['--mcp'], ctx.env);
    addTearDown(() => mcp.kill());
    mcp.send(legacyInit(1));
    await readUntilId(mcp, 1);
    mcp.send({'jsonrpc': '2.0', 'method': 'notifications/initialized'});

    final progress = <Map<String, Object?>>[];
    mcp.send(
      toolCall(20, 'folder_size', {
        'place': 'p_1',
        'path': '',
      }, progressToken: 'tok'),
    );
    final result = await readUntilId(mcp, 20, progress: progress);
    expect((result['result'] as Map)['isError'] ?? false, false);
    expect(progress, isNotEmpty);
    final values = [
      for (final p in progress) ((p['params'] as Map)['progress'] as num),
    ];
    for (var i = 1; i < values.length; i++) {
      expect(values[i], greaterThan(values[i - 1]));
    }
    expect((progress.first['params'] as Map)['progressToken'], 'tok');
    expect((progress.first['params'] as Map)['message'], 'one');
    expect((progress.first['params'] as Map)['total'], 3);
    // Throttled: the second frame 60 ms later was not emitted back-to-back.
    expect(values.length, lessThan(3));
    await mcp.closeStdin();
    expect(await mcp.finish(), 0);
  });

  test(
    'asking is turned into progress every 5 seconds until the answer',
    () async {
      final ctx = await setUpApp((session, frame) async {
        final id = '${frame['id']}';
        await session.sendAsking(id);
        await Future<void>.delayed(const Duration(milliseconds: 5400));
        await session.sendResult(id, {
          'report': {
            'deleted': 1,
            'binned': 1,
            'failed': 0,
            'refused': 0,
            'stopped': false,
          },
          'approval': 'approved',
        });
      });
      final mcp = await McpProcess.start(binary, ['--mcp'], ctx.env);
      addTearDown(() => mcp.kill());
      mcp.send(legacyInit(1));
      await readUntilId(mcp, 1);
      mcp.send({'jsonrpc': '2.0', 'method': 'notifications/initialized'});

      final progress = <Map<String, Object?>>[];
      final clock = Stopwatch()..start();
      final times = <int>[];
      Future<void> collect() async {
        // Read first progress, then second progress 5 s later, then result.
        while (true) {
          final message = await mcp.read(const Duration(seconds: 12));
          clock.stop();
          if (message['method'] == 'notifications/progress') {
            progress.add(message);
            times.add(clock.elapsedMilliseconds);
            clock.start();
            if (progress.length == 2) {
              final next = await mcp.read(const Duration(seconds: 5));
              expect(next['id'], 21);
              return;
            }
          } else if (message['id'] == 21) {
            fail('result arrived before two asking progress notifications');
          }
        }
      }

      mcp.send(
        toolCall(21, 'delete', {
          'place': 'p_1',
          'paths': ['a'],
        }, progressToken: 'ask-tok'),
      );
      await collect();
      expect(progress.length, 2);
      expect(
        ((progress[0]['params'] as Map)['message'] as String),
        contains('Waiting for your answer'),
      );
      expect(
        ((progress[1]['params'] as Map)['message'] as String),
        contains('Waiting for your answer'),
      );
      expect(times.last, greaterThanOrEqualTo(4000));
      final v0 = (progress[0]['params'] as Map)['progress'] as num;
      final v1 = (progress[1]['params'] as Map)['progress'] as num;
      expect(v1, greaterThan(v0));
      await mcp.closeStdin();
      expect(await mcp.finish(), 0);
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );

  test(
    'cancel sends typed bridge cancel and suppresses any further message',
    () async {
      final cancelSeen = Completer<Map<String, Object?>>();
      String? callId;
      final ctx = await setUpApp((session, frame) async {
        if (frame['command'] == 'folder_size') {
          callId = frame['id'] as String;
          return; // never answer until cancelled
        }
        if (frame['command'] == 'places') {
          await session.sendResult('${frame['id']}', {'places': <Object?>[]});
        }
      });
      ctx.app.onCancel = (session, frame) {
        if (!cancelSeen.isCompleted) cancelSeen.complete(frame);
      };
      final mcp = await McpProcess.start(binary, ['--mcp'], ctx.env);
      addTearDown(() => mcp.kill());
      mcp.send(legacyInit(1));
      await readUntilId(mcp, 1);
      mcp.send({'jsonrpc': '2.0', 'method': 'notifications/initialized'});

      mcp.send(toolCall(30, 'folder_size', {'place': 'p_1', 'path': ''}));
      // Wait until the bridge call reached the fake app.
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      while (callId == null) {
        if (DateTime.now().isAfter(deadline)) fail('call did not reach bridge');
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      mcp.send({
        'jsonrpc': '2.0',
        'method': 'notifications/cancelled',
        'params': {'requestId': 30, 'reason': 'test cancel'},
      });
      final cancel = await cancelSeen.future.timeout(
        const Duration(seconds: 5),
      );
      expect(cancel['op'], 'cancel');
      expect(cancel['id'], callId);

      // No result/error for id 30 may follow; a new request still works.
      mcp.send(toolCall(31, 'places', {}));
      while (true) {
        final message = await mcp.read(const Duration(seconds: 5));
        if (message['id'] == 31) break;
        expect(message['id'], isNot(30), reason: 'cancelled call spoke');
      }
      await mcp.closeStdin();
      expect(await mcp.finish(), 0);
    },
  );

  test('modern era cancel sends typed bridge cancel and stays alive', () async {
    final cancelSeen = Completer<Map<String, Object?>>();
    String? callId;
    final ctx = await setUpApp((session, frame) async {
      if (frame['command'] == 'folder_size') {
        callId = frame['id'] as String;
        return;
      }
      await session.sendResult('${frame['id']}', {'k': 1});
    });
    ctx.app.onCancel = (session, frame) {
      if (!cancelSeen.isCompleted) cancelSeen.complete(frame);
    };
    final mcp = await McpProcess.start(binary, ['--mcp'], ctx.env);
    addTearDown(() => mcp.kill());
    mcp.send({
      'jsonrpc': '2.0',
      'id': 1,
      'method': 'server/discover',
      'params': {'_meta': modernMeta()},
    });
    await readUntilId(mcp, 1);
    mcp.send(
      toolCall(
        70,
        'folder_size',
        {'place': 'p_1', 'path': ''},
        modern: true,
        progressToken: 'tok70',
      ),
    );
    final deadline = DateTime.now().add(const Duration(seconds: 5));
    while (callId == null) {
      if (DateTime.now().isAfter(deadline)) fail('call did not reach bridge');
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    mcp.send({
      'jsonrpc': '2.0',
      'method': 'notifications/cancelled',
      'params': {
        'requestId': 70,
        'reason': 'test cancel',
        '_meta': modernMeta(),
      },
    });
    final cancel = await cancelSeen.future.timeout(const Duration(seconds: 5));
    expect(cancel['id'], callId);
    mcp.send({
      'jsonrpc': '2.0',
      'id': 71,
      'method': 'tools/list',
      'params': {'_meta': modernMeta()},
    });
    while (true) {
      final message = await mcp.read(const Duration(seconds: 5));
      if (message['id'] == 71) break;
      expect(message['id'], isNot(70), reason: 'cancelled modern call spoke');
    }
    await mcp.closeStdin();
    expect(await mcp.finish(), 0);
  });

  test(
    'app dies in the middle of a call: error result, server survives',
    () async {
      final ctx = await setUpApp((session, frame) async {
        if (frame['command'] == 'folder_size') {
          await session.close();
          return;
        }
        await session.sendResult('${frame['id']}', {'places': <Object?>[]});
      });
      final mcp = await McpProcess.start(binary, ['--mcp'], ctx.env);
      addTearDown(() => mcp.kill());
      mcp.send(legacyInit(1));
      await readUntilId(mcp, 1);
      mcp.send({'jsonrpc': '2.0', 'method': 'notifications/initialized'});

      mcp.send(toolCall(40, 'folder_size', {'place': 'p_1', 'path': ''}));
      final response = await readUntilId(
        mcp,
        40,
        timeout: const Duration(seconds: 5),
      );
      final result = response['result'] as Map;
      expect(result['isError'], true);
      expect(
        (result['structuredContent'] as Map)['error']['code'],
        'host_unavailable',
      );
      expect(
        (result['content'] as List).first['text'],
        contains('no longer running'),
      );

      // The lost call was sent once and never sent again, and no connection
      // was opened for it.
      await Future<void>.delayed(const Duration(milliseconds: 200));
      final lostCalls = [
        for (final session in ctx.app.sessions)
          for (final frame in session.received)
            if (frame['op'] == 'call' && frame['command'] == 'folder_size')
              frame,
      ];
      expect(lostCalls, hasLength(1));
      expect(ctx.app.sessions, hasLength(2));

      // tools/list does not need the bridge and still answers.
      mcp.send({'jsonrpc': '2.0', 'id': 41, 'method': 'tools/list'});
      final listed = await readUntilId(mcp, 41);
      expect((listed['result'] as Map)['tools'], hasLength(14));
      await mcp.closeStdin();
      expect(await mcp.finish(), 0);
    },
  );

  test(
    'huge answers are capped at 50,000 chars with valid JSON and code points',
    () async {
      final ctx = await setUpApp((session, frame) async {
        if (frame['command'] == 'read_file') {
          // Emoji on the cut boundary and quotes/newlines in text.
          final text = 'a' * 60000 + '\ud83d\ude00' * 20000;
          await session.sendResult('${frame['id']}', {
            'path': 'big.txt',
            'bytes': text.length,
            'mime': 'text/plain',
            'text': text,
            'truncated': false,
          });
        } else if (frame['command'] == 'list') {
          await session.sendResult('${frame['id']}', {
            'entries': [
              for (var i = 0; i < 2000; i++)
                {
                  'name': 'file-$i-\ud83d\ude00.txt',
                  'isDir': false,
                  'size': i,
                  'modTime': '2026-12-20T12:00:00Z',
                  'mime': 'text/plain',
                },
            ],
          });
        }
      });
      final mcp = await McpProcess.start(binary, ['--mcp'], ctx.env);
      addTearDown(() => mcp.kill());
      mcp.send(legacyInit(1));
      await readUntilId(mcp, 1);
      mcp.send({'jsonrpc': '2.0', 'method': 'notifications/initialized'});

      mcp.send(toolCall(50, 'read_file', {'place': 'p_1', 'path': 'big.txt'}));
      final read = await readUntilId(mcp, 50);
      final readResult = read['result'] as Map;
      expect(readResult['isError'] ?? false, false);
      final readText =
          ((readResult['content'] as List).first as Map)['text'] as String;
      expect(readText.length, lessThanOrEqualTo(kMaxResultChars));
      expect(readText, startsWith('$kDataNotice\n'));
      final parsed =
          jsonDecode(readText.substring(kDataNotice.length + 1)) as Map;
      expect(parsed['truncated'], true);
      expect(parsed['untrusted'], true);
      expect((parsed['text'] as String).length, lessThan(60000));
      expect(() => utf8.encode(readText), returnsNormally);
      expect((readResult['structuredContent'] as Map)['truncated'], true);

      mcp.send(toolCall(51, 'list', {'place': 'p_1', 'path': ''}));
      final listed = await readUntilId(mcp, 51);
      final listResult = listed['result'] as Map;
      final listText =
          ((listResult['content'] as List).first as Map)['text'] as String;
      expect(listText.length, lessThanOrEqualTo(kMaxResultChars));
      final listParsed =
          jsonDecode(listText.substring(kDataNotice.length + 1)) as Map;
      expect(listParsed['truncated'], true);
      expect((listParsed['entries'] as List).length, lessThan(2000));
      expect(() => utf8.encode(listText), returnsNormally);

      await mcp.closeStdin();
      expect(await mcp.finish(), 0);
    },
  );

  test('master off: one stderr line, stdout empty, exit 4', () async {
    final ctx = await setUpApp();
    ctx.app.assistant = false;
    final result = await Process.run(
      binary,
      ['--mcp'],
      environment: ctx.env,
      includeParentEnvironment: false,
    );
    expect(result.exitCode, 4);
    expect(result.stdout, isEmpty);
    expect(
      result.stderr,
      'airclone: assistant access is off. Turn it on in Airclone Settings → Assistant access.\n',
    );
  });

  test(
    '--only is sent in hello; invalid --only exits 2 without connecting',
    () async {
      final ctx = await setUpApp((session, frame) async {
        await session.sendResult('${frame['id']}', {'places': <Object?>[]});
      });
      for (final only in ['look', 'read']) {
        final mcp = await McpProcess.start(binary, [
          '--mcp',
          '--only',
          only,
        ], ctx.env);
        mcp.send(legacyInit(1));
        await readUntilId(mcp, 1);
        await mcp.closeStdin();
        expect(await mcp.finish(), 0);
        await mcp.waitStreamDone();
      }
      final hellos = [
        for (final s in ctx.app.sessions)
          for (final f in s.received)
            if (f['op'] == 'hello') f['only'],
      ];
      expect(hellos, ['look', 'read']);

      final sessionsBefore = ctx.app.sessions.length;
      final bad = await Process.run(
        binary,
        ['--mcp', '--only', 'all'],
        environment: ctx.env,
        includeParentEnvironment: false,
      );
      expect(bad.exitCode, 2);
      expect(bad.stdout, isEmpty);
      expect(ctx.app.sessions.length, sessionsBefore);
    },
  );

  test(
    'stdout carries only JSON-RPC; hostile names never reach stdout raw',
    () async {
      final ctx = await setUpApp((session, frame) async {
        if (frame['command'] == 'list') {
          await session.sendResult('${frame['id']}', {
            'entries': [
              {
                'name': 'evil\u001b[31m\u202e.txt',
                'isDir': false,
                'size': 1,
                'modTime': '2026-12-20T12:00:00Z',
                'mime': 'text/plain',
                'shown': 'evilU+001B[31mU+202E.txt',
              },
            ],
          });
        } else {
          await session.sendResult('${frame['id']}', {'places': <Object?>[]});
        }
      });
      final mcp = await McpProcess.start(binary, ['--mcp'], ctx.env);
      addTearDown(() => mcp.kill());
      mcp.send(legacyInit(1));
      await readUntilId(mcp, 1);
      mcp.send({'jsonrpc': '2.0', 'method': 'notifications/initialized'});
      mcp.send(toolCall(60, 'list', {'place': 'p_1', 'path': ''}));
      // Read raw line through the process to inspect bytes.
      final response = await readUntilId(mcp, 60);
      final raw = jsonEncode(response);
      expect(raw, isNot(contains('\u001b')));
      final result = response['result'] as Map;
      final structured = result['structuredContent'] as Map;
      expect(
        ((structured['entries'] as List).first as Map)['name'],
        'evil\u001b[31m\u202e.txt',
      );
      // Content text is JSON inside JSON: the ESC is escaped either way.
      final text = ((result['content'] as List).first as Map)['text'] as String;
      expect(text, isNot(contains('\u001b')));
      expect(text, isNot(contains('\u202e')));
      expect(mcp.stderrBuffer.toString(), isEmpty);
      await mcp.closeStdin();
      expect(await mcp.finish(), 0);
    },
  );
  test(
    'list answers that do not fit re-ask with their fitted limit; no name is lost',
    () async {
      final names = [
        for (var i = 0; i < 500; i++)
          'file-${i.toString().padLeft(3, '0')}-${'x' * 240}',
      ];
      final ctx = await setUpApp((session, frame) async {
        if (frame['command'] != 'list') return;
        final args = (frame['args'] as Map).cast<String, Object?>();
        final from = int.parse(args['cursor'] as String? ?? '0');
        final limit = args['limit'] as int? ?? 500;
        final end = from + limit > names.length ? names.length : from + limit;
        final page = names.sublist(from, end);
        final next = from + page.length;
        await session.sendResult(
          '${frame['id']}',
          {
            'place': 'p_1',
            'path': '',
            'entries': [
              for (final name in page)
                {
                  'name': name,
                  'isDir': false,
                  'size': 1,
                  'modTime': '2026-12-20T12:00:00Z',
                  'mime': 'text/plain',
                },
            ],
          },
          truncated: next < names.length,
          cursor: next < names.length ? '$next' : null,
        );
      });
      final mcp = await McpProcess.start(binary, ['--mcp'], ctx.env);
      addTearDown(() => mcp.kill());
      mcp.send(legacyInit(1));
      await readUntilId(mcp, 1);
      mcp.send({'jsonrpc': '2.0', 'method': 'notifications/initialized'});

      final got = <String>[];
      String? cursor;
      var pages = 0;
      while (true) {
        final id = 100 + pages;
        mcp.send(
          toolCall(id, 'list', {'place': 'p_1', 'path': '', 'cursor': ?cursor}),
        );
        final response = await readUntilId(mcp, id);
        final result = response['result'] as Map;
        expect(result['isError'] ?? false, false);
        final text =
            ((result['content'] as List).first as Map)['text'] as String;
        expect(text.length, lessThanOrEqualTo(kMaxResultChars));
        final payload = contentPayload(response);
        final entries = (payload['entries'] as List).cast<Map>();
        expect(entries, isNotEmpty);
        got.addAll(entries.map((entry) => entry['name'] as String));
        cursor = payload['nextCursor'] as String?;
        pages++;
        expect(pages, lessThan(20));
        if (cursor == null) break;
      }
      expect(got, names);
      expect(got.toSet(), hasLength(500));

      await mcp.closeStdin();
      expect(await mcp.finish(), 0);
    },
  );

  test(
    'MCP client name and version reach the bridge, cleaned and cut to 80',
    () async {
      final rawName = 'Bad\u001bName\u202e${'x' * 100}';
      final rawVersion = '1.\u202e0${'v' * 100}';
      final expectedName = 'BadName${'x' * 73}';
      final expectedVersion = '1.0${'v' * 77}';
      expect(expectedName.length, 80);
      expect(expectedVersion.length, 80);

      final ctx = await setUpApp((session, frame) async {
        await session.sendResult('${frame['id']}', {'places': <Object?>[]});
      });
      final mcp = await McpProcess.start(binary, ['--mcp'], ctx.env);
      addTearDown(() => mcp.kill());
      mcp.send(
        legacyInit(1, clientInfo: {'name': rawName, 'version': rawVersion}),
      );
      await readUntilId(mcp, 1);
      mcp.send({'jsonrpc': '2.0', 'method': 'notifications/initialized'});
      mcp.send(toolCall(2, 'places', {}));
      final result = await readUntilId(mcp, 2);
      expect(((result['result'] as Map)['isError'] ?? false), false);

      final callSession = sessionWithCall(ctx.app, 'places');
      expect(callSession, isNotNull);
      final hello = helloOf(callSession!);
      final client = (hello['client'] as Map).cast<String, Object?>();
      expect(client['name'], expectedName);
      expect(client['version'], expectedVersion);
      expect((client['name'] as String).length, lessThanOrEqualTo(80));
      expect((client['name'] as String), isNot(contains('\u001b')));
      expect((client['name'] as String), isNot(contains('\u202e')));

      // The startup probe connected once, closed, and the call reconnected.
      expect(ctx.app.sessions.length, greaterThanOrEqualTo(2));
      final probe = ctx.app.sessions.first;
      expect(helloOf(probe)['mode'], 'mcp');
      final deadline = DateTime.now().add(const Duration(seconds: 2));
      while (!probe.closed && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(probe.closed, isTrue);

      await mcp.closeStdin();
      expect(await mcp.finish(), 0);
    },
  );

  test('MCP client name falls back to MCP client when none is given', () async {
    final ctx = await setUpApp((session, frame) async {
      await session.sendResult('${frame['id']}', {'places': <Object?>[]});
    });
    final mcp = await McpProcess.start(binary, ['--mcp'], ctx.env);
    addTearDown(() => mcp.kill());
    mcp.send(
      legacyInit(1, clientInfo: {'name': '\u001b\u202e', 'version': '1'}),
    );
    await readUntilId(mcp, 1);
    mcp.send({'jsonrpc': '2.0', 'method': 'notifications/initialized'});
    mcp.send(toolCall(2, 'places', {}));
    await readUntilId(mcp, 2);
    final session = sessionWithCall(ctx.app, 'places')!;
    final client = (helloOf(session)['client'] as Map).cast<String, Object?>();
    expect(client['name'], 'MCP client');
    expect(client['version'], '1');
    await mcp.closeStdin();
    expect(await mcp.finish(), 0);
  });

  test('modern per-request clientInfo names the bridge client', () async {
    final ctx = await setUpApp((session, frame) async {
      await session.sendResult('${frame['id']}', {'places': <Object?>[]});
    });
    final mcp = await McpProcess.start(binary, ['--mcp'], ctx.env);
    addTearDown(() => mcp.kill());
    mcp.send({
      'jsonrpc': '2.0',
      'id': 1,
      'method': 'server/discover',
      'params': {'_meta': modernMeta()},
    });
    await readUntilId(mcp, 1);
    mcp.send(
      toolCall(
        2,
        'places',
        {},
        modern: true,
        extraMeta: {
          'io.modelcontextprotocol/clientInfo': {
            'name': 'Modern\u202eClient',
            'version': '2\u001b.0',
          },
        },
      ),
    );
    final response = await readUntilId(mcp, 2);
    expect(((response['result'] as Map)['isError'] ?? false), false);
    final session = sessionWithCall(ctx.app, 'places')!;
    final client = (helloOf(session)['client'] as Map).cast<String, Object?>();
    expect(client['name'], 'ModernClient');
    expect(client['version'], '2.0');
    await mcp.closeStdin();
    expect(await mcp.finish(), 0);
  });

  test('modern call without clientInfo falls back to MCP client', () async {
    final ctx = await setUpApp((session, frame) async {
      await session.sendResult('${frame['id']}', {'places': <Object?>[]});
    });
    final mcp = await McpProcess.start(binary, ['--mcp'], ctx.env);
    addTearDown(() => mcp.kill());
    mcp.send({
      'jsonrpc': '2.0',
      'id': 1,
      'method': 'server/discover',
      'params': {'_meta': modernMeta()},
    });
    await readUntilId(mcp, 1);
    mcp.send(toolCall(2, 'places', {}, modern: true));
    await readUntilId(mcp, 2);
    final session = sessionWithCall(ctx.app, 'places')!;
    final client = (helloOf(session)['client'] as Map).cast<String, Object?>();
    expect(client['name'], 'MCP client');
    expect(client['version'], '');
    await mcp.closeStdin();
    expect(await mcp.finish(), 0);
  });

  test(
    'idle session: the next call connects again after the app ends',
    () async {
      var calls = 0;
      final ctx = await setUpApp((session, frame) async {
        if (frame['command'] != 'places') return;
        calls++;
        await session.sendResult('${frame['id']}', {'places': <Object?>[]});
        if (calls == 1) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await session.close();
        }
      });
      final mcp = await McpProcess.start(binary, ['--mcp'], ctx.env);
      addTearDown(() => mcp.kill());
      mcp.send(legacyInit(1));
      await readUntilId(mcp, 1);
      mcp.send({'jsonrpc': '2.0', 'method': 'notifications/initialized'});
      mcp.send(toolCall(2, 'places', {}));
      final first = await readUntilId(mcp, 2);
      expect(((first['result'] as Map)['isError'] ?? false), false);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      mcp.send(toolCall(3, 'places', {}));
      final second = await readUntilId(mcp, 3);
      expect(((second['result'] as Map)['isError'] ?? false), false);
      expect(calls, 2);
      final callSessions = ctx.app.sessions
          .where((s) => s.received.any((f) => f['op'] == 'call'))
          .toList();
      expect(callSessions.length, 2);
      final hellos = [
        for (final session in ctx.app.sessions)
          for (final frame in session.received)
            if (frame['op'] == 'hello') frame,
      ];
      expect(hellos.length, greaterThanOrEqualTo(3));
      await mcp.closeStdin();
      expect(await mcp.finish(), 0);
    },
  );
}

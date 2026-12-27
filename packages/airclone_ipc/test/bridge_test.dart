import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:airclone_ipc/airclone_ipc.dart';
import 'package:airclone_ipc/src/win32.dart';
import 'package:ffi/ffi.dart';
import 'package:test/test.dart';

import 'support/test_support.dart';

Map<String, Object?> helloMap({
  String name = 'test-client',
  String version = '1.0',
  String mode = 'cli',
  String? only,
}) {
  return <String, Object?>{
    'v': 1,
    'op': 'hello',
    'client': <String, Object?>{'name': name, 'version': version},
    'mode': mode,
    'only': only,
  };
}

Future<Map<String, Object?>> nextFrame(
  StreamIterator<Map<String, Object?>> iterator,
) async {
  final has = await iterator.moveNext().timeout(const Duration(seconds: 10));
  if (!has) throw StateError('frames stream ended');
  return iterator.current;
}

Future<BridgeConnection> nextConnection(
  StreamIterator<BridgeConnection> iterator,
) async {
  final has = await iterator.moveNext().timeout(const Duration(seconds: 10));
  if (!has) throw StateError('connections stream ended');
  return iterator.current;
}

Future<void> waitForEnd(
  StreamIterator<Map<String, Object?>> iterator, {
  Duration timeout = const Duration(seconds: 5),
}) async {
  final has = await iterator.moveNext().timeout(timeout);
  expect(has, isFalse, reason: 'frames stream should have ended');
}

void main() {
  late Directory root;
  final cleanups = <Future<void> Function()>[];

  setUp(() {
    root = createTempRoot();
    cleanups.clear();
  });

  tearDown(() async {
    for (final cleanup in cleanups.reversed) {
      try {
        await cleanup();
      } catch (_) {}
    }
    removeTempRoot(root);
  });

  void trackListener(BridgeListener listener) {
    cleanups.add(listener.close);
  }

  void trackConnection(BridgeConnection connection) {
    cleanups.add(connection.close);
  }

  void trackHelper(HelperProcess helper) {
    cleanups.add(helper.stop);
  }

  BridgeEndpoint endpoint() => endpointForRoot(root.path);

  test('folder is private and the socket is 0600', () async {
    final ep = endpoint();
    final listener = await ep.listen();
    trackListener(listener);
    if (Platform.isWindows) {
      expect(Directory(ep.folderPath).existsSync(), isTrue);
      expect(File(ep.addressPath).existsSync(), isTrue);
      return;
    }
    final folderStat = testLstat(ep.folderPath);
    expect(folderStat, isNotNull);
    expect(folderStat!.isDirectory, isTrue);
    expect(folderStat.isLink, isFalse);
    expect(folderStat.permissions, 0x1C0);
    expect(folderStat.uid, testEuid());
    final socketStat = testLstat(ep.addressPath);
    expect(socketStat, isNotNull);
    expect(socketStat!.isSocket, isTrue);
    expect(socketStat.permissions, 0x180);
    expect(socketStat.uid, testEuid());
  });

  test('round trip: hello, welcome, call/result, ping/pong, close', () async {
    final ep = endpoint();
    final listener = await ep.listen();
    trackListener(listener);
    final connections = StreamIterator<BridgeConnection>(listener.connections);
    final client = await ep.connect();
    expect(client, isNotNull);
    trackConnection(client!);
    final server = await nextConnection(connections);
    trackConnection(server);
    final serverFrames = StreamIterator<Map<String, Object?>>(server.frames);
    final clientFrames = StreamIterator<Map<String, Object?>>(client.frames);

    await client.send(helloMap());
    final helloMapReceived = await nextFrame(serverFrames);
    final hello = ClientFrame.parse(helloMapReceived);
    expect(hello, isA<BridgeHelloFrame>());
    expect((hello as BridgeHelloFrame).name, 'test-client');

    await server.send(
      const BridgeWelcomeFrame(
        app: '1.4.0',
        assistant: true,
        cli: true,
      ).toJson(),
    );
    final welcome = AppFrame.parse(await nextFrame(clientFrames));
    expect(welcome, isA<BridgeWelcomeFrame>());
    expect((welcome as BridgeWelcomeFrame).app, '1.4.0');

    await client.send(
      const BridgeCallFrame(
        id: 'call-1',
        command: 'places',
        args: <String, Object?>{'limit': 10},
      ).toJson(),
    );
    final call = ClientFrame.parse(await nextFrame(serverFrames));
    expect(call, isA<BridgeCallFrame>());
    expect((call as BridgeCallFrame).id, 'call-1');

    await server.send(
      BridgeOutputFrame(
        id: 'call-1',
        stream: 'out',
        data: base64Encode([0, 1, 255]),
      ).toJson(),
    );
    final output = AppFrame.parse(await nextFrame(clientFrames));
    expect(output, isA<BridgeOutputFrame>());
    expect((output as BridgeOutputFrame).bytes, [0, 1, 255]);

    await server.send(
      const BridgeResultFrame(
        id: 'call-1',
        data: <String, Object?>{'places': <Object?>[]},
        truncated: false,
        cursor: null,
      ).toJson(),
    );
    final result = AppFrame.parse(await nextFrame(clientFrames));
    expect(result, isA<BridgeResultFrame>());
    expect((result as BridgeResultFrame).id, 'call-1');

    await client.send(const BridgePingFrame().toJson());
    expect(await nextFrame(serverFrames), <String, Object?>{'op': 'ping'});
    await server.send(const BridgePongFrame().toJson());
    expect(await nextFrame(clientFrames), <String, Object?>{'op': 'pong'});

    await client.close();
    await waitForEnd(serverFrames);
  });

  test('UTF-8 in frames survives and several frames arrive in order', () async {
    final ep = endpoint();
    final listener = await ep.listen();
    trackListener(listener);
    final connections = StreamIterator<BridgeConnection>(listener.connections);
    final client = (await ep.connect())!;
    trackConnection(client);
    final server = await nextConnection(connections);
    trackConnection(server);
    final serverFrames = StreamIterator<Map<String, Object?>>(server.frames);
    final clientFrames = StreamIterator<Map<String, Object?>>(client.frames);

    await client.send(
      helloMap(name: 'caf\u00e9 \u65e5\u672c\u8a9e \ud83d\ude42'),
    );
    await client.send(const BridgePingFrame().toJson());
    await client.send(
      const BridgeCallFrame(
        id: 'c1',
        command: 'list',
        args: <String, Object?>{'place': 'p_0123456789ab'},
      ).toJson(),
    );
    await client.send(const BridgeCancelFrame(id: 'c1').toJson());

    final hello = await nextFrame(serverFrames);
    expect(
      (ClientFrame.parse(hello) as BridgeHelloFrame).name,
      'caf\u00e9 \u65e5\u672c\u8a9e \ud83d\ude42',
    );
    expect(await nextFrame(serverFrames), <String, Object?>{'op': 'ping'});
    expect(
      (ClientFrame.parse(await nextFrame(serverFrames)) as BridgeCallFrame).id,
      'c1',
    );
    expect(
      (ClientFrame.parse(await nextFrame(serverFrames)) as BridgeCancelFrame)
          .id,
      'c1',
    );

    final appFrames = <BridgeFrame>[
      const BridgeWelcomeFrame(app: '1', assistant: true, cli: true),
      const BridgeProgressFrame(
        id: 'c1',
        done: 0,
        total: null,
        message: 'caf\u00e9',
      ),
      const BridgeAskingFrame(id: 'c1'),
      const BridgeResultFrame(
        id: 'c1',
        data: <String, Object?>{'text': '\u65e5\u672c\u8a9e'},
        truncated: false,
        cursor: null,
      ),
      const BridgeErrorFrame(id: 'c1', code: 'not_found', message: 'no'),
      const BridgePongFrame(),
    ];
    for (final frame in appFrames) {
      await server.send(frame.toJson());
    }
    for (final expected in appFrames) {
      final received = await nextFrame(clientFrames);
      expect(AppFrame.parse(received).toJson(), expected.toJson());
    }
  });

  test('second client works at the same time', () async {
    final ep = endpoint();
    final listener = await ep.listen();
    trackListener(listener);
    final connections = StreamIterator<BridgeConnection>(listener.connections);

    final client1 = (await ep.connect())!;
    trackConnection(client1);
    final server1 = await nextConnection(connections);
    trackConnection(server1);
    final client2 = (await ep.connect())!;
    trackConnection(client2);
    final server2 = await nextConnection(connections);
    trackConnection(server2);

    final s1Frames = StreamIterator<Map<String, Object?>>(server1.frames);
    final s2Frames = StreamIterator<Map<String, Object?>>(server2.frames);
    final c1Frames = StreamIterator<Map<String, Object?>>(client1.frames);
    final c2Frames = StreamIterator<Map<String, Object?>>(client2.frames);

    await client1.send(helloMap(name: 'one'));
    await client2.send(helloMap(name: 'two'));
    expect(
      (ClientFrame.parse(await nextFrame(s1Frames)) as BridgeHelloFrame).name,
      'one',
    );
    expect(
      (ClientFrame.parse(await nextFrame(s2Frames)) as BridgeHelloFrame).name,
      'two',
    );
    await server1.send(
      const BridgeWelcomeFrame(app: '1', assistant: true, cli: false).toJson(),
    );
    await server2.send(
      const BridgeWelcomeFrame(app: '1', assistant: false, cli: true).toJson(),
    );
    expect(
      (AppFrame.parse(await nextFrame(c1Frames)) as BridgeWelcomeFrame).cli,
      isFalse,
    );
    expect(
      (AppFrame.parse(await nextFrame(c2Frames)) as BridgeWelcomeFrame).cli,
      isTrue,
    );

    await client1.close();
    await waitForEnd(s1Frames);
    await client2.send(const BridgePingFrame().toJson());
    expect(await nextFrame(s2Frames), <String, Object?>{'op': 'ping'});
    await server2.send(const BridgePongFrame().toJson());
    expect(await nextFrame(c2Frames), <String, Object?>{'op': 'pong'});
  });

  test('client dies: server sees the stream end and keeps serving', () async {
    final ep = endpoint();
    final listener = await ep.listen();
    trackListener(listener);
    final connections = StreamIterator<BridgeConnection>(listener.connections);
    final helper = await startHelper(<String>['client-crash', root.path]);
    final server = await nextConnection(connections);
    final received = <Map<String, Object?>>[];
    final done = Completer<void>();
    server.frames.listen(
      received.add,
      onDone: () {
        if (!done.isCompleted) done.complete();
      },
      onError: (Object _) {
        if (!done.isCompleted) done.complete();
      },
    );
    await done.future.timeout(const Duration(seconds: 10));
    expect(received, hasLength(1));
    expect(received.single['op'], 'hello');
    expect(await helper.exitCode.timeout(const Duration(seconds: 5)), 0);
    await helper.stop();

    final client = (await ep.connect())!;
    trackConnection(client);
    final server2 = await nextConnection(connections);
    trackConnection(server2);
    final server2Frames = StreamIterator<Map<String, Object?>>(server2.frames);
    await client.send(helloMap(name: 'after-crash'));
    expect(
      (ClientFrame.parse(await nextFrame(server2Frames)) as BridgeHelloFrame)
          .name,
      'after-crash',
    );
  });

  test(
    'app dies: client stream ends, connect returns null, listen replaces it',
    () async {
      final ep = endpoint();
      final helper = await startHelper(<String>['server', root.path]);
      trackHelper(helper);
      final client = await ep.connect();
      expect(client, isNotNull);
      trackConnection(client!);
      final clientFrames = StreamIterator<Map<String, Object?>>(client.frames);

      await client.send(helloMap());
      final welcome = await nextFrame(clientFrames);
      expect(welcome['op'], 'welcome');

      helper.process.kill();
      await helper.exitCode.timeout(const Duration(seconds: 5));
      final hasMore = await clientFrames.moveNext().timeout(
        const Duration(seconds: 5),
      );
      expect(hasMore, isFalse);
      await expectLater(
        client.send(const BridgePingFrame().toJson()),
        throwsA(anything),
      );
      expect(await ep.connect(), isNull);

      final listener = await ep.listen();
      trackListener(listener);
      final connections = StreamIterator<BridgeConnection>(
        listener.connections,
      );
      final client2 = (await ep.connect())!;
      trackConnection(client2);
      final server2 = await nextConnection(connections);
      trackConnection(server2);
      final server2Frames = StreamIterator<Map<String, Object?>>(
        server2.frames,
      );
      await client2.send(helloMap(name: 'fresh'));
      expect(
        (ClientFrame.parse(await nextFrame(server2Frames)) as BridgeHelloFrame)
            .name,
        'fresh',
      );
    },
  );

  test(
    'leftover endpoint from a crash is replaced only when nobody answers',
    () async {
      final ep = endpoint();
      final helper = await startHelper(<String>['server', root.path]);
      helper.process.kill();
      await helper.exitCode.timeout(const Duration(seconds: 5));
      await helper.stop();
      if (Platform.isWindows) {
        expect(File(ep.addressPath).existsSync(), isTrue);
      } else {
        final stat = testLstat(ep.addressPath);
        expect(stat, isNotNull);
        expect(stat!.isSocket, isTrue);
      }
      final listener = await ep.listen();
      trackListener(listener);
      final connections = StreamIterator<BridgeConnection>(
        listener.connections,
      );
      final client = (await ep.connect())!;
      trackConnection(client);
      final server = await nextConnection(connections);
      trackConnection(server);
      final serverFrames = StreamIterator<Map<String, Object?>>(server.frames);
      await client.send(helloMap(name: 'after-leftover'));
      expect(
        (ClientFrame.parse(await nextFrame(serverFrames)) as BridgeHelloFrame)
            .name,
        'after-leftover',
      );
    },
  );

  test('a pipe that is not of this user is refused (Windows)', () async {
    if (!Platform.isWindows) return;
    final ep = endpoint();
    Directory(ep.folderPath).createSync(recursive: true);
    // Anybody may connect to these. The runner is an administrator, so it can
    // make one that belongs to that group.
    for (final (owner, isOurs) in [
      (UserSecurityDescriptor.currentUserSid(), true),
      ('BA', false),
    ]) {
      final name = '\\\\.\\pipe\\airclone-test-$pid-$isOurs';
      final sd = UserSecurityDescriptor.fromText('O:${owner}D:(A;;GA;;;WD)');
      final namePtr = name.toNativeUtf16();
      final handle = Win32.instance.createNamedPipeW(
        namePtr,
        3, // PIPE_ACCESS_DUPLEX
        0,
        1,
        4096,
        4096,
        0,
        sd.attributes,
      );
      malloc.free(namePtr);
      expect(handle, isNot(-1), reason: owner);
      File(ep.addressPath).writeAsStringSync(name);
      if (isOurs) {
        trackConnection((await ep.connect())!);
      } else {
        await expectLater(ep.connect(), throwsA(isA<BridgeException>()));
      }
      Win32.instance.closeHandle(handle);
      sd.dispose();
    }
  });

  test(
    'two listeners at once: one wins, the other gets a clear answer',
    () async {
      final ep = endpoint();
      final first = await ep.listen();
      trackListener(first);
      await expectLater(ep.listen(), throwsA(isA<BridgeInUseException>()));
      // The first listener still serves clients. The refused second listen
      // probed the live socket, so one short-lived probe connection is
      // emitted first and is ignored here.
      final connections = StreamIterator<BridgeConnection>(first.connections);
      if (!Platform.isWindows) await nextConnection(connections);
      final client = (await ep.connect())!;
      trackConnection(client);
      final server = await nextConnection(connections);
      trackConnection(server);
      final serverFrames = StreamIterator<Map<String, Object?>>(server.frames);
      await client.send(helloMap(name: 'still-alive'));
      expect(
        (ClientFrame.parse(await nextFrame(serverFrames)) as BridgeHelloFrame)
            .name,
        'still-alive',
      );
    },
  );

  test(
    'clean listener close closes clients, removes the endpoint, and connect returns null',
    () async {
      final ep = endpoint();
      final listener = await ep.listen();
      final connections = StreamIterator<BridgeConnection>(
        listener.connections,
      );
      final client = (await ep.connect())!;
      final server = await nextConnection(connections);
      await server.send(const BridgePongFrame().toJson()).catchError((_) {});
      final done = Completer<void>();
      client.frames.listen(
        (_) {},
        onDone: () {
          if (!done.isCompleted) done.complete();
        },
        onError: (Object _) {
          if (!done.isCompleted) done.complete();
        },
      );
      await listener.close();
      await done.future.timeout(const Duration(seconds: 5));
      expect(await ep.connect(), isNull);
      if (Platform.isWindows) {
        expect(File(ep.addressPath).existsSync(), isFalse);
      } else {
        expect(testLstat(ep.addressPath), isNull);
      }
      await client.close();
      await listener.close();
    },
  );

  test(
    'malformed, unknown, wrong-type and out-of-order frames get an error frame and close',
    () async {
      if (Platform.isWindows) return;
      final ep = endpoint();
      final listener = await ep.listen();
      trackListener(listener);
      Future<List<Map<String, Object?>>> exchange(
        List<int> bytes, {
        String? code,
        String? id,
      }) async {
        final frames = await rawPosixExchange(ep.addressPath, <List<int>>[
          bytes,
          <int>[0x0A],
        ]);
        expect(frames, isNotEmpty, reason: 'expected an error frame');
        final last = frames.last;
        expect(last['op'], 'error');
        expect(last['id'], id);
        expect(last['code'], code ?? BridgeLimits.badFrameCode);
        return frames;
      }

      await exchange(utf8.encode('{not json'));
      await exchange(utf8.encode('[]'));
      await exchange(
        utf8.encode(
          jsonEncode(helloMap()).replaceFirst('"v":1', '"v":1,"extra":true'),
        ),
      );
      await exchange(
        utf8.encode(
          jsonEncode(<String, Object?>{
            'op': 'call',
            'id': 5,
            'command': 'places',
            'args': <String, Object?>{},
          }),
        ),
      );
      await exchange(
        utf8.encode(jsonEncode(<String, Object?>{'op': 'ping'})),
        code: BridgeLimits.badFrameCode,
      ); // missing hello
      await exchange(
        utf8.encode('${jsonEncode(helloMap())}\n${jsonEncode(helloMap())}'),
      );
      await exchange(
        utf8.encode(
          '${jsonEncode(helloMap(mode: 'mcp'))}\n'
          '${jsonEncode(<String, Object?>{'op': 'settings', 'id': 's', 'action': 'status', 'args': <String, Object?>{}})}',
        ),
        id: 's',
      );
    },
  );

  test(
    'too-large client frame gets a too_large error frame and closes',
    () async {
      if (Platform.isWindows) return;
      final ep = endpoint();
      final listener = await ep.listen();
      trackListener(listener);
      final padding = 'a' * (BridgeLimits.maxClientFrameBytes + 10);
      final line = utf8.encode(
        jsonEncode(<String, Object?>{
          'op': 'call',
          'id': 'big',
          'command': 'places',
          'args': <String, Object?>{'padding': padding},
        }),
      );
      expect(line.length, greaterThan(BridgeLimits.maxClientFrameBytes));
      final frames = await rawPosixExchange(ep.addressPath, <List<int>>[line]);
      expect(frames, isNotEmpty);
      expect(frames.last['op'], 'error');
      expect(frames.last['code'], BridgeLimits.tooLargeCode);
      // The listener still accepts another client afterwards. The raw
      // oversize client was the first emitted connection.
      final connections = StreamIterator<BridgeConnection>(
        listener.connections,
      );
      await nextConnection(connections);
      final client = (await ep.connect())!;
      trackConnection(client);
      final server = await nextConnection(connections);
      trackConnection(server);
      final serverFrames = StreamIterator<Map<String, Object?>>(server.frames);
      await client.send(helloMap(name: 'after-big'));
      expect(
        (ClientFrame.parse(await nextFrame(serverFrames)) as BridgeHelloFrame)
            .name,
        'after-big',
      );
    },
  );

  test(
    'Windows named pipe: malformed, unknown-key and too-large frames get error frames',
    () async {
      if (!Platform.isWindows) return;
      final ep = endpoint();
      final listener = await ep.listen();
      trackListener(listener);
      Future<List<Map<String, Object?>>> rawWindows(String text) async {
        final rootPath = packageRoot();
        final helperPath =
            '$rootPath${Platform.pathSeparator}test${Platform.pathSeparator}'
            'support${Platform.pathSeparator}helper.dart';
        final process = await Process.start(
          Platform.resolvedExecutable,
          <String>['run', helperPath, 'raw-windows', root.path],
          workingDirectory: rootPath,
        );
        final out = StringBuffer();
        final err = StringBuffer();
        final outSub = process.stdout.transform(utf8.decoder).listen(out.write);
        final errSub = process.stderr.transform(utf8.decoder).listen(err.write);
        process.stdin.write(base64Encode(utf8.encode(text)));
        await process.stdin.close();
        var code = -999;
        try {
          code = await process.exitCode.timeout(const Duration(seconds: 10));
        } on TimeoutException {
          process.kill();
          try {
            await process.exitCode.timeout(const Duration(seconds: 3));
          } catch (_) {}
        }
        await outSub.cancel();
        await errSub.cancel();
        expect(
          code,
          0,
          reason: 'helper exit $code\nstdout: $out\nstderr: $err',
        );
        final dataLine = out
            .toString()
            .split('\n')
            .firstWhere(
              (line) => line.startsWith('DATA '),
              orElse: () => 'DATA ',
            );
        final bytes = base64Decode(dataLine.substring(5).trim());
        final frames = <Map<String, Object?>>[];
        for (final line in const LineSplitter().convert(utf8.decode(bytes))) {
          if (line.isEmpty) continue;
          frames.add(Map<String, Object?>.from(jsonDecode(line) as Map));
        }
        return frames;
      }

      final malformed = await rawWindows('{not json\n');
      expect(malformed, isNotEmpty);
      expect(malformed.last['op'], 'error');
      expect(malformed.last['code'], BridgeLimits.badFrameCode);

      final unknownKey = await rawWindows(
        '${jsonEncode(<String, Object?>{...helloMap(), 'extra': true})}\n',
      );
      expect(unknownKey, isNotEmpty);
      expect(unknownKey.last['op'], 'error');
      expect(unknownKey.last['code'], BridgeLimits.badFrameCode);

      final bigLine = jsonEncode(<String, Object?>{
        'op': 'call',
        'id': 'big',
        'command': 'places',
        'args': <String, Object?>{
          'padding': 'a' * (BridgeLimits.maxClientFrameBytes + 10),
        },
      });
      final tooLarge = await rawWindows(bigLine);
      expect(tooLarge, isNotEmpty);
      expect(tooLarge.last['op'], 'error');
      expect(tooLarge.last['code'], BridgeLimits.tooLargeCode);
    },
    timeout: const Timeout(Duration(seconds: 120)),
  );

  test(
    '200 Windows connections and listeners close with pending reads and unread large writes',
    () async {
      if (!Platform.isWindows) return;
      final ep = endpoint();
      for (var i = 0; i < 190; i++) {
        final listener = await ep.listen();
        final connections = StreamIterator<BridgeConnection>(
          listener.connections,
        );
        final client = (await ep.connect())!;
        final hasConnection = await connections.moveNext().timeout(
          const Duration(seconds: 5),
          onTimeout: () =>
              throw StateError('connection $i not accepted in 5 s'),
        );
        expect(hasConnection, isTrue, reason: 'connection $i not accepted');
        await listener.close();
        await client.close();
        await connections.cancel();
      }

      final listener = await ep.listen();
      final received = <BridgeConnection>[];
      final subscription = listener.connections.listen(received.add);
      final rawHandles = <int>[];
      try {
        for (var i = 0; i < 10; i++) {
          int? handle;
          final deadline = DateTime.now().add(const Duration(seconds: 10));
          while (handle == null && DateTime.now().isBefore(deadline)) {
            handle = openRawWindowsPipeClient(ep.addressPath);
            if (handle == null) {
              await Future<void>.delayed(const Duration(milliseconds: 5));
            }
          }
          expect(handle, isNotNull, reason: 'raw client $i did not connect');
          rawHandles.add(handle!);
        }
        final acceptDeadline = DateTime.now().add(const Duration(seconds: 10));
        while (received.length < 10 &&
            DateTime.now().isBefore(acceptDeadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
        expect(received, hasLength(10));
        final bigFrame = BridgeResultFrame(
          id: 'big',
          data: <String, Object?>{'padding': 'x' * (1024 * 1024)},
          truncated: false,
          cursor: null,
        ).toJson();
        for (final connection in received) {
          unawaited(connection.send(bigFrame).then((_) {}, onError: (_) {}));
        }
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await listener.close();
        await Future.wait(
          received.map((connection) async {
            try {
              await connection.close().timeout(const Duration(seconds: 15));
            } catch (_) {}
          }),
        );
      } finally {
        for (final handle in rawHandles) {
          closeRawWindowsPipeClient(handle);
        }
        await subscription.cancel();
        try {
          await listener.close();
        } catch (_) {}
      }
    },
    timeout: const Timeout(Duration(seconds: 300)),
  );

  test(
    'raw split UTF-8 frame and several frames in one chunk are parsed',
    () async {
      if (Platform.isWindows) return;
      final ep = endpoint();
      final listener = await ep.listen();
      trackListener(listener);
      final connections = StreamIterator<BridgeConnection>(
        listener.connections,
      );
      final socket = await RawSocket.connect(
        InternetAddress(ep.addressPath, type: InternetAddressType.unix),
        0,
        timeout: const Duration(seconds: 3),
      );
      try {
        final server = await nextConnection(connections);
        trackConnection(server);
        final serverFrames = StreamIterator<Map<String, Object?>>(
          server.frames,
        );
        final helloText =
            '${jsonEncode(helloMap(name: 'caf\u00e9 \u65e5\u672c\u8a9e'))}\n';
        final helloBytes = utf8.encode(helloText);
        // Split inside the two-byte UTF-8 sequence of e-acute.
        final eAcute = utf8.encode('\u00e9');
        final splitAt = _indexOfSublist(helloBytes, eAcute) + 1;
        expect(splitAt, greaterThan(0));
        socket.write(helloBytes.sublist(0, splitAt));
        await Future<void>.delayed(const Duration(milliseconds: 20));
        socket.write(helloBytes.sublist(splitAt));
        final hello = ClientFrame.parse(await nextFrame(serverFrames));
        expect(
          (hello as BridgeHelloFrame).name,
          'caf\u00e9 \u65e5\u672c\u8a9e',
        );

        final chunk = utf8.encode(
          '${jsonEncode(const BridgePingFrame().toJson())}\n'
          '${jsonEncode(const BridgeCancelFrame(id: 'c9').toJson())}\n'
          '${jsonEncode(<String, Object?>{'op': 'settings', 'id': 's1', 'action': 'status', 'args': <String, Object?>{}})}\n',
        );
        var offset = 0;
        while (offset < chunk.length) {
          final written = socket.write(chunk, offset);
          if (written <= 0) {
            await Future<void>.delayed(const Duration(milliseconds: 5));
            continue;
          }
          offset += written;
        }
        expect(await nextFrame(serverFrames), <String, Object?>{'op': 'ping'});
        expect(
          (ClientFrame.parse(await nextFrame(serverFrames))
                  as BridgeCancelFrame)
              .id,
          'c9',
        );
        expect(
          (ClientFrame.parse(await nextFrame(serverFrames))
                  as BridgeSettingsFrame)
              .action,
          'status',
        );
        await server.send(const BridgePongFrame().toJson());
        await Future<void>.delayed(const Duration(milliseconds: 50));
      } finally {
        try {
          await socket.close();
        } catch (_) {}
      }
    },
  );
}

int _indexOfSublist(List<int> haystack, List<int> needle) {
  for (var i = 0; i <= haystack.length - needle.length; i++) {
    var ok = true;
    for (var j = 0; j < needle.length; j++) {
      if (haystack[i + j] != needle[j]) {
        ok = false;
        break;
      }
    }
    if (ok) return i;
  }
  return -1;
}

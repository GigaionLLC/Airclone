import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:airclone_ipc/airclone_ipc.dart';
import 'package:test/test.dart';

import 'support/test_support.dart';

bool _dockerUsable() {
  if (!Platform.isLinux) return false;
  try {
    final result = Process.runSync(
      'docker',
      <String>['info'],
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    );
    return result.exitCode == 0;
  } catch (_) {
    return false;
  }
}

Set<int> _tcpInodes() {
  final inodes = <int>{};
  for (final file in <String>['/proc/net/tcp', '/proc/net/tcp6']) {
    final path = File(file);
    if (!path.existsSync()) continue;
    for (final line in path.readAsLinesSync().skip(1)) {
      final fields = line.trim().split(RegExp(r'\s+'));
      if (fields.length > 9) {
        final inode = int.tryParse(fields[9]);
        if (inode != null) inodes.add(inode);
      }
    }
  }
  return inodes;
}

Set<int> _processSocketInodes() {
  final inodes = <int>{};
  final entries = Directory('/proc/self/fd').listSync(followLinks: false);
  for (final entry in entries) {
    try {
      final target = Link(entry.path).targetSync();
      final match = RegExp(r'^socket:\[(\d+)\]$').firstMatch(target);
      if (match != null) {
        final inode = int.tryParse(match.group(1)!);
        if (inode != null) inodes.add(inode);
      }
    } catch (_) {}
  }
  return inodes;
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

  BridgeEndpoint endpoint() => endpointForRoot(root.path);

  test(
    'connect returns null when the folder or socket does not exist',
    () async {
      final ep = endpoint();
      expect(await ep.connect(), isNull);
      Directory(ep.folderPath).createSync(recursive: true);
      if (!Platform.isWindows) testChmod(ep.folderPath, 0x1C0);
      expect(await ep.connect(), isNull);
    },
  );

  test('folder with wrong rights is refused', () async {
    if (Platform.isWindows) return;
    final ep = endpoint();
    Directory(ep.folderPath).createSync(recursive: true);
    testChmod(ep.folderPath, 0x1ED); // 0755
    await expectLater(
      ep.listen(),
      throwsA(
        isA<BridgeException>().having(
          (e) => e.message,
          'message',
          contains('0700'),
        ),
      ),
    );
    expect(testLstat(ep.addressPath), isNull);
    await expectLater(ep.connect(), throwsA(isA<BridgeException>()));
  });

  test(
    'a Flatpak endpoint uses the app runtime dir with the same owner rules',
    () async {
      if (!Platform.isLinux) return;
      final marker = File('${root.path}/.flatpak-info')
        ..writeAsStringSync('[Application]\n');
      final ep = BridgeEndpoint.forThisUser(
        operatingSystem: 'linux',
        environment: <String, String>{
          'XDG_RUNTIME_DIR': root.path,
          'FLATPAK_ID': 'com.gigaionllc.airclone',
        },
        flatpakInfoPath: marker.path,
      );
      expect(
        ep.folderPath,
        '${root.path}/app/com.gigaionllc.airclone/airclone',
      );
      final listener = await ep.listen();
      final folder = testLstat(ep.folderPath);
      expect(folder, isNotNull);
      expect(folder!.isDirectory, isTrue);
      expect(folder.permissions, 0x1C0);
      final socket = testLstat(ep.addressPath);
      expect(socket, isNotNull);
      expect(socket!.isSocket, isTrue);
      expect(socket.permissions, 0x180);
      await listener.close();
      testChmod(ep.folderPath, 0x1ED);
      await expectLater(
        ep.listen(),
        throwsA(
          isA<BridgeException>().having(
            (e) => e.message,
            'message',
            contains('0700'),
          ),
        ),
      );
    },
  );

  test('folder that is a link is refused', () async {
    if (Platform.isWindows) return;
    final ep = endpoint();
    final target = Directory('${root.path}/target')..createSync();
    testChmod(target.path, 0x1C0);
    Directory(ep.folderPath).parent.createSync(recursive: true);
    Link(ep.folderPath).createSync(target.path);
    await expectLater(
      ep.listen(),
      throwsA(
        isA<BridgeException>().having(
          (e) => e.message,
          'message',
          contains('link'),
        ),
      ),
    );
    expect(Directory(target.path).listSync(), isEmpty);
    await expectLater(ep.connect(), throwsA(isA<BridgeException>()));
  });

  test('folder that is a file is refused', () async {
    if (Platform.isWindows) return;
    final ep = endpoint();
    Directory(ep.folderPath).parent.createSync(recursive: true);
    File(ep.folderPath).writeAsStringSync('not a directory');
    await expectLater(
      ep.listen(),
      throwsA(
        isA<BridgeException>().having(
          (e) => e.message,
          'message',
          contains('not a directory'),
        ),
      ),
    );
  });

  test('socket path that is a link or a file is refused', () async {
    if (Platform.isWindows) return;
    final ep = endpoint();
    Directory(ep.folderPath).createSync(recursive: true);
    testChmod(ep.folderPath, 0x1C0);
    final target = File('${root.path}/target')..writeAsStringSync('x');
    Link(ep.addressPath).createSync(target.path);
    await expectLater(
      ep.listen(),
      throwsA(
        isA<BridgeException>().having(
          (e) => e.message,
          'message',
          contains('link'),
        ),
      ),
    );
    await expectLater(ep.connect(), throwsA(isA<BridgeException>()));
    Link(ep.addressPath).deleteSync();
    File(ep.addressPath).writeAsStringSync('x');
    await expectLater(
      ep.listen(),
      throwsA(
        isA<BridgeException>().having(
          (e) => e.message,
          'message',
          contains('not a socket'),
        ),
      ),
    );
    await expectLater(ep.connect(), throwsA(isA<BridgeException>()));
  });

  test(
    'a socket with wrong permissions: live says in use, crash leftover is replaced',
    () async {
      if (Platform.isWindows) return;
      final ep = endpoint();
      final helper = await startHelper(<String>['server', root.path]);
      final stat = testLstat(ep.addressPath);
      expect(stat, isNotNull);
      expect(stat!.isSocket, isTrue);
      expect(stat.permissions, 0x180);
      expect(testChmod(ep.addressPath, 0x1B6), 0); // 0666
      // A live listener is still in use, whatever its socket rights are.
      await expectLater(ep.listen(), throwsA(isA<BridgeInUseException>()));
      // During the bind->chmod gap the app is not ready: nobody listening yet.
      expect(await ep.connect(), isNull);
      // With the listener dead the socket is an unanswered leftover of this
      // user; listen replaces it and sets 0600 again.
      helper.process.kill();
      await helper.exitCode.timeout(const Duration(seconds: 5));
      await helper.stop();
      expect(await ep.connect(), isNull);
      final listener = await ep.listen();
      cleanups.add(listener.close);
      final replaced = testLstat(ep.addressPath);
      expect(replaced, isNotNull);
      expect(replaced!.isSocket, isTrue);
      expect(replaced.permissions, 0x180);
      final connections = StreamIterator<BridgeConnection>(
        listener.connections,
      );
      final client = (await ep.connect())!;
      cleanups.add(client.close);
      final hasConnection = await connections.moveNext().timeout(
        const Duration(seconds: 5),
      );
      expect(hasConnection, isTrue);
      final server = connections.current;
      cleanups.add(server.close);
      final serverFrames = StreamIterator<Map<String, Object?>>(server.frames);
      await client.send(<String, Object?>{
        'v': 1,
        'op': 'hello',
        'client': <String, Object?>{'name': 'after-bad-perms', 'version': '1'},
        'mode': 'cli',
        'only': null,
      });
      final has = await serverFrames.moveNext().timeout(
        const Duration(seconds: 5),
      );
      expect(has, isTrue);
      expect(serverFrames.current['op'], 'hello');
    },
  );

  test(
    'second user is refused and peer uid is checked (Linux, docker)',
    () async {
      if (!Platform.isLinux) return;
      if (!_dockerUsable()) {
        markTestSkipped('docker is not available');
        return;
      }
      final ep = endpoint();
      final listener = await ep.listen();
      cleanups.add(listener.close);
      final folder = ep.folderPath;
      String nodeConnect(String path) =>
          '''
const net = require('net');
const s = net.createConnection({path: '$path'});
let got = false;
s.on('connect', () => {
  s.write(JSON.stringify({v:1,op:'hello',client:{name:'other',version:'1'},mode:'mcp',only:null}) + '\\n');
});
s.on('data', (d) => { got = true; console.log('DATA ' + d.toString().trim()); process.exit(0); });
s.on('error', (e) => { console.log('ERR ' + e.code); process.exit(0); });
s.on('close', () => { console.log(got ? 'CLOSED_AFTER_DATA' : 'CLOSED'); process.exit(0); });
setTimeout(() => { console.log('TIMEOUT'); process.exit(0); }, 1500);
''';
      final normal = Process.runSync(
        'docker',
        <String>[
          'run',
          '--rm',
          '--user',
          '65534:65534',
          '-v',
          '$folder:/sock:ro',
          'node:22-alpine',
          'node',
          '-e',
          nodeConnect('/sock/bridge.sock'),
        ],
        stdoutEncoding: utf8,
        stderrEncoding: utf8,
      );
      final normalOut = '${normal.stdout}\n${normal.stderr}';
      expect(normalOut, isNot(contains('CONNECTED')));
      expect(normalOut, isNot(contains('DATA ')));
      expect(
        normalOut,
        anyOf(
          contains('EACCES'),
          contains('Permission denied'),
          contains('ENOENT'),
        ),
        reason: normalOut,
      );

      // Even when the filesystem lets another user reach the socket, the peer
      // uid check must drop the connection without emitting it to the app.
      final received = <BridgeConnection>[];
      final sub = listener.connections.listen(received.add);
      cleanups.add(sub.cancel);
      expect(testChmod(folder, 0x1C1), 0); // 0711
      expect(testChmod(ep.addressPath, 0x1B6), 0); // 0666
      try {
        final peer = Process.runSync(
          'docker',
          <String>[
            'run',
            '--rm',
            '--user',
            '65534:65534',
            '-v',
            '$folder:/sock:ro',
            'node:22-alpine',
            'node',
            '-e',
            nodeConnect('/sock/bridge.sock'),
          ],
          stdoutEncoding: utf8,
          stderrEncoding: utf8,
        );
        final peerOut = '${peer.stdout}\n${peer.stderr}';
        expect(peerOut, isNot(contains('DATA ')), reason: peerOut);
        await Future<void>.delayed(const Duration(milliseconds: 500));
        expect(
          received,
          isEmpty,
          reason: 'peer uid mismatch must not reach the app',
        );
      } finally {
        testChmod(ep.addressPath, 0x180);
        testChmod(folder, 0x1C0);
      }
    },
  );

  test('no TCP listener is opened (Linux)', () async {
    if (!Platform.isLinux) return;
    final before = _processSocketInodes();
    final ep = endpoint();
    final listener = await ep.listen();
    cleanups.add(listener.close);
    final tcp = _tcpInodes();
    final after = _processSocketInodes();
    final fresh = after.difference(before);
    expect(fresh, isNotEmpty);
    expect(
      fresh.intersection(tcp),
      isEmpty,
      reason: 'a bridge socket fd is a TCP socket',
    );
    final unixLines = File('/proc/net/unix').readAsLinesSync();
    expect(
      unixLines.any((line) => line.contains(ep.addressPath)),
      isTrue,
      reason: 'listener socket is not in /proc/net/unix',
    );
  });

  test('macOS socket path longer than 103 bytes is refused clearly', () async {
    if (!Platform.isMacOS) return;
    final longHome = '/tmp/${'a' * 70}';
    final ep = BridgeEndpoint.forThisUser(
      environment: <String, String>{'HOME': longHome},
      operatingSystem: 'macos',
    );
    expect(utf8.encode(ep.addressPath).length, greaterThan(103));
    await expectLater(
      ep.listen(),
      throwsA(
        isA<BridgeException>().having(
          (e) => e.message,
          'message',
          contains('103'),
        ),
      ),
    );
    await expectLater(
      ep.connect(),
      throwsA(
        isA<BridgeException>().having(
          (e) => e.message,
          'message',
          contains('103'),
        ),
      ),
    );
  });
}

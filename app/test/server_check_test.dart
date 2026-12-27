/// The questions to a server before a login goes there, with small servers of
/// this test on this computer.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:airclone/src/state/quick/server_check.dart';
import 'package:flutter_test/flutter_test.dart';

/// A real one, of a server that was made for this.
const _key =
    'AAAAC3NzaC1lZDI1NTE5AAAAIC8DzDbck3oQgzDFnomLgecZZFLEzdW6kwxcg8texYAi';

List<int> _n(int n) => [n >> 24 & 255, n >> 16 & 255, n >> 8 & 255, n & 255];
List<int> _s(List<int> b) => [..._n(b.length), ...b];
List<int> _packet(List<int> m) {
  final fill = 16 - (m.length + 5) % 8;
  return [..._n(m.length + fill + 1), fill, ...m, ...List.filled(fill, 7)];
}

List<int> _hello(String kex) => _packet([
  20,
  ...List.filled(16, 1),
  ..._s(ascii.encode(kex)),
  for (var i = 0; i < 9; i++) ..._s(ascii.encode('none')),
  0,
  0,
  0,
  0,
  0,
]);

/// Answers the first connection with [talk], and gives the port.
Future<int> _serve(
  Future<void> Function(Socket, StreamIterator<Uint8List>) talk,
) async {
  final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  addTearDown(server.close);
  server.listen((s) {
    unawaited(talk(s, StreamIterator(s)).catchError((_) {}));
    s.done.ignore();
  });
  return server.port;
}

void main() {
  test('reads the key of an SSH server, in whatever pieces it comes', () async {
    final port = await _serve((s, from) async {
      s.add(ascii.encode('Welcome!\r\nSSH-2.0-Test\r\n'));
      await from.moveNext();
      // Together with a message that means nothing.
      final all = [
        ..._packet([2, 0, 0, 0, 0]),
        ..._hello('sntrup761x25519-sha512,curve25519-sha256'),
      ];
      for (var i = 0; i < all.length; i += 11) {
        s.add(all.sublist(i, (i + 11).clamp(0, all.length)));
        await s.flush();
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
      s.add(
        _packet([
          31,
          ..._s(base64.decode(_key)),
          ..._s(List.filled(32, 9)),
          ..._s([1]),
        ]),
      );
    });
    final key = await readHostKey('127.0.0.1', port);
    expect(key.line, 'ssh-ed25519 $_key');
    expect(
      key.fingerprint,
      'SHA256:mS/lV6Caf2c9+bgZ3wZWyOAaV4pTB3oDQIam//dmMI0',
    );
  });

  test('says when there is no key to be read', () async {
    final web = await _serve(
      (s, _) async => s.add(ascii.encode('SSH-1.5-Old\r\n')),
    );
    await expectLater(
      readHostKey('127.0.0.1', web),
      throwsA(isA<KeyUnreadable>()),
    );
    final other = await _serve((s, _) async {
      s.add([...ascii.encode('SSH-2.0-X\r\n'), ..._hello('something-new')]);
    });
    await expectLater(
      readHostKey('127.0.0.1', other),
      throwsA(isA<KeyUnreadable>()),
    );
    final huge = await _serve((s, _) async {
      s.add([...ascii.encode('SSH-2.0-X\r\n'), 0x7f, 0xff, 0xff, 0xff, 4]);
    });
    await expectLater(
      readHostKey('127.0.0.1', huge),
      throwsA(isA<KeyUnreadable>()),
    );
    final gone = await _serve((s, _) async => s.destroy());
    await expectLater(readHostKey('127.0.0.1', gone), throwsA(anything));
  });

  test('a server that hangs up in the middle leaves no stray error', () async {
    for (final (hello, ask) in [
      ('SSH-2.0-X\r\n', readHostKey),
      ('220 hi\r\n', ftpCanEncrypt),
    ]) {
      final port = await _serve((s, _) async {
        s.done.ignore();
        s.add(ascii.encode(hello));
        await s.flush();
        s.destroy();
      });
      for (var i = 0; i < 100; i++) {
        await expectLater(ask('127.0.0.1', port), throwsA(anything));
      }
    }
  });

  test(
    'asks an FTP server whether it encrypts, and says nothing else',
    () async {
      for (final (answer, can) in [
        ('234 Go on', true),
        ('530 Please login with USER and PASS.', false),
        ('502 Not implemented', false),
      ]) {
        final said = StringBuffer();
        final port = await _serve((s, from) async {
          s.add(ascii.encode('220-Welcome\r\n220 to it\r\n'));
          await from.moveNext();
          said.write(ascii.decode(from.current));
          s.add(ascii.encode('$answer\r\n'));
        });
        expect(await ftpCanEncrypt('127.0.0.1', port), can, reason: answer);
        expect('$said', 'AUTH TLS\r\n');
      }
    },
  );
}

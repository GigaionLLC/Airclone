/// What can be found out about a server before a password goes there.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'quick_login.dart' show bareHost;

/// The key that an SSH server is known by.
@immutable
class HostKey {
  const HostKey(this.blob);
  final Uint8List blob;

  String get type => ascii.decode(_sshText(blob, 0).$1);

  /// As rclone's `host_keys` and the file `known_hosts` have it.
  String get line => '$type ${base64.encode(blob)}';

  /// As `ssh` shows it.
  String get fingerprint =>
      'SHA256:${base64.encode(sha256.convert(blob).bytes).replaceAll('=', '')}';
}

/// The server answered, but not so that its key can be read.
class KeyUnreadable implements Exception {
  const KeyUnreadable(this.why);
  final String why;
  @override
  String toString() => why;
}

const _wait = Duration(seconds: 15);

const _keyTypes =
    'ssh-ed25519,ecdsa-sha2-nistp256,ecdsa-sha2-nistp384,ecdsa-sha2-nistp521,'
    'rsa-sha2-512,rsa-sha2-256,ssh-rsa';
const _exchanges = [
  'curve25519-sha256',
  'curve25519-sha256@libssh.org',
  'ecdh-sha2-nistp256',
  'diffie-hellman-group14-sha256',
  'diffie-hellman-group14-sha1',
];
const _ciphers =
    'aes128-ctr,aes256-ctr,aes128-gcm@openssh.com,aes256-gcm@openssh.com,'
    'chacha20-poly1305@openssh.com,aes128-cbc';
const _macs = 'hmac-sha2-256,hmac-sha2-512,hmac-sha1';

Future<Socket> _connect(String host, int port) async {
  final socket = await Socket.connect(bareHost(host), port, timeout: _wait);
  // A server that hangs up while something is sent to it says so twice: to the
  // reader, which answers the question, and here, where nobody listens.
  socket.done.ignore();
  return socket;
}

/// Asks an SSH server for its key, as every SSH program does first, and hangs up.
/// Nothing is agreed on and nothing is sent about the user.
///
/// It proves nothing yet: whether the server also has the secret half is checked by
/// rclone, which gets this key and refuses every other one.
Future<HostKey> readHostKey(String host, int port) async {
  final socket = await _connect(host, port);
  final from = _Incoming(socket);
  try {
    return await _askKey(socket, from).timeout(_wait);
  } finally {
    from.close();
    socket.destroy();
  }
}

Future<HostKey> _askKey(Socket socket, _Incoming from) async {
  socket.add(ascii.encode('SSH-2.0-Airclone\r\n'));
  // Some servers greet with a few lines before it.
  for (var i = 0; ; i++) {
    final line = await from.line();
    if (line.startsWith('SSH-2.') || line.startsWith('SSH-1.99')) break;
    if (line.startsWith('SSH-') || i > 50) {
      throw const KeyUnreadable('This is no SSH server.');
    }
  }
  final random = Random.secure();
  Uint8List noise(int n) =>
      Uint8List.fromList([for (var i = 0; i < n; i++) random.nextInt(256)]);
  void send(List<int> message) {
    var fill = 8 - (message.length + 5) % 8;
    if (fill < 4) fill += 8;
    socket.add([
      ..._number(message.length + fill + 1),
      fill,
      ...message,
      ...noise(fill),
    ]);
  }

  List<int> text(String t) => [..._number(t.length), ...ascii.encode(t)];

  send([
    20, // KEXINIT
    ...noise(16),
    ...text(_exchanges.join(',')),
    ...text(_keyTypes),
    for (final list in [_ciphers, _ciphers, _macs, _macs, 'none', 'none'])
      ...text(list),
    ...text(''),
    ...text(''),
    0, 0, 0, 0, 0,
  ]);
  final theirs = await _next(from, 20);
  final offered = ascii.decode(_sshText(theirs, 17).$1).split(',').toSet();
  final way = _exchanges.where(offered.contains).firstOrNull;
  if (way == null) {
    throw const KeyUnreadable('The server speaks only a newer or older SSH.');
  }
  // Any valid number will do, as nothing is decrypted with it.
  final List<int> ours = way.startsWith('curve')
      ? [9, ...List.filled(31, 0)]
      : way.startsWith('ecdh')
      ? _p256Base
      : [1 + random.nextInt(126), ...noise(254)];
  send([30, ..._number(ours.length), ...ours]);
  final reply = await _next(from, 31);
  return HostKey(Uint8List.fromList(_sshText(reply, 1).$1));
}

/// The message with this number, past those that may come in between.
Future<Uint8List> _next(_Incoming from, int kind) async {
  while (true) {
    final head = await from.bytes(5);
    final size = ByteData.sublistView(head).getUint32(0);
    if (size < 2 || size > 256 * 1024 || head[4] >= size) {
      throw const KeyUnreadable('The server sent something unexpected.');
    }
    final body = await from.bytes(size - 1);
    final message = Uint8List.sublistView(body, 0, size - 1 - head[4]);
    if (message.isEmpty) continue;
    if (message[0] == kind) return message;
    if (message[0] == 1) {
      throw const KeyUnreadable('The server ended the connection.');
    }
  }
}

List<int> _number(int n) => [
  n >> 24 & 255,
  n >> 16 & 255,
  n >> 8 & 255,
  n & 255,
];

/// A text with its length in front, at [at], and where it ends.
(Uint8List, int) _sshText(Uint8List from, int at) {
  if (at + 4 > from.length) {
    throw const KeyUnreadable('The server sent something unexpected.');
  }
  final size = ByteData.sublistView(from).getUint32(at);
  final end = at + 4 + size;
  if (end > from.length) {
    throw const KeyUnreadable('The server sent something unexpected.');
  }
  return (Uint8List.sublistView(from, at + 4, end), end);
}

/// The base point of the curve P-256.
final _p256Base = [
  for (final m in RegExp('..').allMatches(
    '046b17d1f2e12c4247f8bce6e563a440f277037d812deb33a0f4a13945d898c296'
    '4fe342e2fe1a7f9b8ee7eb4a7c0f9e162bce33576b315ececbb6406837bf51f5',
  ))
    int.parse(m[0]!, radix: 16),
];

/// What comes in, to be read in pieces.
class _Incoming {
  _Incoming(Stream<Uint8List> from) {
    _sub = from.listen(
      (more) {
        _have.add(more);
        _wake();
      },
      onError: (Object e) {
        _failed = e;
        _wake();
      },
      onDone: () {
        _failed ??= const KeyUnreadable('The server ended the connection.');
        _wake();
      },
      cancelOnError: true,
    );
  }

  late final StreamSubscription<Uint8List> _sub;
  final _have = BytesBuilder(copy: false);
  Object? _failed;
  Completer<void>? _waiting;

  void _wake() {
    _waiting?.complete();
    _waiting = null;
  }

  Future<void> _more() {
    if (_failed case final e?) throw e;
    return (_waiting ??= Completer<void>()).future;
  }

  Uint8List _take(int n) {
    final all = _have.takeBytes();
    _have.add(Uint8List.sublistView(all, n));
    return Uint8List.sublistView(all, 0, n);
  }

  Future<Uint8List> bytes(int n) async {
    while (_have.length < n) {
      await _more();
    }
    return _take(n);
  }

  Future<String> line() async {
    while (true) {
      final end = _have.toBytes().indexOf(10);
      if (end >= 0) {
        return latin1.decode(_take(end + 1)).trimRight();
      }
      if (_have.length > 8192) {
        throw const KeyUnreadable('This is no SSH server.');
      }
      await _more();
    }
  }

  void close() => unawaited(_sub.cancel());
}

/// Whether an FTP server can encrypt. Asked before anything about the user is sent.
Future<bool> ftpCanEncrypt(String host, int port) async {
  final socket = await _connect(host, port);
  final from = _Incoming(socket);
  try {
    // An answer can have several lines; the last one has a space after the number.
    Future<String> answer() async {
      while (true) {
        final line = await from.line();
        if (RegExp(r'^\d{3}( |$)').hasMatch(line)) return line;
      }
    }

    return await () async {
      final hello = await answer();
      if (!hello.startsWith('2')) {
        throw SocketException('The server said: $hello');
      }
      socket.add(ascii.encode('AUTH TLS\r\n'));
      return (await answer()).startsWith('234');
    }().timeout(_wait);
  } finally {
    from.close();
    socket.destroy();
  }
}

typedef ServerChecks = ({
  Future<HostKey> Function(String host, int port) hostKey,
  Future<bool> Function(String host, int port) canEncrypt,
});

final serverChecksProvider = Provider<ServerChecks>(
  (_) => (hostKey: readHostKey, canEncrypt: ftpCanEncrypt),
);

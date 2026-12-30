import 'dart:async';
import 'dart:io';

import 'package:airclone_rc/airclone_rc.dart';
import 'package:test/test.dart';

/// An engine older than 1.75: config/oauthstop does not exist.
class _NoOAuthStop implements RcloneClient {
  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    if (method == 'config/oauthstop') {
      throw RcloneException(
        method,
        'couldn\'t find method "config/oauthstop"',
        statusCode: 404,
      );
    }
    throw StateError(method);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// An engine that has config/oauthstop and answers it.
class _HasOAuthStop implements RcloneClient {
  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async => <String, dynamic>{};

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('cancelOAuth', () {
    test('uses config/oauthstop when the engine has it', () async {
      expect(await cancelOAuth(_HasOAuthStop()), isTrue);
    });

    test('a loopback response (even 400) counts as cancelled', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((req) async {
        req.response.statusCode = 400;
        await req.response.close();
      });
      expect(
        await cancelOAuth(
          _NoOAuthStop(),
          probe: Uri.parse('http://127.0.0.1:${server.port}/'),
        ),
        isTrue,
      );
    });

    test('a connection closed before the headers count as cancelled', () async {
      // rclone's handler writes its answer and sends on the result channel;
      // configSetup then returns and defer server.Stop() may close the socket
      // before the response headers are flushed (rclone < 1.75 race).
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server.close);
      server.listen((socket) {
        socket.listen((_) => socket.destroy());
      });
      expect(
        await cancelOAuth(
          _NoOAuthStop(),
          probe: Uri.parse('http://127.0.0.1:${server.port}/'),
        ),
        isTrue,
      );
    });

    test('nothing listening (connection refused) is not cancelled', () async {
      final probe = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = probe.port;
      await probe.close();
      expect(
        await cancelOAuth(
          _NoOAuthStop(),
          probe: Uri.parse('http://127.0.0.1:$port/'),
        ),
        isFalse,
      );
    });
  });
}

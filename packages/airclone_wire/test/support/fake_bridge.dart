import 'dart:async';
import 'dart:convert';
import 'dart:io';

typedef FakeFrameHandler =
    Future<void> Function(FakeSession session, Map<String, Object?> frame);

class FakeSession {
  final Socket _socket;
  final List<Map<String, Object?>> received = [];
  bool closed = false;
  Future<void> _writes = Future<void>.value();

  FakeSession(this._socket);

  void record(Map<String, Object?> frame) => received.add(frame);

  Future<void> send(Map<String, Object?> frame) {
    final next = _writes.then((_) async {
      if (closed) return;
      _socket.add(utf8.encode('${jsonEncode(frame)}\n'));
      await _socket.flush();
    });
    _writes = next.catchError((Object _) {});
    return next;
  }

  Future<void> sendResult(
    String id,
    Map<String, Object?> data, {
    bool truncated = false,
    String? cursor,
  }) => send({
    'op': 'result',
    'id': id,
    'data': data,
    'truncated': truncated,
    'cursor': cursor,
  });

  Future<void> sendError(String id, String code, String message) =>
      send({'op': 'error', 'id': id, 'code': code, 'message': message});

  Future<void> sendProgress(
    String id,
    num done, {
    num? total,
    String? message,
  }) => send({
    'op': 'progress',
    'id': id,
    'done': done,
    'total': total,
    'message': message ?? '',
  });

  Future<void> sendAsking(String id) => send({'op': 'asking', 'id': id});

  Future<void> sendOutput(String id, String stream, List<int> bytes) => send({
    'op': 'output',
    'id': id,
    'stream': stream,
    'data': base64Encode(bytes),
  });

  Future<void> close() async {
    if (closed) return;
    closed = true;
    try {
      await _socket.close();
    } catch (_) {}
  }
}

class FakeBridgeApp {
  final Directory root;
  ServerSocket? _server;
  final List<FakeSession> _sessions = [];
  List<FakeSession> get sessions => _sessions;

  FakeFrameHandler? onCall;
  FakeFrameHandler? onSettings;
  FutureOr<void> Function(FakeSession session, Map<String, Object?> frame)?
  onCancel;
  Future<void> Function(FakeSession session, Map<String, Object?> hello)?
  onHello;
  bool assistant = true;
  bool cli = true;
  String appVersion = '1.4.0';
  String? warning;

  FakeBridgeApp(this.root);

  String get socketPath => '${root.path}/airclone/bridge.sock';

  Future<void> start() async {
    final dir = Directory('${root.path}/airclone');
    await dir.create(recursive: true);
    if (!Platform.isWindows) {
      await Process.run('chmod', ['700', dir.path]);
    }
    try {
      await File(socketPath).delete();
    } catch (_) {}
    _server = await ServerSocket.bind(
      InternetAddress(socketPath, type: InternetAddressType.unix),
      0,
    );
    if (!Platform.isWindows) {
      await Process.run('chmod', ['600', socketPath]);
    }
    _server!.listen(_accept);
  }

  void _accept(Socket socket) {
    final session = FakeSession(socket);
    _sessions.add(session);
    final lines = socket
        .cast<List<int>>()
        .transform(utf8.decoder)
        .transform(const LineSplitter());
    lines.listen(
      (line) {
        if (line.trim().isEmpty) return;
        final decoded = jsonDecode(line);
        if (decoded is! Map) return;
        final frame = decoded.cast<String, Object?>();
        session.record(frame);
        unawaited(
          Future<void>.sync(() async {
            await _handle(session, frame);
          }),
        );
      },
      onDone: () {
        session.closed = true;
      },
      onError: (Object _) {
        session.closed = true;
      },
    );
  }

  Future<void> _handle(FakeSession session, Map<String, Object?> frame) async {
    final op = frame['op'];
    if (op == 'hello') {
      if (onHello != null) {
        await onHello!(session, frame);
      } else {
        await session.send({
          'op': 'welcome',
          'v': 1,
          'app': appVersion,
          'assistant': assistant,
          'cli': cli,
          if (warning != null) 'warning': warning,
        });
      }
      return;
    }
    if (op == 'ping') {
      await session.send({'op': 'pong'});
      return;
    }
    if (op == 'call') {
      final handler = onCall;
      if (handler != null) {
        await handler(session, frame);
      } else {
        await session.sendError('${frame['id']}', 'not_found', 'Not found.');
      }
      return;
    }
    if (op == 'settings') {
      final handler = onSettings;
      if (handler != null) {
        await handler(session, frame);
      } else {
        await session.sendResult('${frame['id']}', _defaultStatus());
      }
      return;
    }
    if (op == 'cancel') {
      await onCancel?.call(session, frame);
      return;
    }
  }

  static Map<String, Object?> _defaultStatus() => {
    'enabled': true,
    'cliEnabled': true,
    'damaged': false,
    'unknownVersion': false,
    'places': [
      {
        'id': 'p_3fa9c2d18a01',
        'name': 'Google Drive',
        'kind': 'cloud',
        'type': 'drive',
        'permissions': ['look', 'read'],
        'shared': false,
        'paused': false,
      },
    ],
  };

  Future<void> close() async {
    await _server?.close();
    for (final session in _sessions) {
      await session.close();
    }
  }
}

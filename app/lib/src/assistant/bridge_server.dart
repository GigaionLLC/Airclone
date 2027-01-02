/// Takes what programs outside send to the core, and nothing that is not written
/// exactly as agreed.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show visibleForTesting;

import 'bridge.dart';
import 'core.dart';
import 'errors.dart';
import 'gate.dart';
import 'look_actions.dart';
import 'settings.dart';

class BridgeServer {
  BridgeServer(
    this._core,
    this._listener, {
    required this.version,
    this.helloTime = const Duration(seconds: 10),
  }) {
    _sub = _listener.connections.listen((c) {
      late final _Session session;
      session = _Session(this, c, onEnd: () => _sessions.remove(session));
      _sessions.add(session);
      session.start(tooMany: _sessions.length > mostConnections);
    });
  }

  static const mostConnections = 16;

  final AssistantCore _core;
  final BridgeListener _listener;
  final String version;
  final Duration helloTime;
  final _sessions = <_Session>{};
  late final StreamSubscription<BridgeConnection> _sub;

  Future<void> close() async {
    await _sub.cancel();
    await _listener.close();
    await Future.wait([for (final s in _sessions.toList()) s.end()]);
  }
}

/// Not as agreed. The connection ends with it.
class _Malformed implements Exception {
  const _Malformed();
}

/// What a program calls itself, fit for a list or a question, which puts it in
/// quotes: on one line, and with no sign that ends those, hides or turns around
/// what comes after it.
@visibleForTesting
String shownName(String said) {
  final clean = said.replaceAll(
    RegExp(r'[\p{C}\p{Zl}\p{Zp}“”„"]', unicode: true),
    '',
  );
  return String.fromCharCodes(clean.trim().runes.take(80));
}

class _Session {
  _Session(this._server, this._connection, {required this.onEnd});

  final BridgeServer _server;
  final BridgeConnection _connection;
  final void Function() onEnd;

  AssistantCore get _core => _server._core;

  static const mostCalls = 8;

  /// So that the program knows that it is not forgotten.
  static const askingEvery = Duration(seconds: 5);

  StreamSubscription<Map<String, Object?>>? _sub;
  Timer? _waiting;
  Caller? _caller;
  final _running = <String, CallStop>{};
  var _ended = false;

  /// What the program has not taken yet. One that takes nothing would fill the
  /// memory with it.
  var _unsent = 0;
  static const mostUnsent = 100;

  void start({required bool tooMany}) {
    if (tooMany) {
      unawaited(_refuse(AssistantCode.busy));
      return;
    }
    _waiting = Timer(_server.helloTime, end);
    _sub = _connection.frames.listen(
      (frame) {
        if (_ended) return;
        try {
          _take(frame);
        } on _Malformed {
          unawaited(_refuse(AssistantCode.badRequest));
        }
      },
      // Too long, or not JSON.
      onError: (Object _) => unawaited(_refuse(AssistantCode.badRequest)),
      onDone: end,
    );
  }

  Future<void> _refuse(AssistantCode code) async {
    if (_ended) return;
    final said = {'code': code.wire, 'message': code.text};
    await _send(
      _caller == null
          ? {'op': 'refused', ...said}
          : {'op': 'error', 'id': null, ...said},
    );
    await end();
  }

  /// Gives up all that this program has asked for.
  Future<void> end() async {
    if (_ended) return;
    _ended = true;
    _waiting?.cancel();
    onEnd();
    for (final stop in _running.values.toList()) {
      stop.stop(AssistantCode.cancelled);
    }
    await _sub?.cancel();
    try {
      await _connection.close();
    } catch (_) {
      // It was gone already.
    }
  }

  Future<void> _send(Map<String, Object?> frame) async {
    if (_ended) return;
    if (_unsent >= mostUnsent) return end();
    _unsent++;
    try {
      await _connection.send(frame);
    } catch (_) {
      unawaited(end());
    } finally {
      _unsent--;
    }
  }

  static T _get<T>(Map<String, Object?> frame, String key) {
    final value = frame[key];
    if (!frame.containsKey(key) || value is! T) throw const _Malformed();
    return value;
  }

  static void _only(Map<String, Object?> frame, Set<String> keys) {
    if (frame.length != keys.length || !frame.keys.every(keys.contains)) {
      throw const _Malformed();
    }
  }

  static String _id(Map<String, Object?> frame) {
    final id = _get<String>(frame, 'id');
    if (id.isEmpty || id.length > 64) throw const _Malformed();
    return id;
  }

  void _take(Map<String, Object?> frame) {
    final op = frame['op'];
    final caller = _caller;
    if (caller == null) {
      if (op != 'hello') throw const _Malformed();
      return _hello(frame);
    }
    switch (op) {
      case 'call':
        _only(frame, const {'op', 'id', 'command', 'args'});
        final command = _get<String>(frame, 'command');
        final args = _get<Map>(frame, 'args').cast<String, Object?>();
        _run(
          _id(frame),
          (stop, progress) =>
              _core.call(caller, command, args, stop: stop, progress: progress),
        );
      case 'settings' when caller.cli:
        _only(frame, const {'op', 'id', 'action', 'args'});
        final action = _get<String>(frame, 'action');
        final args = _get<Map>(frame, 'args').cast<String, Object?>();
        _run(_id(frame), (_, _) => _core.changeSettings(caller, action, args));
      case 'cancel':
        _only(frame, const {'op', 'id'});
        // It can have ended just now.
        _running[_id(frame)]?.stop(AssistantCode.cancelled);
      case 'ping':
        _only(frame, const {'op'});
        unawaited(_send(const {'op': 'pong'}));
      default:
        throw const _Malformed();
    }
  }

  void _hello(Map<String, Object?> frame) {
    _only(frame, const {'v', 'op', 'client', 'mode', 'only'});
    final client = _get<Map>(frame, 'client').cast<String, Object?>();
    _only(client, const {'name', 'version'});
    final name = _get<String>(client, 'name');
    final version = _get<String>(client, 'version');
    final mode = _get<String>(frame, 'mode');
    if (_get<int>(frame, 'v') != 1 || !const {'cli', 'mcp'}.contains(mode)) {
      throw const _Malformed();
    }
    _caller = Caller(
      name: shownName('$name $version'),
      cli: mode == 'cli',
      only: switch (_get<Object?>(frame, 'only')) {
        null => null,
        'look' => AssistantSet.lookOnly.allow,
        'read' => AssistantSet.lookAndRead.allow,
        _ => throw const _Malformed(),
      },
    );
    _waiting?.cancel();
    unawaited(() async {
      final now = await _core.settings.load();
      String? warning;
      if (mode == 'cli') {
        try {
          final said = await _server._core.engineWarning?.call();
          final line = said?.trim();
          if (line != null && line.isNotEmpty) warning = line;
        } catch (_) {
          // A warning is best-effort; the welcome must still arrive.
        }
      }
      await _send({
        'op': 'welcome',
        'v': 1,
        'app': _server.version,
        'assistant': now.enabled,
        'cli': now.cliEnabled,
        'warning': ?warning,
      });
    }());
  }

  void _run(
    String id,
    Future<Answer> Function(CallStop stop, Progress progress) work,
  ) {
    if (_running.containsKey(id)) throw const _Malformed();
    if (_running.length >= mostCalls) {
      unawaited(_error(id, const AssistantError(AssistantCode.busy)));
      return;
    }
    final stop = _running[id] = CallStop();
    stop.output = (stream, bytes) => _send({
      'op': 'output',
      'id': id,
      'stream': stream,
      'data': base64Encode(bytes),
    });
    final since = Stopwatch()..start();
    void progress(int done, int? total, String message) {
      if (stop.stopped || since.elapsedMilliseconds < 250) return;
      since.reset();
      unawaited(
        _send({
          'op': 'progress',
          'id': id,
          'done': done,
          'total': total,
          'message': message,
        }),
      );
    }

    Timer? asking;
    void tell() {
      asking?.cancel();
      asking = null;
      if (!stop.asking.value) return;
      void say() => unawaited(_send({'op': 'asking', 'id': id}));
      say();
      asking = Timer.periodic(askingEvery, (_) => say());
    }

    stop.asking.addListener(tell);
    unawaited(() async {
      try {
        final answer = await work(stop, progress);
        _running.remove(id);
        await _send({
          'op': 'result',
          'id': id,
          'data': answer.data,
          'truncated': answer.truncated,
          'cursor': answer.cursor,
        });
      } on AssistantError catch (e) {
        _running.remove(id);
        await _error(id, e);
      } catch (_) {
        // Nothing should come here. Its text is not for outside.
        _running.remove(id);
        await _error(id, const AssistantError(AssistantCode.engine));
      }
    }());
  }

  Future<void> _error(String id, AssistantError e) => _send({
    'op': 'error',
    'id': id,
    'code': e.code.wire,
    'message': e.message,
  });
}

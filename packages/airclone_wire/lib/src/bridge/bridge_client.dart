import 'dart:async';
import 'dart:convert';

import '../exit_codes.dart';
import '../wire_error.dart';
import 'package:airclone_ipc/airclone_ipc.dart';

class BridgeCallResult {
  final Map<String, Object?> data;
  final bool truncated;
  final String? cursor;

  const BridgeCallResult({
    required this.data,
    this.truncated = false,
    this.cursor,
  });
}

class BridgeCall {
  final String id;
  final Future<BridgeCallResult> result;
  final BridgeClient _client;

  BridgeCall._(this.id, this.result, this._client);

  /// Sends a typed cancel for this call and completes it as cancelled.
  void cancel([String message = 'Cancelled.']) {
    _client._cancelCall(id, message, sendCancel: true);
  }
}

class _PendingCall {
  final Completer<BridgeCallResult> completer;
  final void Function(Map<String, Object?> frame)? onProgress;
  final void Function()? onAsking;
  final FutureOr<void> Function(String stream, List<int> bytes)? onOutput;
  Timer? timer;

  _PendingCall({
    required this.completer,
    this.onProgress,
    this.onAsking,
    this.onOutput,
  });
}

class BridgeClient {
  final BridgeEndpoint endpoint;
  final String mode; // cli or mcp
  final String? only; // look, read or null
  String clientName;
  String clientVersion;
  final Future<void> Function()? spawnHost;
  final Duration retryWindow;
  final Duration retryDelay;
  final Duration welcomeTimeout;

  /// Called once per client if Airclone includes a warning in its welcome.
  final void Function(String warning)? onWarning;

  BridgeConnection? _connection;
  StreamSubscription<Map<String, Object?>>? _subscription;
  Future<void>? _connecting;
  bool _connected = false;
  bool _warned = false;
  Completer<Map<String, Object?>>? _welcome;
  int _idCounter = 0;
  final Map<String, _PendingCall> _pending = {};

  String? appVersion;
  bool assistant = false;
  bool cli = false;

  BridgeClient({
    required this.endpoint,
    required this.mode,
    this.only,
    this.clientName = 'airclone-cli',
    this.clientVersion = '1.5.0',
    this.spawnHost,
    this.retryWindow = const Duration(seconds: 15),
    this.retryDelay = const Duration(milliseconds: 100),
    this.welcomeTimeout = const Duration(seconds: 15),
    this.onWarning,
  });

  bool get isConnected => _connected;

  Future<void> ensureConnected() {
    if (_connected) return Future<void>.value();
    final inFlight = _connecting;
    if (inFlight != null) return inFlight;
    final future = _connect();
    _connecting = future;
    return future.whenComplete(() {
      if (identical(_connecting, future)) _connecting = null;
    });
  }

  Future<void> _connect() async {
    BridgeConnection? connection;
    try {
      connection = await endpoint.connect();
    } on WireError {
      rethrow;
    } catch (error) {
      throw WireError(
        'host_unavailable',
        'Airclone is not reachable on this computer.',
        exitCodeOverride: CliExit.refused,
      );
    }
    if (connection == null) {
      if (spawnHost == null) {
        throw WireError(
          kCouldNotStartCode,
          'Airclone is not running.',
          exitCodeOverride: CliExit.usage,
        );
      }
      await spawnHost!();
      final deadline = DateTime.now().add(retryWindow);
      while (connection == null) {
        if (DateTime.now().isAfter(deadline)) {
          throw WireError(
            kCouldNotStartCode,
            'Could not start Airclone: no bridge answered.',
            exitCodeOverride: CliExit.usage,
          );
        }
        await Future<void>.delayed(retryDelay);
        try {
          connection = await endpoint.connect();
        } catch (_) {
          connection = null;
        }
      }
    }

    final active = connection;
    _connection = active;
    final welcome = Completer<Map<String, Object?>>();
    _welcome = welcome;
    _subscription = active.frames.listen(
      _onFrame,
      onError: (Object error, StackTrace stackTrace) => _onClosed(),
      onDone: _onClosed,
      cancelOnError: false,
    );
    try {
      await active.send({
        'v': 1,
        'op': 'hello',
        'client': {'name': clientName, 'version': clientVersion},
        'mode': mode,
        'only': only,
      });
      final first = await welcome.future.timeout(welcomeTimeout);
      final op = first['op'];
      if (op == 'refused') {
        final code = first['code'] is String
            ? first['code'] as String
            : 'refused';
        final message = first['message'] is String
            ? first['message'] as String
            : 'Airclone refused the connection.';
        throw WireError(code, message);
      }
      if (op != 'welcome') {
        throw WireError(
          'host_unavailable',
          'Airclone gave an unexpected answer.',
          exitCodeOverride: CliExit.refused,
        );
      }
      appVersion = first['app'] is String ? first['app'] as String : null;
      assistant = first['assistant'] == true;
      cli = first['cli'] == true;
      final warning = first['warning'];
      if (warning is String && !_warned) {
        final line = warning.trim();
        if (line.isNotEmpty) {
          _warned = true;
          onWarning?.call(line);
        }
      }
      if (mode == 'mcp' && !assistant) {
        throw WireError(
          'off',
          'Assistant access is off in Airclone Settings → Assistant access.',
        );
      }
      _connected = true;
      _welcome = null;
    } catch (error) {
      _connected = false;
      _welcome = null;
      await _subscription?.cancel();
      _subscription = null;
      _connection = null;
      try {
        await active.close();
      } catch (_) {
        // Best effort.
      }
      rethrow;
    }
  }

  void _onFrame(Map<String, Object?> frame) {
    final op = frame['op'];
    if (op == 'welcome' || op == 'refused') {
      final welcome = _welcome;
      if (welcome != null && !welcome.isCompleted) welcome.complete(frame);
      return;
    }
    final id = frame['id'];
    if (id is! String) return;
    final pending = _pending[id];
    if (pending == null) return;
    switch (op) {
      case 'progress':
        pending.onProgress?.call(frame);
      case 'asking':
        pending.onAsking?.call();
      case 'output':
        final handler = pending.onOutput;
        if (handler == null) return;
        final stream = frame['stream'];
        final data = frame['data'];
        if ((stream != 'out' && stream != 'err') || data is! String) return;
        final List<int> bytes;
        try {
          bytes = base64Decode(data);
        } on FormatException {
          return;
        }
        final sub = _subscription;
        if (sub == null) return;
        // One at a time, pausing the socket while the reader takes it: a slow
        // reader becomes back pressure instead of memory.
        sub.pause();
        unawaited(
          Future<void>.sync(
            () => handler(stream as String, bytes),
          ).catchError((Object _) {}).whenComplete(() {
            if (identical(_subscription, sub)) sub.resume();
          }),
        );
      case 'result':
        _pending.remove(id);
        pending.timer?.cancel();
        final dataValue = frame['data'];
        final data = dataValue is Map
            ? dataValue.cast<String, Object?>()
            : <String, Object?>{};
        final truncated = frame['truncated'] == true;
        final cursor =
            frame['cursor'] is String && (frame['cursor'] as String).isNotEmpty
            ? frame['cursor'] as String
            : null;
        if (!pending.completer.isCompleted) {
          pending.completer.complete(
            BridgeCallResult(data: data, truncated: truncated, cursor: cursor),
          );
        }
      case 'error':
        _pending.remove(id);
        pending.timer?.cancel();
        final code = frame['code'] is String
            ? frame['code'] as String
            : 'engine';
        final message = frame['message'] is String
            ? frame['message'] as String
            : 'Airclone reported an error.';
        final approval = frame['approval'] is String
            ? frame['approval'] as String
            : null;
        if (!pending.completer.isCompleted) {
          pending.completer.completeError(
            WireError(code, message, approval: approval),
          );
        }
    }
  }

  void _onClosed() {
    if (_connection == null && !_connected) return;
    _connected = false;
    _connection = null;
    _subscription = null;
    final welcome = _welcome;
    _welcome = null;
    if (welcome != null && !welcome.isCompleted) {
      welcome.completeError(
        WireError(
          'host_unavailable',
          'Airclone is no longer running.',
          exitCodeOverride: CliExit.refused,
        ),
      );
    }
    final pending = Map<String, _PendingCall>.from(_pending);
    _pending.clear();
    for (final entry in pending.values) {
      entry.timer?.cancel();
      if (!entry.completer.isCompleted) {
        entry.completer.completeError(
          WireError(
            'host_unavailable',
            'Airclone is no longer running.',
            exitCodeOverride: CliExit.refused,
          ),
        );
      }
    }
  }

  Future<BridgeCall> startCall(
    String command,
    Map<String, Object?> args, {
    void Function(Map<String, Object?> frame)? onProgress,
    void Function()? onAsking,
    FutureOr<void> Function(String stream, List<int> bytes)? onOutput,
  }) async {
    await ensureConnected();
    final id = 'c${++_idCounter}';
    final completer = Completer<BridgeCallResult>();
    final pending = _PendingCall(
      completer: completer,
      onProgress: onProgress,
      onAsking: onAsking,
      onOutput: onOutput,
    );
    _pending[id] = pending;
    final connection = _connection;
    if (connection == null) {
      _pending.remove(id);
      throw const WireError(
        'host_unavailable',
        'Airclone is no longer running.',
      );
    }
    try {
      await connection.send({
        'op': 'call',
        'id': id,
        'command': command,
        'args': args,
      });
    } catch (_) {
      _pending.remove(id);
      if (!completer.isCompleted) {
        completer.completeError(
          const WireError('host_unavailable', 'Airclone is no longer running.'),
        );
      }
      _onClosed();
    }
    return BridgeCall._(id, completer.future, this);
  }

  Future<BridgeCallResult> call(
    String command,
    Map<String, Object?> args, {
    void Function(Map<String, Object?> frame)? onProgress,
    void Function()? onAsking,
    FutureOr<void> Function(String stream, List<int> bytes)? onOutput,
    Duration? timeout,
  }) async {
    final call = await startCall(
      command,
      args,
      onProgress: onProgress,
      onAsking: onAsking,
      onOutput: onOutput,
    );
    if (timeout != null) {
      final pending = _pending[call.id];
      if (pending != null) {
        final seconds = timeout.inSeconds;
        final label = seconds > 0
            ? 'Timed out after ${_formatSeconds(timeout)}.'
            : 'Timed out.';
        pending.timer = Timer(timeout, () {
          _cancelCall(call.id, label, sendCancel: true);
        });
      }
    }
    return call.result;
  }

  Future<BridgeCallResult> settings(
    String action,
    Map<String, Object?> args,
  ) async {
    await ensureConnected();
    final id = 's${++_idCounter}';
    final completer = Completer<BridgeCallResult>();
    _pending[id] = _PendingCall(completer: completer);
    final connection = _connection;
    if (connection == null) {
      _pending.remove(id);
      throw const WireError(
        'host_unavailable',
        'Airclone is no longer running.',
      );
    }
    try {
      await connection.send({
        'op': 'settings',
        'id': id,
        'action': action,
        'args': args,
      });
    } catch (_) {
      _pending.remove(id);
      if (!completer.isCompleted) {
        completer.completeError(
          const WireError('host_unavailable', 'Airclone is no longer running.'),
        );
      }
      _onClosed();
    }
    return completer.future;
  }

  void _cancelCall(String id, String message, {required bool sendCancel}) {
    final pending = _pending.remove(id);
    if (pending == null) return;
    pending.timer?.cancel();
    if (!pending.completer.isCompleted) {
      pending.completer.completeError(
        WireError('cancelled', message, exitCodeOverride: CliExit.failed),
      );
    }
    if (sendCancel) {
      final connection = _connection;
      if (connection != null) {
        unawaited(
          connection.send({'op': 'cancel', 'id': id}).catchError((Object _) {}),
        );
      }
    }
  }

  Future<void> close() async {
    _connected = false;
    _welcome = null;
    final connection = _connection;
    _connection = null;
    await _subscription?.cancel();
    _subscription = null;
    try {
      await connection?.close();
    } catch (_) {
      // Best effort.
    }
  }
}

String _formatSeconds(Duration duration) {
  if (duration.inMilliseconds % 1000 == 0) {
    return '${duration.inSeconds} seconds';
  }
  return '${duration.inMilliseconds} milliseconds';
}

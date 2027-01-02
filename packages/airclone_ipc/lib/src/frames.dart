/// The frozen frame contract of the local bridge.
///
/// One JSON object per line. Every frame is parsed strictly: unknown keys,
/// missing keys and wrong types are errors, never ignored.
library;

import 'dart:convert';

class BridgeLimits {
  BridgeLimits._();

  static const int version = 1;
  static const int maxClientFrameBytes = 1024 * 1024;
  static const int maxAppFrameBytes = 4 * 1024 * 1024;
  static const int maxIdLength = 64;

  /// Bounds of command-line console calls. They keep the whole JSON frame well
  /// under [maxClientFrameBytes] even when every character is escaped.
  static const int maxConsoleWords = 100;
  static const int maxConsoleWordChars = 4096;
  static const int maxConsoleTotalChars = 65536;
  static const int maxConsoleCwdChars = 4096;

  /// Most decoded bytes one output frame carries.
  static const int maxOutputBytes = 64 * 1024;

  static const String badFrameCode = 'bad_frame';
  static const String tooLargeCode = 'too_large';

  static const List<String> modes = <String>['cli', 'mcp'];
  static const List<String> onlyScopes = <String>['look', 'read'];
  static const List<String> settingsActions = <String>[
    'status',
    'mcp.allow',
    'mcp.deny',
    'mcp.off',
    'cli.on',
    'cli.off',
  ];
}

/// A frame failed strict parsing or could not be encoded.
class BridgeFrameException implements Exception {
  const BridgeFrameException(
    this.message, {
    this.code = BridgeLimits.badFrameCode,
  });

  final String code;
  final String message;

  @override
  String toString() => 'BridgeFrameException($code): $message';
}

/// Base of every typed bridge frame.
sealed class BridgeFrame {
  const BridgeFrame();

  String get op;

  Map<String, Object?> toJson();
}

/// Frames sent by a client (thin client) to the app.
sealed class ClientFrame extends BridgeFrame {
  const ClientFrame();

  /// Strictly parses a decoded JSON value as a client->app frame.
  static ClientFrame parse(Object? value) {
    final map = _asObject(value);
    final op = _string(map, 'op');
    switch (op) {
      case 'hello':
        _checkKeys(map, const {'v', 'op', 'client', 'mode', 'only'});
        final v = _int(map, 'v');
        if (v != BridgeLimits.version) {
          throw const BridgeFrameException('unsupported frame version');
        }
        final client = _asObjectField(map, 'client');
        _checkKeys(client, const {'name', 'version'});
        final name = _string(client, 'name');
        final version = _string(client, 'version');
        final mode = _string(map, 'mode');
        if (!BridgeLimits.modes.contains(mode)) {
          throw const BridgeFrameException('invalid hello mode');
        }
        final onlyValue = map['only'];
        final String? only;
        if (onlyValue == null) {
          only = null;
        } else if (onlyValue is String &&
            BridgeLimits.onlyScopes.contains(onlyValue)) {
          only = onlyValue;
        } else {
          throw const BridgeFrameException('invalid hello only value');
        }
        return BridgeHelloFrame(
          name: name,
          version: version,
          mode: mode,
          only: only,
        );
      case 'call':
        _checkKeys(map, const {'op', 'id', 'command', 'args'});
        final id = _id(map);
        final command = _string(map, 'command');
        if (command.isEmpty) {
          throw const BridgeFrameException('call command is empty');
        }
        return BridgeCallFrame(
          id: id,
          command: command,
          args: _asObjectField(map, 'args'),
        );
      case 'cancel':
        _checkKeys(map, const {'op', 'id'});
        return BridgeCancelFrame(id: _id(map));
      case 'settings':
        _checkKeys(map, const {'op', 'id', 'action', 'args'});
        final action = _string(map, 'action');
        if (!BridgeLimits.settingsActions.contains(action)) {
          throw const BridgeFrameException('invalid settings action');
        }
        return BridgeSettingsFrame(
          id: _id(map),
          action: action,
          args: _asObjectField(map, 'args'),
        );
      case 'ping':
        _checkKeys(map, const {'op'});
        return const BridgePingFrame();
      default:
        throw const BridgeFrameException('unknown frame op');
    }
  }
}

/// Frames sent by the app to a client.
sealed class AppFrame extends BridgeFrame {
  const AppFrame();

  /// Strictly parses a decoded JSON value as an app->client frame.
  static AppFrame parse(Object? value) {
    final map = _asObject(value);
    final op = _string(map, 'op');
    switch (op) {
      case 'welcome':
        final hasWarning = map.containsKey('warning');
        _checkKeys(map, {
          'op',
          'v',
          'app',
          'assistant',
          'cli',
          if (hasWarning) 'warning',
        });
        final v = _int(map, 'v');
        if (v != BridgeLimits.version) {
          throw const BridgeFrameException('unsupported frame version');
        }
        return BridgeWelcomeFrame(
          app: _string(map, 'app'),
          assistant: _bool(map, 'assistant'),
          cli: _bool(map, 'cli'),
          warning: hasWarning ? _string(map, 'warning') : null,
        );
      case 'refused':
        _checkKeys(map, const {'op', 'code', 'message'});
        return BridgeRefusedFrame(
          code: _string(map, 'code'),
          message: _string(map, 'message'),
        );
      case 'progress':
        _checkKeys(map, const {'op', 'id', 'done', 'total', 'message'});
        final done = _int(map, 'done');
        if (done < 0) {
          throw const BridgeFrameException('progress done is negative');
        }
        final totalValue = map['total'];
        final int? total;
        if (totalValue == null) {
          total = null;
        } else if (totalValue is int && totalValue >= 0) {
          total = totalValue;
        } else {
          throw const BridgeFrameException('invalid progress total');
        }
        return BridgeProgressFrame(
          id: _id(map),
          done: done,
          total: total,
          message: _string(map, 'message'),
        );
      case 'asking':
        _checkKeys(map, const {'op', 'id'});
        return BridgeAskingFrame(id: _id(map));
      case 'output':
        _checkKeys(map, const {'op', 'id', 'stream', 'data'});
        final stream = _string(map, 'stream');
        if (stream != 'out' && stream != 'err') {
          throw const BridgeFrameException('invalid output stream');
        }
        final data = _string(map, 'data');
        final List<int> bytes;
        try {
          bytes = base64Decode(data);
        } on FormatException {
          throw const BridgeFrameException('output data is not base64');
        }
        if (bytes.length > BridgeLimits.maxOutputBytes) {
          throw const BridgeFrameException('output frame is too large');
        }
        return BridgeOutputFrame(id: _id(map), stream: stream, data: data);
      case 'result':
        _checkKeys(map, const {'op', 'id', 'data', 'truncated', 'cursor'});
        final cursorValue = map['cursor'];
        final String? cursor;
        if (cursorValue == null) {
          cursor = null;
        } else if (cursorValue is String) {
          cursor = cursorValue;
        } else {
          throw const BridgeFrameException('invalid result cursor');
        }
        return BridgeResultFrame(
          id: _id(map),
          data: _asObjectField(map, 'data'),
          truncated: _bool(map, 'truncated'),
          cursor: cursor,
        );
      case 'error':
        _checkKeys(map, const {'op', 'id', 'code', 'message'});
        final idValue = map['id'];
        final String? id;
        if (idValue == null) {
          id = null;
        } else if (idValue is String) {
          _checkId(idValue);
          id = idValue;
        } else {
          throw const BridgeFrameException('error id has the wrong type');
        }
        return BridgeErrorFrame(
          id: id,
          code: _string(map, 'code'),
          message: _string(map, 'message'),
        );
      case 'pong':
        _checkKeys(map, const {'op'});
        return const BridgePongFrame();
      default:
        throw const BridgeFrameException('unknown frame op');
    }
  }
}

class BridgeHelloFrame extends ClientFrame {
  const BridgeHelloFrame({
    required this.name,
    required this.version,
    required this.mode,
    required this.only,
  });

  final String name;
  final String version;
  final String mode;
  final String? only;

  @override
  String get op => 'hello';

  @override
  Map<String, Object?> toJson() => <String, Object?>{
    'v': BridgeLimits.version,
    'op': 'hello',
    'client': <String, Object?>{'name': name, 'version': version},
    'mode': mode,
    'only': only,
  };
}

class BridgeCallFrame extends ClientFrame {
  const BridgeCallFrame({
    required this.id,
    required this.command,
    required this.args,
  });

  final String id;
  final String command;
  final Map<String, Object?> args;

  @override
  String get op => 'call';

  @override
  Map<String, Object?> toJson() => <String, Object?>{
    'op': 'call',
    'id': id,
    'command': command,
    'args': args,
  };
}

class BridgeCancelFrame extends ClientFrame {
  const BridgeCancelFrame({required this.id});

  final String id;

  @override
  String get op => 'cancel';

  @override
  Map<String, Object?> toJson() => <String, Object?>{'op': 'cancel', 'id': id};
}

class BridgeSettingsFrame extends ClientFrame {
  const BridgeSettingsFrame({
    required this.id,
    required this.action,
    required this.args,
  });

  final String id;
  final String action;
  final Map<String, Object?> args;

  @override
  String get op => 'settings';

  @override
  Map<String, Object?> toJson() => <String, Object?>{
    'op': 'settings',
    'id': id,
    'action': action,
    'args': args,
  };
}

class BridgePingFrame extends ClientFrame {
  const BridgePingFrame();

  @override
  String get op => 'ping';

  @override
  Map<String, Object?> toJson() => <String, Object?>{'op': 'ping'};
}

class BridgeWelcomeFrame extends AppFrame {
  const BridgeWelcomeFrame({
    required this.app,
    required this.assistant,
    required this.cli,
    this.warning,
  });

  final String app;
  final bool assistant;
  final bool cli;

  /// Optional one-line engine warning for `airclone-cli`, printed on stderr.
  final String? warning;

  @override
  String get op => 'welcome';

  @override
  Map<String, Object?> toJson() => <String, Object?>{
    'op': 'welcome',
    'v': BridgeLimits.version,
    'app': app,
    'assistant': assistant,
    'cli': cli,
    if (warning != null) 'warning': warning,
  };
}

class BridgeRefusedFrame extends AppFrame {
  const BridgeRefusedFrame({required this.code, required this.message});

  final String code;
  final String message;

  @override
  String get op => 'refused';

  @override
  Map<String, Object?> toJson() => <String, Object?>{
    'op': 'refused',
    'code': code,
    'message': message,
  };
}

class BridgeProgressFrame extends AppFrame {
  const BridgeProgressFrame({
    required this.id,
    required this.done,
    required this.total,
    required this.message,
  });

  final String id;
  final int done;
  final int? total;
  final String message;

  @override
  String get op => 'progress';

  @override
  Map<String, Object?> toJson() => <String, Object?>{
    'op': 'progress',
    'id': id,
    'done': done,
    'total': total,
    'message': message,
  };
}

class BridgeAskingFrame extends AppFrame {
  const BridgeAskingFrame({required this.id});

  final String id;

  @override
  String get op => 'asking';

  @override
  Map<String, Object?> toJson() => <String, Object?>{'op': 'asking', 'id': id};
}

class BridgeOutputFrame extends AppFrame {
  const BridgeOutputFrame({
    required this.id,
    required this.stream,
    required this.data,
  });

  final String id;

  /// `out` or `err`.
  final String stream;

  /// Base64 of the bytes.
  final String data;

  List<int> get bytes => base64Decode(data);

  @override
  String get op => 'output';

  @override
  Map<String, Object?> toJson() => <String, Object?>{
    'op': 'output',
    'id': id,
    'stream': stream,
    'data': data,
  };
}

class BridgeResultFrame extends AppFrame {
  const BridgeResultFrame({
    required this.id,
    required this.data,
    required this.truncated,
    required this.cursor,
  });

  final String id;
  final Map<String, Object?> data;
  final bool truncated;
  final String? cursor;

  @override
  String get op => 'result';

  @override
  Map<String, Object?> toJson() => <String, Object?>{
    'op': 'result',
    'id': id,
    'data': data,
    'truncated': truncated,
    'cursor': cursor,
  };
}

class BridgeErrorFrame extends AppFrame {
  const BridgeErrorFrame({
    required this.id,
    required this.code,
    required this.message,
  });

  /// Null only when the offending frame had no usable request id.
  final String? id;
  final String code;
  final String message;

  @override
  String get op => 'error';

  @override
  Map<String, Object?> toJson() => <String, Object?>{
    'op': 'error',
    'id': id,
    'code': code,
    'message': message,
  };
}

class BridgePongFrame extends AppFrame {
  const BridgePongFrame();

  @override
  String get op => 'pong';

  @override
  Map<String, Object?> toJson() => <String, Object?>{'op': 'pong'};
}

Map<String, Object?> _asObject(Object? value) {
  if (value is! Map) {
    throw const BridgeFrameException('frame is not a JSON object');
  }
  final out = <String, Object?>{};
  for (final entry in value.entries) {
    final key = entry.key;
    if (key is! String) {
      throw const BridgeFrameException('frame object has a non-string key');
    }
    out[key] = entry.value;
  }
  return out;
}

Map<String, Object?> _asObjectField(Map<String, Object?> map, String key) {
  if (!map.containsKey(key)) {
    throw BridgeFrameException('frame is missing a required key: $key');
  }
  final value = map[key];
  if (value is! Map) {
    throw BridgeFrameException('frame field $key must be an object');
  }
  return _asObject(value);
}

void _checkKeys(Map<String, Object?> map, Set<String> allowed) {
  for (final key in map.keys) {
    if (!allowed.contains(key)) {
      throw BridgeFrameException('frame has an unknown key: $key');
    }
  }
  for (final key in allowed) {
    if (!map.containsKey(key)) {
      throw BridgeFrameException('frame is missing a required key: $key');
    }
  }
}

String _string(Map<String, Object?> map, String key) {
  final value = map[key];
  if (value is! String) {
    throw BridgeFrameException('frame field $key must be a string');
  }
  return value;
}

int _int(Map<String, Object?> map, String key) {
  final value = map[key];
  if (value is! int) {
    throw BridgeFrameException('frame field $key must be an integer');
  }
  return value;
}

bool _bool(Map<String, Object?> map, String key) {
  final value = map[key];
  if (value is! bool) {
    throw BridgeFrameException('frame field $key must be a boolean');
  }
  return value;
}

String _id(Map<String, Object?> map) {
  if (!map.containsKey('id')) {
    throw const BridgeFrameException('frame is missing a required key: id');
  }
  final value = map['id'];
  if (value is! String) {
    throw const BridgeFrameException('frame field id must be a string');
  }
  _checkId(value);
  return value;
}

void _checkId(String id) {
  if (id.isEmpty) {
    throw const BridgeFrameException('frame id is empty');
  }
  if (id.length > BridgeLimits.maxIdLength) {
    throw const BridgeFrameException('frame id is too long');
  }
}

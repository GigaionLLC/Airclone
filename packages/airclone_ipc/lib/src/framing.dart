import 'dart:convert';
import 'dart:typed_data';

import 'frames.dart';

/// Splits a byte stream into newline-delimited frames and enforces the
/// per-direction frame size limit.
class BridgeLineDecoder {
  BridgeLineDecoder({required this.maxBytes});

  final int maxBytes;
  Uint8List _data = Uint8List(0);
  int _length = 0;

  /// Up to here there is no newline, so nothing is looked at twice.
  int _searched = 0;

  bool get hasPartialFrame => _length > 0;

  List<Uint8List> add(List<int> chunk) {
    if (chunk.isEmpty) return const <Uint8List>[];
    _append(chunk);
    final lines = <Uint8List>[];
    var consumed = 0;
    while (true) {
      final newline = _indexOfNewline(_searched);
      if (newline < 0) break;
      final lineLength = newline - consumed;
      if (lineLength > maxBytes) {
        throw BridgeFrameException(
          'frame exceeds the $maxBytes byte limit',
          code: BridgeLimits.tooLargeCode,
        );
      }
      lines.add(Uint8List.fromList(_data.sublist(consumed, newline)));
      consumed = newline + 1;
      _searched = consumed;
    }
    _searched = _length - consumed;
    if (consumed > 0) {
      final remaining = _length - consumed;
      if (remaining > 0) {
        _data.setRange(0, remaining, _data, consumed);
      }
      _length = remaining;
    }
    if (_length > maxBytes) {
      throw BridgeFrameException(
        'frame exceeds the $maxBytes byte limit',
        code: BridgeLimits.tooLargeCode,
      );
    }
    return lines;
  }

  void _append(List<int> chunk) {
    final needed = _length + chunk.length;
    if (needed > _data.length) {
      var capacity = _data.isEmpty ? 256 : _data.length * 2;
      while (capacity < needed) {
        capacity *= 2;
      }
      final next = Uint8List(capacity);
      next.setRange(0, _length, _data);
      _data = next;
    }
    _data.setRange(_length, needed, chunk);
    _length = needed;
  }

  int _indexOfNewline(int from) {
    for (var i = from; i < _length; i++) {
      if (_data[i] == 0x0A) return i;
    }
    return -1;
  }
}

/// Decodes one line of bytes into a JSON object, strictly.
Map<String, Object?> decodeFrameLine(List<int> line) {
  if (line.isEmpty) {
    throw const BridgeFrameException('frame is empty');
  }
  final String text;
  try {
    text = utf8.decode(line);
  } on FormatException {
    throw const BridgeFrameException('frame is not valid UTF-8');
  }
  final Object? decoded;
  try {
    decoded = jsonDecode(text);
  } on FormatException {
    throw const BridgeFrameException('frame is not valid JSON');
  }
  if (decoded is! Map) {
    throw const BridgeFrameException('frame is not a JSON object');
  }
  final out = <String, Object?>{};
  for (final entry in decoded.entries) {
    final key = entry.key;
    if (key is! String) {
      throw const BridgeFrameException('frame object has a non-string key');
    }
    out[key] = entry.value;
  }
  return out;
}

/// Encodes one frame as a JSON line (including the trailing newline) and
/// enforces the direction's byte limit.
Uint8List encodeFrameLine(Map<String, Object?> frame, {required int maxBytes}) {
  final String text;
  try {
    text = jsonEncode(frame);
  } catch (_) {
    throw const BridgeFrameException('frame is not JSON-encodable');
  }
  final bytes = utf8.encode(text);
  if (bytes.length > maxBytes) {
    throw BridgeFrameException(
      'frame exceeds the $maxBytes byte limit',
      code: BridgeLimits.tooLargeCode,
    );
  }
  final out = Uint8List(bytes.length + 1);
  out.setRange(0, bytes.length, bytes);
  out[bytes.length] = 0x0A;
  return out;
}

/// Extracts a request id that is legal to put in an error frame for a bad
/// frame, or null when the offending frame has none.
String? frameIdOf(Map<String, Object?>? frame) {
  if (frame == null) return null;
  final id = frame['id'];
  if (id is String && id.isNotEmpty && id.length <= BridgeLimits.maxIdLength) {
    return id;
  }
  return null;
}

/// State machine for the client->app direction: hello first and once, and
/// settings only when hello said `mode: "cli"`.
class ClientSessionValidator {
  bool _helloSeen = false;
  String? _mode;

  bool get helloSeen => _helloSeen;
  String? get mode => _mode;

  ClientFrame accept(Map<String, Object?> frame) {
    final parsed = ClientFrame.parse(frame);
    check(parsed);
    return parsed;
  }

  void check(ClientFrame frame) {
    if (!_helloSeen) {
      if (frame is! BridgeHelloFrame) {
        throw const BridgeFrameException('first frame must be hello');
      }
      _helloSeen = true;
      _mode = frame.mode;
      return;
    }
    if (frame is BridgeHelloFrame) {
      throw const BridgeFrameException('hello was already received');
    }
    if (frame is BridgeSettingsFrame && _mode != 'cli') {
      throw const BridgeFrameException('settings is only allowed in cli mode');
    }
  }
}

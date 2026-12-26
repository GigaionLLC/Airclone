import 'dart:async';

import '../bridge/bridge_client.dart';
import '../json_safe.dart';
import '../wire_error.dart';
import 'mcp_wire.dart';
import 'schema_validator.dart';
import 'tool_catalog.dart';

const int kMcpProgressThrottleMs = 250;
const Duration kMcpAskingInterval = Duration(seconds: 5);

class McpServerController {
  final BridgeClient bridge;
  final Duration askingInterval;
  final Duration progressThrottle;
  final int maxResultChars;

  McpServerController({
    required this.bridge,
    this.askingInterval = kMcpAskingInterval,
    this.progressThrottle = const Duration(
      milliseconds: kMcpProgressThrottleMs,
    ),
    this.maxResultChars = kMaxResultChars,
  });

  Future<McpToolResult> handleToolCall(
    String name,
    Map<String, Object?> arguments,
    McpCallContext context,
  ) async {
    final tool = findMcpTool(name);
    if (tool == null) {
      throw McpProtocolError(-32602, "Unknown tool: $name");
    }
    try {
      validateToolArguments(tool.inputSchema, arguments);
    } on SchemaValidationError catch (error) {
      throw McpProtocolError(
        -32602,
        "Invalid arguments for tool '$name': ${error.message}",
      );
    }
    _validateSemantics(name, arguments);

    // Each tool call names the client that is talking; a new connection uses
    // the latest identity. Startup only asked whether Assistant access is on.
    bridge.clientName = cleanClientName(context.clientName);
    bridge.clientVersion = cleanClientField(context.clientVersion);

    final emitter = _ProgressEmitter(
      context: context,
      throttle: progressThrottle,
      askingInterval: askingInterval,
    );
    try {
      if (name == 'list') {
        final fit = await _callListWithFit(arguments, emitter, context);
        return McpToolResult(
          text: '$kDataNotice\n${fit.contentJson}',
          structuredContent: fit.structured,
        );
      }
      final result = await _awaitCall(name, arguments, emitter, context);
      final fit = _fitResult(name, _shapeData(name, result));
      return McpToolResult(
        text: '$kDataNotice\n${fit.contentJson}',
        structuredContent: fit.structured,
      );
    } on WireError catch (error) {
      return _errorResult(error.code, error.message, approval: error.approval);
    } finally {
      emitter.finish();
    }
  }

  Future<BridgeCallResult> _awaitCall(
    String name,
    Map<String, Object?> args,
    _ProgressEmitter emitter,
    McpCallContext context,
  ) async {
    final call = await bridge.startCall(
      name,
      args,
      onProgress: emitter.onBridgeProgress,
      onAsking: emitter.onAsking,
    );
    final removeCancel = context.addCancelListener(() {
      call.cancel();
    });
    try {
      return await call.result;
    } finally {
      removeCancel();
    }
  }

  Future<({Map<String, Object?> structured, String contentJson})>
  _callListWithFit(
    Map<String, Object?> arguments,
    _ProgressEmitter emitter,
    McpCallContext context,
  ) async {
    var args = Map<String, Object?>.from(arguments);
    for (var attempt = 0; attempt < 4; attempt++) {
      final result = await _awaitCall('list', args, emitter, context);
      final fit = _fitResult('list', _shapeData('list', result));
      if (!fit.cut) {
        return (structured: fit.structured, contentJson: fit.contentJson);
      }
      final fitCount = fit.fitCount;
      if (fitCount == null || fitCount < 1) break;
      // Ask again for exactly what fits, from the same cursor, so the app's
      // nextCursor points after the entries that are returned.
      args = Map<String, Object?>.from(arguments)..['limit'] = fitCount;
    }
    // Even one entry did not fit (or the page shrank again): return an empty
    // page with no cursor rather than a cursor that would skip entries.
    final empty = _fitResult('list', {
      'entries': <Object?>[],
      'truncated': true,
    });
    return (structured: empty.structured, contentJson: empty.contentJson);
  }

  void _validateSemantics(String name, Map<String, Object?> args) {
    if (name == 'transfers') {
      final action = args['action'];
      final hasJob = args.containsKey('jobId');
      if (action == 'stop' && !hasJob) {
        throw const McpProtocolError(
          -32602,
          "Invalid arguments for tool 'transfers': jobId is required for stop",
        );
      }
    }
    if (name == 'tasks') {
      final action = args['action'];
      final taskId = args['taskId'];
      if (action == 'run' && (taskId is! String || taskId.isEmpty)) {
        throw const McpProtocolError(
          -32602,
          "Invalid arguments for tool 'tasks': taskId is required for run",
        );
      }
    }
  }

  Map<String, Object?> _shapeData(String name, BridgeCallResult result) {
    final data = Map<String, Object?>.from(result.data);
    if (name == 'list') {
      final existing = data['truncated'];
      final shaped = <String, Object?>{
        'entries': data['entries'] ?? <Object?>[],
        'truncated': existing == true || result.truncated,
      };
      final next = result.cursor ?? data['nextCursor'];
      if (next is String && next.isNotEmpty) shaped['nextCursor'] = next;
      return shaped;
    }
    if (name == 'search') {
      final existing = data['truncated'];
      data['truncated'] = existing == true || result.truncated;
    } else if (result.truncated) {
      data['truncated'] = true;
    }
    return data;
  }

  McpToolResult _errorResult(String code, String message, {String? approval}) {
    final error = <String, Object?>{'code': code, 'message': message};
    if (approval != null) error['approval'] = approval;
    return McpToolResult(
      isError: true,
      text: truncateChars(message, maxResultChars),
      structuredContent: {'error': error},
    );
  }

  ({
    Map<String, Object?> structured,
    String contentJson,
    bool cut,
    int? fitCount,
  })
  _fitResult(String toolName, Map<String, Object?> data) {
    var current = Map<String, Object?>.from(data);
    int? fitCount;
    String encodeFor(Object? structured) {
      final payload = toolName == 'read_file'
          ? (<String, Object?>{
              ...structured as Map<String, Object?>,
              'untrusted': true,
            })
          : structured;
      return encodeJsonSafe(payload);
    }

    var contentJson = encodeFor(current);
    const overhead = kDataNotice.length + 1;
    if (overhead + contentJson.length <= maxResultChars) {
      return (
        structured: current,
        contentJson: contentJson,
        cut: false,
        fitCount: null,
      );
    }
    // First shrink one long text value (read_file and similar) so the JSON
    // stays valid and nothing is cut inside a code point.
    if (current['text'] is String) {
      current['truncated'] = true;
      final base = Map<String, Object?>.from(current)..['text'] = '';
      final baseLen = overhead + encodeFor(base).length;
      final available = maxResultChars - baseLen;
      if (available > 0) {
        final original = current['text'] as String;
        final runes = original.runes.toList(growable: false);
        var low = 0;
        var high = runes.length;
        var best = 0;
        while (low <= high) {
          final mid = (low + high) ~/ 2;
          final candidate = String.fromCharCodes(runes.take(mid));
          current['text'] = candidate;
          final len = overhead + encodeFor(current).length;
          if (len <= maxResultChars) {
            best = mid;
            low = mid + 1;
          } else {
            high = mid - 1;
          }
        }
        current['text'] = String.fromCharCodes(runes.take(best));
        contentJson = encodeFor(current);
        if (overhead + contentJson.length <= maxResultChars) {
          return (
            structured: current,
            contentJson: contentJson,
            cut: true,
            fitCount: null,
          );
        }
      }
    }

    // Then shrink list answers from the tail (entries, hits, ...). For list a
    // second call with limit = fitCount fetches that many entries and its own
    // cursor, so no entries are skipped.
    for (final key in const [
      'entries',
      'hits',
      'transfers',
      'tasks',
      'places',
    ]) {
      final value = current[key];
      if (value is! List || value.isEmpty) continue;
      current['truncated'] = true;
      if (toolName == 'list' && key == 'entries') {
        // Reserve room for the app's cursor returned by the follow-up call.
        current['nextCursor'] = '999999999';
      }
      var low = 0;
      var high = value.length;
      var best = 0;
      while (low <= high) {
        final mid = (low + high) ~/ 2;
        current[key] = value.sublist(0, mid);
        final len = overhead + encodeFor(current).length;
        if (len <= maxResultChars) {
          best = mid;
          low = mid + 1;
        } else {
          high = mid - 1;
        }
      }
      current[key] = value.sublist(0, best);
      if (toolName == 'list' && key == 'entries') fitCount = best;
      contentJson = encodeFor(current);
      if (overhead + contentJson.length <= maxResultChars) {
        return (
          structured: current,
          contentJson: contentJson,
          cut: true,
          fitCount: fitCount,
        );
      }
    }

    // Last resort: keep the envelope valid and small.
    current = {'truncated': true};
    contentJson = encodeFor(current);
    return (
      structured: current,
      contentJson: contentJson,
      cut: true,
      fitCount: null,
    );
  }
}

class _PendingProgress {
  final double progress;
  final double? total;
  final String? message;
  const _PendingProgress(this.progress, this.total, this.message);
}

class _ProgressEmitter {
  final McpCallContext context;
  final Duration throttle;
  final Duration askingInterval;

  double? _lastValue;
  DateTime? _lastSentAt;
  Timer? _throttleTimer;
  _PendingProgress? _pending;
  Timer? _askingTimer;
  bool _asking = false;
  bool _finished = false;

  _ProgressEmitter({
    required this.context,
    required this.throttle,
    required this.askingInterval,
  });

  void onBridgeProgress(Map<String, Object?> frame) {
    if (_finished || !context.hasProgressToken) return;
    final done = frame['done'];
    final total = frame['total'];
    final message = frame['message'];
    _emit(
      done is num ? done : null,
      total is num ? total : null,
      message is String && message.isNotEmpty ? message : null,
    );
  }

  void onAsking() {
    if (_finished || !context.hasProgressToken) return;
    _asking = true;
    _emit(null, null, 'Waiting for your answer in an Airclone window.');
    _askingTimer ??= Timer.periodic(askingInterval, (_) {
      if (_finished || !_asking) return;
      _emit(null, null, 'Waiting for your answer in an Airclone window.');
    });
  }

  void _emit(num? explicit, num? total, String? message) {
    if (_finished || !context.hasProgressToken) return;
    double value;
    if (explicit != null) {
      value = explicit.toDouble();
      if (_lastValue != null && value <= _lastValue!) {
        value = _lastValue! + 1;
      }
    } else {
      value = _lastValue == null ? 1 : _lastValue! + 1;
    }
    final now = DateTime.now();
    final lastSent = _lastSentAt;
    if (lastSent != null && now.difference(lastSent) < throttle) {
      _pending = _PendingProgress(value, total?.toDouble(), message);
      final wait = throttle - now.difference(lastSent);
      _throttleTimer ??= Timer(wait, () {
        _throttleTimer = null;
        final pending = _pending;
        _pending = null;
        if (pending != null && !_finished) _send(pending);
      });
      return;
    }
    _send(_PendingProgress(value, total?.toDouble(), message));
  }

  void _send(_PendingProgress pending) {
    _lastValue = pending.progress;
    _lastSentAt = DateTime.now();
    context.sendProgress(
      pending.progress,
      total: pending.total,
      message: pending.message,
    );
  }

  void finish() {
    _finished = true;
    _asking = false;
    _askingTimer?.cancel();
    _askingTimer = null;
    _throttleTimer?.cancel();
    _throttleTimer = null;
    _pending = null;
  }
}

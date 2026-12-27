/// The only file that imports `mcp_dart`. Everything outside stays behind
/// [McpWire]; only the stdio server and typed wire types are used here, never
/// a network transport or sign-in helper.
library;

import 'dart:async';

import 'package:mcp_dart/mcp_dart.dart';

import 'mcp_wire.dart';
import 'tool_catalog.dart';

class McpDartWire implements McpWire {
  @override
  Future<void> serve({
    required McpServerInfo serverInfo,
    required String instructions,
    required List<McpToolDefinition> tools,
    required Future<McpToolResult> Function(
      String name,
      Map<String, Object?> arguments,
      McpCallContext context,
    )
    onCall,
  }) async {
    silenceMcpLogs();
    final server = McpServer(
      Implementation(name: serverInfo.name, version: serverInfo.version),
      options: McpServerOptions(
        instructions: instructions,
        protocol: McpProtocol.stable,
        capabilities: const ServerCapabilities(
          tools: ServerCapabilitiesTools(listChanged: false),
        ),
      ),
    );

    final wireTools = <Tool>[
      for (final tool in tools)
        Tool.fromJson({
          'name': tool.name,
          'description': tool.description,
          'inputSchema': _toDynamic(tool.inputSchema),
          'annotations': {
            'title': tool.annotations.title,
            'readOnlyHint': tool.annotations.readOnlyHint,
            'destructiveHint': tool.annotations.destructiveHint,
            'idempotentHint': tool.annotations.idempotentHint,
            'openWorldHint': tool.annotations.openWorldHint,
          },
        }),
    ];

    final legacyIdentity = _ClientIdentity();

    server.server.setRequestHandler<JsonRpcListToolsRequest>(
      Method.toolsList,
      (request, extra) async {
        final modern = extra.protocolVersion == '2026-07-28';
        return ListToolsResult(
          tools: wireTools,
          ttlMs: modern ? 60000 : null,
          cacheScope: modern ? CacheScope.private : null,
        );
      },
      (id, params, meta) =>
          JsonRpcListToolsRequest(id: id, params: params, meta: meta),
    );

    server.server.setRequestHandler<JsonRpcCallToolRequest>(
      Method.toolsCall,
      (request, extra) async {
        final CallToolRequest callParams;
        try {
          callParams = request.callParams;
        } catch (_) {
          throw McpError(
            ErrorCode.invalidParams.value,
            'Invalid params for tools/call',
          );
        }
        final context = _DartMcpContext(extra, legacyIdentity);
        try {
          final result = await onCall(
            callParams.name,
            Map<String, Object?>.from(callParams.arguments),
            context,
          );
          return CallToolResult(
            content: [TextContent(text: result.text)],
            structuredContent: result.structuredContent == null
                ? null
                : _toDynamicMap(result.structuredContent!),
            isError: result.isError,
          );
        } on McpProtocolError catch (error) {
          throw McpError(error.code, error.message);
        } on McpError {
          rethrow;
        } catch (_) {
          throw McpError(
            ErrorCode.internalError.value,
            'Internal error processing tool call',
          );
        } finally {
          context.dispose();
        }
      },
      (id, params, meta) => JsonRpcCallToolRequest(
        id: id,
        params: params ?? const <String, dynamic>{},
        meta: meta,
      ),
    );

    final done = Completer<void>();
    final inner = StdioServerTransport();
    final transport = _ClosingStdioTransport(
      inner,
      onClosed: () {
        if (!done.isCompleted) done.complete();
      },
      onIncomingMessage: (message) {
        if (message is JsonRpcRequest && message.method == Method.initialize) {
          final info = message.params?['clientInfo'];
          if (info is Map) {
            final name = info['name'];
            final version = info['version'];
            legacyIdentity.name = name is String ? name : null;
            legacyIdentity.version = version is String ? version : null;
          }
        }
      },
    );
    await server.connect(transport);
    await done.future;
    try {
      await server.close();
    } catch (_) {
      // The peer already closed the pipe.
    }
  }
}

dynamic _toDynamic(Object? value) {
  if (value is Map) {
    return <String, dynamic>{
      for (final entry in value.entries)
        entry.key.toString(): _toDynamic(entry.value),
    };
  }
  if (value is List) {
    return [for (final item in value) _toDynamic(item)];
  }
  return value;
}

Map<String, dynamic> _toDynamicMap(Map<String, Object?> value) {
  return _toDynamic(value) as Map<String, dynamic>;
}

class _ClientIdentity {
  String? name;
  String? version;
}

class _DartMcpContext implements McpCallContext {
  final RequestHandlerExtra _extra;
  final _ClientIdentity _legacy;
  final List<StreamSubscription<void>> _subscriptions = [];

  _DartMcpContext(this._extra, this._legacy);

  @override
  bool get hasProgressToken => _extra.meta?['progressToken'] != null;

  @override
  bool get isCancelled => _extra.signal.aborted;

  @override
  String? get clientName {
    if (_extra.protocolVersion != null) return _extra.clientInfo?.name;
    return _legacy.name;
  }

  @override
  String? get clientVersion {
    if (_extra.protocolVersion != null) return _extra.clientInfo?.version;
    return _legacy.version;
  }

  @override
  void sendProgress(num progress, {num? total, String? message}) {
    final token = _extra.meta?['progressToken'];
    if (token == null) return;
    num whole(num value) => value is double && value == value.truncateToDouble()
        ? value.toInt()
        : value;
    final notification = JsonRpcProgressNotification(
      progressParams: ProgressNotification(
        progressToken: token as dynamic,
        progress: whole(progress),
        total: total == null ? null : whole(total),
        message: message,
      ),
    );
    unawaited(_extra.sendNotification(notification).catchError((Object _) {}));
  }

  @override
  void Function() addCancelListener(void Function() listener) {
    if (_extra.signal.aborted) {
      listener();
      return () {};
    }
    var active = true;
    final subscription = _extra.signal.onAbort.listen((_) {
      if (active) listener();
    });
    _subscriptions.add(subscription);
    return () {
      active = false;
      unawaited(subscription.cancel());
    };
  }

  void dispose() {
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    _subscriptions.clear();
  }
}

class _ClosingStdioTransport
    implements Transport, ServerSubscriptionCancellationTransport {
  final StdioServerTransport _inner;
  final void Function() onClosed;
  final void Function(JsonRpcMessage message)? onIncomingMessage;
  void Function()? _onclose;
  void Function(Error error)? _onerror;
  void Function(JsonRpcMessage message)? _onmessage;
  bool _notified = false;

  _ClosingStdioTransport(
    this._inner, {
    required this.onClosed,
    this.onIncomingMessage,
  });

  void _closed() {
    if (_notified) return;
    _notified = true;
    onClosed();
    _onclose?.call();
  }

  @override
  void Function()? get onclose => _onclose;

  @override
  set onclose(void Function()? handler) => _onclose = handler;

  @override
  void Function(Error error)? get onerror => _onerror;

  @override
  set onerror(void Function(Error error)? handler) => _onerror = handler;

  @override
  void Function(JsonRpcMessage message)? get onmessage => _onmessage;

  @override
  set onmessage(void Function(JsonRpcMessage message)? handler) =>
      _onmessage = handler;

  @override
  String? get sessionId => _inner.sessionId;

  @override
  Future<void> start() async {
    _inner.onmessage = (message) {
      onIncomingMessage?.call(message);
      _onmessage?.call(message);
    };
    _inner.onerror = (error) => _onerror?.call(error);
    _inner.onclose = _closed;
    await _inner.start();
  }

  @override
  Future<void> send(JsonRpcMessage message, {int? relatedRequestId}) =>
      _inner.send(message, relatedRequestId: relatedRequestId);

  @override
  Future<void> close() async {
    await _inner.close();
    _closed();
  }
}

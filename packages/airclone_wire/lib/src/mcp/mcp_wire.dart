import 'tool_catalog.dart';

class McpServerInfo {
  final String name;
  final String version;
  const McpServerInfo({required this.name, required this.version});
}

class McpToolResult {
  final bool isError;
  final String text;
  final Map<String, Object?>? structuredContent;

  const McpToolResult({
    required this.text,
    this.isError = false,
    this.structuredContent,
  });
}

class McpProtocolError implements Exception {
  final int code;
  final String message;
  const McpProtocolError(this.code, this.message);

  @override
  String toString() => 'McpProtocolError($code): $message';
}

abstract class McpCallContext {
  bool get hasProgressToken;
  bool get isCancelled;

  /// Raw name and version the MCP client sent, or null when it sent none.
  String? get clientName;
  String? get clientVersion;
  void sendProgress(num progress, {num? total, String? message});

  /// Registers a cancellation listener; returns a function that removes it.
  void Function() addCancelListener(void Function() listener);
}

abstract class McpWire {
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
  });
}

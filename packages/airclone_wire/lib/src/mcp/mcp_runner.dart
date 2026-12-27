import 'package:airclone_ipc/airclone_ipc.dart';

import '../bridge/bridge_client.dart';
import '../bridge/host_spawn.dart';
import '../cli/runner.dart';
import '../cli/terminal.dart';
import '../exit_codes.dart';
import '../wire_error.dart';
import 'mcp_dart_wire.dart';
import 'mcp_server_controller.dart';
import 'mcp_wire.dart';
import 'tool_catalog.dart';

Future<int> runMcpCommand({
  required String? only,
  required CliEnvironment environment,
  required CliTerminal terminal,
}) async {
  final endpoint =
      environment.endpoint ??
      BridgeEndpoint.forThisUser(
        environment: environment.bridgeEnvironment,
        operatingSystem: environment.operatingSystem,
      );
  final launcher =
      environment.launcher ??
      HostLauncher(operatingSystem: environment.operatingSystem);
  final bridge = BridgeClient(
    endpoint: endpoint,
    mode: 'mcp',
    only: only,
    clientName: 'MCP client',
    clientVersion: '',
    spawnHost: launcher.start,
    retryWindow: environment.retryWindow,
    retryDelay: environment.retryDelay,
  );
  try {
    // One connection only learns whether Assistant access is on; the first
    // tool call connects again with the MCP client's own name and version.
    await bridge.ensureConnected();
    await bridge.close();
  } on WireError catch (error) {
    if (error.code == 'off') {
      terminal.writeErr(
        'airclone: assistant access is off. Turn it on in Airclone Settings → Assistant access.\n',
      );
    } else {
      terminal.writeErr('airclone: ${error.message}\n');
    }
    await terminal.flush();
    return error.code == 'off' ? CliExit.refused : error.exitCode;
  }

  final controller = McpServerController(
    bridge: bridge,
    askingInterval: environment.askingProgressInterval,
  );
  final wire = McpDartWire();
  try {
    await wire.serve(
      serverInfo: McpServerInfo(
        name: 'airclone',
        version: bridge.appVersion ?? aircloneWireVersion,
      ),
      instructions: kMcpInstructions,
      tools: kMcpTools,
      onCall: controller.handleToolCall,
    );
    return CliExit.ok;
  } catch (_) {
    terminal.writeErr('airclone: MCP server stopped unexpectedly.\n');
    await terminal.flush();
    return CliExit.failed;
  } finally {
    await bridge.close();
  }
}

/// Command line and MCP wire layer for Airclone.
library;

export 'package:airclone_ipc/airclone_ipc.dart'
    show BridgeConnection, BridgeEndpoint, BridgeListener;

export 'src/bridge/bridge_client.dart';
export 'src/bridge/host_spawn.dart';
export 'src/cli/parse.dart';
export 'src/cli/runner.dart';
export 'src/cli/terminal.dart';
export 'src/cli/text_format.dart';
export 'src/exit_codes.dart';
export 'src/format.dart';
export 'src/help.dart';
export 'src/json_safe.dart';
export 'src/mcp/mcp_wire.dart';
export 'src/mcp/tool_catalog.dart';
export 'src/wire_error.dart';

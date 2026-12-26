import '../cli/runner.dart';
import '../cli/terminal.dart';

Future<int> runMcpCommand({
  required String? only,
  required CliEnvironment environment,
  required CliTerminal terminal,
}) async {
  terminal.writeErr('airclone: MCP server is not available yet.\n');
  await terminal.flush();
  return 4;
}

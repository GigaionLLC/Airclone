import 'dart:async';

import '../bridge/bridge_client.dart';
import '../bridge/bridge_default.dart';
import '../bridge/bridge_contract.dart';
import '../bridge/host_spawn.dart';
import '../exit_codes.dart';
import '../json_safe.dart';
import '../mcp/mcp_runner.dart';
import '../wire_error.dart';
import 'parse.dart';
import 'terminal.dart';
import 'text_format.dart';

const String aircloneWireVersion = '1.4.0';

class CliEnvironment {
  final BridgeEndpoint? endpoint;
  final HostLauncher? launcher;
  final CliTerminal? terminal;
  final Map<String, String>? bridgeEnvironment;
  final String? operatingSystem;
  final Duration retryWindow;
  final Duration retryDelay;
  final Duration askingProgressInterval;

  const CliEnvironment({
    this.endpoint,
    this.launcher,
    this.terminal,
    this.bridgeEnvironment,
    this.operatingSystem,
    this.retryWindow = const Duration(seconds: 15),
    this.retryDelay = const Duration(milliseconds: 100),
    this.askingProgressInterval = const Duration(seconds: 5),
  });
}

Future<int> runAircloneCli(
  List<String> args, {
  CliEnvironment? environment,
}) async {
  final env = environment ?? const CliEnvironment();
  final terminal = env.terminal ?? StdCliTerminal();
  final wantsJson = args.contains('--json');
  CliAction? action;
  try {
    action = parseCliArguments(args);
    final current = action;
    if (current is HelpAction) {
      final text = current.text.endsWith('\n')
          ? current.text
          : '${current.text}\n';
      terminal.writeOut(text);
      await terminal.flush();
      return CliExit.ok;
    }
    if (current is McpAction) {
      return await runMcpCommand(
        only: current.only,
        environment: env,
        terminal: terminal,
      );
    }
    if (current is CallAction) {
      return await _runCall(current, env, terminal);
    }
    if (current is SettingsAction) {
      return await _runSettings(current, env, terminal);
    }
    return CliExit.failed;
  } on WireError catch (error) {
    var effective = error;
    if (error.code == 'not_found' &&
        action is CallAction &&
        action.context.ambiguousColon) {
      effective = WireError(
        error.code,
        '${error.message} If the place name contains ":", use its id from airclone places.',
        approval: error.approval,
        exitCodeOverride: error.exitCodeOverride,
      );
    }
    if (wantsJson) {
      terminal.writeOut(
        '${jsonError(effective.code, effective.message, approval: effective.approval)}\n',
      );
    } else {
      terminal.writeErr('airclone: ${effective.message}\n');
    }
    await terminal.flush();
    return effective.exitCode;
  } catch (error) {
    const message = 'Airclone command failed unexpectedly.';
    if (wantsJson) {
      terminal.writeOut('${jsonError('engine', message)}\n');
    } else {
      terminal.writeErr('airclone: $message\n');
    }
    await terminal.flush();
    return CliExit.failed;
  }
}

BridgeEndpoint _endpointFor(CliEnvironment env) =>
    env.endpoint ??
    defaultBridgeEndpoint(
      environment: env.bridgeEnvironment,
      operatingSystem: env.operatingSystem,
    );

HostLauncher _launcherFor(CliEnvironment env) =>
    env.launcher ?? HostLauncher(operatingSystem: env.operatingSystem);

BridgeClient _bridgeFor(
  CliEnvironment env, {
  required String mode,
  String? only,
}) {
  final launcher = _launcherFor(env);
  return BridgeClient(
    endpoint: _endpointFor(env),
    mode: mode,
    only: only,
    clientName: mode == 'mcp' ? 'airclone-mcp' : 'airclone-cli',
    clientVersion: aircloneWireVersion,
    spawnHost: launcher.start,
    retryWindow: env.retryWindow,
    retryDelay: env.retryDelay,
  );
}

Future<int> _runCall(
  CallAction action,
  CliEnvironment env,
  CliTerminal terminal,
) async {
  final bridge = _bridgeFor(env, mode: 'cli');
  var toldAsking = false;
  try {
    final result = await bridge.call(
      action.command,
      action.args,
      timeout: action.options.timeout,
      onAsking: () {
        if (toldAsking) return;
        toldAsking = true;
        terminal.writeErr(
          'airclone: waiting for your answer in an Airclone window...\n',
        );
        unawaited(terminal.flush());
      },
    );
    final data = normalizedCallData(action, result);
    final code = exitCodeForCallData(action, data);
    if (action.options.json) {
      terminal.writeOut('${jsonSuccess(data)}\n');
    } else if (action.renderKind == 'cat') {
      var text = renderCallText(action, data);
      if (terminal.stdoutHasTerminal) text = displayText(text);
      terminal.writeOut(text);
    } else {
      final text = renderCallText(action, data);
      if (text.isNotEmpty) terminal.writeOut('$text\n');
    }
    await terminal.flush();
    return code;
  } finally {
    await bridge.close();
  }
}

Future<int> _runSettings(
  SettingsAction action,
  CliEnvironment env,
  CliTerminal terminal,
) async {
  final json = action.options.json;
  if (action.needsConfirmation) {
    if (!terminal.stdinHasTerminal || !terminal.stdoutHasTerminal) {
      final message =
          'Changing settings needs a real terminal and a typed yes.';
      if (json) {
        terminal.writeOut('${jsonError(kTerminalRequiredCode, message)}\n');
      } else {
        terminal.writeErr('airclone: $message\n');
      }
      await terminal.flush();
      return CliExit.refused;
    }
    final promptOut = json ? terminal.writeErr : terminal.writeOut;
    for (final line in action.promptLines) {
      promptOut('$line\n');
    }
    promptOut('Type yes to confirm: ');
    await terminal.flush();
    final answer = await terminal.readLine();
    if (answer == null || answer.trim() != 'yes') {
      if (json) {
        terminal.writeOut(
          '${jsonError(kNotConfirmedCode, 'Nothing was changed.')}\n',
        );
      }
      await terminal.flush();
      return CliExit.refused;
    }
    if (!json) {
      terminal.writeOut('\n');
    }
  }
  final bridge = _bridgeFor(env, mode: 'cli');
  try {
    final result = await bridge.settings(action.action, action.args);
    final data = Map<String, Object?>.from(result.data);
    if (json) {
      terminal.writeOut('${jsonSuccess(data)}\n');
    } else {
      final text = action.needsConfirmation
          ? renderSettingsChangeText(action, data)
          : renderSettingsStatusText(action, data);
      if (text.isNotEmpty) terminal.writeOut('$text\n');
    }
    await terminal.flush();
    return CliExit.ok;
  } finally {
    await bridge.close();
  }
}

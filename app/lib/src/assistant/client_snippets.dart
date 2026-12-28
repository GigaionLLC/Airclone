/// The command an AI program runs to talk to this Airclone, and the setup
/// text each common program expects.
library;

import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';

import '../native/native_probes.dart' as native;
import '../state/host_platform.dart';

@immutable
class AssistantCommand {
  const AssistantCommand({required this.program, required this.arguments});

  /// The program to run: usually the `airclone-cli` beside this app.
  final String program;

  /// Always `--mcp` last; Flatpak puts its own words before it.
  final List<String> arguments;

  List<String> get args => arguments;
  List<String> get argv => [program, ...arguments];
}

String _dirOf(String path) {
  var end = path.length;
  while (end > 0 && (path[end - 1] == '/' || path[end - 1] == '\\')) {
    end--;
  }
  final cut = [
    path.lastIndexOf('/', end - 1),
    path.lastIndexOf('\\', end - 1),
  ].reduce((a, b) => a > b ? a : b);
  return cut <= 0 ? '' : path.substring(0, cut);
}

String _join(String dir, String name, String path) {
  if (dir.isEmpty) return name;
  final separator = path.contains('\\') && !path.contains('/') ? '\\' : '/';
  return '$dir$separator$name';
}

/// The program and arguments that connect an AI program to this installation.
///
/// The paths are worked out again for each call: an AppImage runs from a fresh
/// mount each time, so its inside path cannot be shown or copied.
AssistantCommand assistantCommand({
  String? executable,
  Map<String, String>? environment,
  String? operatingSystem,
}) {
  final environmentHere = environment ?? HostPlatform.environment;
  final os = operatingSystem ?? HostPlatform.operatingSystem;
  final exe =
      executable ?? (HostPlatform.isWeb ? '' : Platform.resolvedExecutable);

  if (os == 'windows') {
    // The Store package has no airclone-cli.exe execution alias (the Store
    // refuses a headless second Application and Windows allows one alias
    // Extension per Application), so the full path beside airclone.exe is used
    // for every Windows build.
    return AssistantCommand(
      program: _join(_dirOf(exe), 'airclone-cli.exe', exe),
      arguments: const ['--mcp'],
    );
  }

  if (os == 'linux') {
    final appImage = environmentHere['APPIMAGE']?.trim() ?? '';
    if (appImage.isNotEmpty) {
      return AssistantCommand(program: appImage, arguments: const ['--mcp']);
    }
    final flatpak = environmentHere['FLATPAK_ID']?.trim() ?? '';
    if (flatpak.isNotEmpty) {
      return AssistantCommand(
        program: 'flatpak',
        arguments: ['run', '--command=airclone-cli', flatpak, '--mcp'],
      );
    }
  }

  // macOS has it in Contents/MacOS beside the app executable, and Linux
  // outside a package beside the program too.
  return AssistantCommand(
    program: _join(_dirOf(exe), 'airclone-cli', exe),
    arguments: const ['--mcp'],
  );
}

/// A note for the Microsoft Store build on Windows: the path in the setup
/// text is inside the versioned package folder, so it changes on each update.
String? assistantStorePathNote({
  String? operatingSystem,
  bool? windowsStore,
}) {
  final os = operatingSystem ?? HostPlatform.operatingSystem;
  final packaged = windowsStore ?? native.isWindowsPackagedApp();
  if (os != 'windows' || !packaged) return null;
  return 'On the Microsoft Store version this path is inside the app package; '
      'copy the setup text again after an Airclone update.';
}

/// A JSON string, with every quote, backslash and control sign escaped.
String jsonString(String value) => jsonEncode(value);

/// A TOML basic string: the form `config.toml` reads.
String tomlString(String value) {
  final out = StringBuffer('"');
  for (final rune in value.runes) {
    switch (rune) {
      case 0x08:
        out.write(r'\b');
      case 0x09:
        out.write(r'\t');
      case 0x0A:
        out.write(r'\n');
      case 0x0C:
        out.write(r'\f');
      case 0x0D:
        out.write(r'\r');
      case 0x22:
        out.write(r'\"');
      case 0x5C:
        out.write(r'\\');
      default:
        if (rune < 0x20 || rune == 0x7F) {
          out.write(
            '\\u${rune.toRadixString(16).toUpperCase().padLeft(4, '0')}',
          );
        } else {
          out.write(String.fromCharCode(rune));
        }
    }
  }
  out.write('"');
  return out.toString();
}

final _shellSafe = RegExp(r'^[A-Za-z0-9_@%+=:,./-]+$');

/// [value] as a shell word: plain where that is safe, quoted where not.
String shellQuote(String value, {String? operatingSystem}) {
  final os = operatingSystem ?? HostPlatform.operatingSystem;
  if (value.isNotEmpty && _shellSafe.hasMatch(value)) return value;
  if (os == 'windows') {
    var trailing = 0;
    for (var i = value.length - 1; i >= 0 && value.codeUnitAt(i) == 0x5C; i--) {
      trailing++;
    }
    final escaped = value
        .substring(0, value.length - trailing)
        .replaceAll('"', r'\"');
    return '"$escaped${'\\' * trailing * 2}"';
  }
  return "'${value.replaceAll("'", "'\\''")}'";
}

@immutable
class AssistantSnippet {
  const AssistantSnippet({
    required this.id,
    required this.name,
    required this.where,
    required this.text,
  });

  final String id;
  final String name;
  final String where;
  final String text;
}

Map<String, Object?> _mcpServersJson(AssistantCommand command) => {
  'mcpServers': {
    'airclone': {'command': command.program, 'args': command.arguments},
  },
};

/// The setup text for each usual AI program, with this installation filled in.
List<AssistantSnippet> assistantSnippets(
  AssistantCommand command, {
  String? operatingSystem,
}) {
  final os = operatingSystem ?? HostPlatform.operatingSystem;
  final servers = jsonEncode(_mcpServersJson(command));
  final shell = [
    for (final word in command.argv) shellQuote(word, operatingSystem: os),
  ].join(' ');
  final codex = [
    '[mcp_servers.airclone]',
    'command = ${tomlString(command.program)}',
    'args = [${command.arguments.map(tomlString).join(', ')}]',
  ].join('\n');

  return [
    AssistantSnippet(
      id: 'claude-desktop',
      name: 'Claude Desktop',
      where: 'claude_desktop_config.json',
      text: servers,
    ),
    AssistantSnippet(
      id: 'claude-code',
      name: 'Claude Code',
      where: 'Terminal',
      text: 'claude mcp add airclone -- $shell',
    ),
    AssistantSnippet(
      id: 'cursor',
      name: 'Cursor',
      where: '.cursor/mcp.json',
      text: jsonEncode({
        'mcpServers': {
          'airclone': {
            'type': 'stdio',
            'command': command.program,
            'args': command.arguments,
          },
        },
      }),
    ),
    AssistantSnippet(
      id: 'vscode',
      name: 'VS Code / Copilot',
      where: 'mcp.json',
      text: jsonEncode({
        'servers': {
          'airclone': {
            'type': 'stdio',
            'command': command.program,
            'args': command.arguments,
          },
        },
      }),
    ),
    AssistantSnippet(
      id: 'codex',
      name: 'Codex',
      where: '~/.codex/config.toml',
      text: codex,
    ),
    AssistantSnippet(
      id: 'gemini',
      name: 'Gemini CLI',
      where: 'settings.json',
      text: servers,
    ),
    AssistantSnippet(
      id: 'opencode',
      name: 'opencode',
      where: 'opencode.json',
      text: jsonEncode({
        'mcp': {
          'servers': {
            'airclone': {
              'type': 'local',
              'command': [command.program, ...command.arguments],
            },
          },
        },
      }),
    ),
    AssistantSnippet(
      id: 'lm-studio',
      name: 'LM Studio',
      where: 'mcp.json',
      text: servers,
    ),
  ];
}

/// In plain words what to do with [snippet] on this system.
String snippetHowTo(AssistantSnippet snippet, {String? operatingSystem}) {
  final os = operatingSystem ?? HostPlatform.operatingSystem;
  final home = os == 'windows' ? r'%USERPROFILE%' : '~';
  final sep = os == 'windows' ? r'\' : '/';
  String path(String rest) => rest.replaceAll('/', sep);
  return switch (snippet.id) {
    'claude-desktop' =>
      os == 'windows'
          ? r'Paste this into %APPDATA%\Claude\claude_desktop_config.json, then restart Claude Desktop.'
          : os == 'macos'
          ? 'Paste this into ~/Library/Application Support/Claude/claude_desktop_config.json, then restart Claude Desktop.'
          : 'Paste this into ~/.config/Claude/claude_desktop_config.json, then restart Claude Desktop.',
    'claude-code' => 'Run this in a terminal, then start Claude Code again.',
    'cursor' =>
      'Paste this into .cursor/mcp.json in your project (or ~/.cursor/mcp.json for every project), then reload Cursor.',
    'vscode' =>
      'Paste this into .vscode/mcp.json in your project, then reload VS Code.',
    'codex' =>
      'Paste this into $home${path('/.codex/config.toml')}, then start Codex again.',
    'gemini' =>
      'Paste this into $home${path('/.gemini/settings.json')}, then start Gemini CLI again.',
    'opencode' =>
      'Paste this into opencode.json in your project or $home${path('/.config/opencode/opencode.json')}, then start opencode again.',
    'lm-studio' =>
      'Paste this into mcp.json in LM Studio (Program tab, Install > Edit mcp.json), then restart LM Studio.',
    _ => 'Paste this where the program keeps its MCP servers.',
  };
}

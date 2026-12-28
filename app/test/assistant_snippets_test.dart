/// How to connect: the command for each installation, and the setup text with
/// that path quoted for JSON, TOML and the shell.
library;

import 'dart:convert';
import 'dart:io';

import 'package:airclone/src/assistant/client_snippets.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('assistantCommand', () {
    test('Linux plain install: airclone-cli beside the program', () {
      final c = assistantCommand(
        executable: '/opt/Airclone/airclone',
        environment: const {},
        operatingSystem: 'linux',
      );
      expect(c.program, '/opt/Airclone/airclone-cli');
      expect(c.arguments, ['--mcp']);
    });

    test('Linux path with spaces and quotes stays one program', () {
      final c = assistantCommand(
        executable: "/home/me/My Apps/Air's clone/airclone",
        environment: const {},
        operatingSystem: 'linux',
      );
      expect(c.program, "/home/me/My Apps/Air's clone/airclone-cli");
      expect(c.arguments, ['--mcp']);
    });

    test('AppImage: the AppImage file itself, not its changing mount path', () {
      final c = assistantCommand(
        executable: '/tmp/.mount_AirclXYZ/airclone',
        environment: const {
          'APPIMAGE': '/home/me/Apps/Airclone 1.4.0.AppImage',
        },
        operatingSystem: 'linux',
      );
      expect(c.program, '/home/me/Apps/Airclone 1.4.0.AppImage');
      expect(c.arguments, ['--mcp']);
    });

    test('Flatpak: flatpak run with the app id', () {
      final c = assistantCommand(
        executable: '/app/bin/airclone',
        environment: const {'FLATPAK_ID': 'app.airclone.Airclone'},
        operatingSystem: 'linux',
      );
      expect(c.program, 'flatpak');
      expect(c.arguments, [
        'run',
        '--command=airclone-cli',
        'app.airclone.Airclone',
        '--mcp',
      ]);
    });

    test('macOS: airclone-cli in Contents/MacOS', () {
      final c = assistantCommand(
        executable: '/Applications/Airclone.app/Contents/MacOS/airclone',
        environment: const {},
        operatingSystem: 'macos',
      );
      expect(
        c.program,
        '/Applications/Airclone.app/Contents/MacOS/airclone-cli',
      );
      expect(c.arguments, ['--mcp']);
    });

    test('Windows installer/portable: airclone-cli.exe beside the program', () {
      final c = assistantCommand(
        executable: r'C:\Program Files\Airclone\airclone.exe',
        environment: const {},
        operatingSystem: 'windows',
      );
      expect(c.program, r'C:\Program Files\Airclone\airclone-cli.exe');
      expect(c.arguments, ['--mcp']);
    });

    test('Windows Store: full path beside the packaged program, no alias', () {
      final c = assistantCommand(
        executable: r'C:\Program Files\WindowsApps\Airclone\airclone.exe',
        environment: const {},
        operatingSystem: 'windows',
      );
      expect(
        c.program,
        r'C:\Program Files\WindowsApps\Airclone\airclone-cli.exe',
      );
      expect(c.arguments, ['--mcp']);
    });

    test('the Store path note is only for a packaged Windows build', () {
      expect(
        assistantStorePathNote(operatingSystem: 'windows', windowsStore: true),
        contains('Microsoft Store'),
      );
      expect(
        assistantStorePathNote(operatingSystem: 'windows', windowsStore: false),
        isNull,
      );
      expect(
        assistantStorePathNote(operatingSystem: 'linux', windowsStore: true),
        isNull,
      );
    });
  });

  group('quoting', () {
    const tricky = 'A "b" c\\d\'e\tf';

    test('JSON round-trips spaces, quotes and backslashes', () {
      final command = assistantCommand(
        executable: '/home/me/$tricky/airclone',
        environment: const {},
        operatingSystem: 'linux',
      );
      final snippets = assistantSnippets(command, operatingSystem: 'linux');
      for (final id in [
        'claude-desktop',
        'cursor',
        'vscode',
        'gemini',
        'opencode',
        'lm-studio',
      ]) {
        final text = snippets.singleWhere((s) => s.id == id).text;
        final json = jsonDecode(text) as Map<String, dynamic>;
        expect(json, isNotEmpty, reason: id);
        expect(text, contains(r'\"b\"'), reason: id);
        expect(text, contains(r'c\\d'), reason: id);
        final Object? list =
            json['mcpServers'] ?? json['servers'] ?? json['mcp'];
        final Object? commandText = id == 'opencode'
            ? (((list! as Map)['servers'] as Map)['airclone'] as Map)['command']
            : ((list! as Map)['airclone'] as Map)['command'];
        if (id == 'opencode') {
          expect((commandText! as List).first, command.program);
          expect((commandText as List).skip(1), ['--mcp']);
        } else {
          expect(commandText, command.program);
        }
      }
    });

    test('TOML escapes quotes, backslashes and control signs', () {
      final command = assistantCommand(
        executable: '/home/me/$tricky/airclone',
        environment: const {},
        operatingSystem: 'linux',
      );
      final codex = assistantSnippets(
        command,
        operatingSystem: 'linux',
      ).singleWhere((s) => s.id == 'codex').text;
      expect(codex, contains('[mcp_servers.airclone]'));
      expect(
        codex,
        contains('command = ${tomlString('/home/me/$tricky/airclone-cli')}'),
      );
      expect(codex, contains(r'\"b\"'));
      expect(codex, contains(r'c\\d'));
      expect(codex, contains(r'e\tf'));
      expect(codex, contains('args = ["--mcp"]'));
      // A bare tab in the value would be wrong; it is the escape.
      expect(codex, isNot(contains('\t')));
      expect(tomlString('a\u0001b'), r'"a\u0001b"');
    });

    test('shell keeps spaces, quotes and backslashes in one word', () async {
      final command = assistantCommand(
        executable: '/home/me/My Apps/Air\'s\\clone/airclone',
        environment: const {},
        operatingSystem: 'linux',
      );
      final line = assistantSnippets(
        command,
        operatingSystem: 'linux',
      ).singleWhere((s) => s.id == 'claude-code').text;
      expect(line, startsWith('claude mcp add airclone -- '));
      final quoted = line.split(' -- ').last;
      expect(quoted, contains(' --mcp'));
      final programWord = quoted.substring(0, quoted.length - ' --mcp'.length);
      if (!Platform.isWindows) {
        final result = await Process.run('sh', [
          '-c',
          'printf "%s" $programWord',
        ]);
        expect(result.exitCode, 0);
        expect(result.stdout, command.program);
      }
    });

    test('Windows shell quotes a path with spaces', () {
      expect(
        shellQuote(
          r'C:\Program Files\Airclone\airclone-cli.exe',
          operatingSystem: 'windows',
        ),
        r'"C:\Program Files\Airclone\airclone-cli.exe"',
      );
    });
  });

  test('Cursor has type stdio, opencode uses mcp.servers in opencode.json', () {
    final command = assistantCommand(
      executable: '/opt/Airclone/airclone',
      environment: const {},
      operatingSystem: 'linux',
    );
    final snippets = assistantSnippets(command, operatingSystem: 'linux');
    final cursor =
        jsonDecode(snippets.singleWhere((s) => s.id == 'cursor').text)
            as Map<String, dynamic>;
    expect(((cursor['mcpServers'] as Map)['airclone'] as Map)['type'], 'stdio');
    final opencodeSnippet = snippets.singleWhere((s) => s.id == 'opencode');
    expect(opencodeSnippet.where, 'opencode.json');
    final opencode = jsonDecode(opencodeSnippet.text) as Map<String, dynamic>;
    final mcp = opencode['mcp'] as Map<String, dynamic>;
    expect(mcp.containsKey('servers'), isTrue);
    final server = (mcp['servers'] as Map)['airclone'] as Map;
    expect(server['type'], 'local');
    expect(server['command'], [command.program, '--mcp']);
  });

  test('snippetHowTo gives the usual file for each system', () {
    final command = assistantCommand(
      executable: '/opt/Airclone/airclone',
      environment: const {},
      operatingSystem: 'linux',
    );
    final snippets = assistantSnippets(command, operatingSystem: 'linux');
    final desktop = snippets.singleWhere((s) => s.id == 'claude-desktop');
    expect(
      snippetHowTo(desktop, operatingSystem: 'linux'),
      'Paste this into ~/.config/Claude/claude_desktop_config.json, then '
      'restart Claude Desktop.',
    );
    expect(
      snippetHowTo(desktop, operatingSystem: 'macos'),
      contains(
        '~/Library/Application Support/Claude/claude_desktop_config.json',
      ),
    );
    expect(
      snippetHowTo(desktop, operatingSystem: 'windows'),
      contains(r'%APPDATA%\Claude\claude_desktop_config.json'),
    );
    expect(
      snippetHowTo(desktop, operatingSystem: 'linux'),
      contains('restart Claude Desktop'),
    );
    expect(
      snippetHowTo(
        snippets.singleWhere((s) => s.id == 'claude-code'),
        operatingSystem: 'linux',
      ),
      contains('terminal'),
    );
  });

  test('every program has its own snippet and copyable command', () {
    final command = assistantCommand(
      executable: '/opt/Airclone/airclone',
      environment: const {},
      operatingSystem: 'linux',
    );
    final snippets = assistantSnippets(command, operatingSystem: 'linux');
    expect(
      [for (final s in snippets) s.name],
      [
        'Claude Desktop',
        'Claude Code',
        'Cursor',
        'VS Code / Copilot',
        'Codex',
        'Gemini CLI',
        'opencode',
        'LM Studio',
      ],
    );
    for (final s in snippets) {
      expect(s.text, contains('airclone'), reason: s.id);
      expect(s.text, contains('--mcp'), reason: s.id);
    }
  });
}

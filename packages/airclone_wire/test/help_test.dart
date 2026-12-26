import 'dart:convert';
import 'dart:io';

import 'package:airclone_wire/airclone_wire.dart';
import 'package:test/test.dart';

void main() {
  test('root help has the exact Commands block from the plan', () {
    final text = rootHelpText();
    final golden = File('test/golden/help_root.txt').readAsStringSync();
    expect(text, golden);
    expect(text, contains(kCommandsBlock));
    final commandsBlock = kCommandsBlock.split('\n');
    expect(commandsBlock.first, 'Commands:');
    expect(
      commandsBlock,
      contains(
        '  copy|move <src> <dst>                    Copy or move between places (never replaces unasked)',
      ),
    );
    expect(
      commandsBlock,
      contains(
        '  delete <place>:<path>...                 Always asks in an Airclone window',
      ),
    );
    expect(
      commandsBlock.last,
      'Exit: 0 ok, 1 failed, 2 bad args/could not start, 3 asked and not approved, 4 refused by settings/permission',
    );
  });

  test('ls help matches the exact plan shape and has 8-20 lines', () {
    final text = helpTextFor('ls');
    expect(text, File('test/golden/help_ls.txt').readAsStringSync());
    final lines = text.split('\n');
    expect(
      lines[0],
      'Usage: airclone-cli ls <place>[:<path>] [--limit N] [--json]',
    );
    expect(
      lines[1],
      'Lists the entries in one folder inside a saved place. Prints names and details',
    );
    expect(
      lines[2],
      'only; it cannot read file contents. Limit: 500 entries per call.',
    );
    expect(
      text,
      contains('Example: airclone-cli ls "Google Drive:Backups" --json'),
    );
    expect(text, contains('Exit: 0 ok'));
  });

  test(
    'every command help is 8-20 lines and names syntax, example and exit',
    () {
      final all = allCommandHelp;
      expect(all.length, greaterThanOrEqualTo(20));
      for (final entry in all.entries) {
        final lines = entry.value.split('\n');
        expect(
          lines.length,
          inInclusiveRange(8, 20),
          reason: '${entry.key} has ${lines.length} lines',
        );
        expect(lines.first, startsWith('Usage:'), reason: entry.key);
        expect(entry.value, contains('Example:'), reason: entry.key);
        expect(entry.value, contains('Exit:'), reason: entry.key);
      }
    },
  );

  test(
    'places help names the id for names with a colon; mkdir has no dry-run',
    () {
      final places = helpTextFor('places');
      expect(places, contains('place id'));
      expect(places, contains('id'));
      expect(places, contains("Data (D:)"));
      final mkdir = helpTextFor('mkdir');
      expect(mkdir, isNot(contains('--dry-run')));
      expect(mkdir, contains('--json'));
      expect(rootHelpText(), contains("use the id when its name contains ':'"));
    },
  );

  test('mcp and cli help document typed yes and the switches', () {
    expect(helpTextFor('cli on'), contains('typed yes'));
    expect(
      helpTextFor('cli on'),
      contains('Delete, replace and sync still ask'),
    );
    expect(helpTextFor('cli'), contains('Commands in a terminal'));
    expect(helpTextFor('mcp'), contains('Assistant access'));
    expect(helpTextFor('mcp allow'), contains('typed yes'));
    expect(
      helpTextFor('mcp allow'),
      contains(
        'A program that controls your whole computer can change any setting; this cannot stop that.',
      ),
    );
    expect(helpTextFor('--mcp'), contains('--only look'));
    expect(
      helpTextFor('--mcp'),
      contains('stdout carries only protocol messages'),
    );
  });

  test('help uses the name it was started by; default airclone-cli', () {
    final root = rootHelpText();
    expect(root, contains('Usage: airclone-cli <command> [options]'));
    expect(root, contains('Run airclone-cli <command> --help'));
    expect(root, isNot(contains('Usage: airclone <command>')));
    final ls = helpTextFor('ls');
    expect(ls, contains('Usage: airclone-cli ls'));
    expect(
      ls,
      contains('Example: airclone-cli ls "Google Drive:Backups" --json'),
    );

    final asAirclone = rootHelpText(programName: 'airclone');
    expect(asAirclone, contains('Usage: airclone <command> [options]'));
    expect(asAirclone, contains('Run airclone <command> --help'));
    expect(
      helpTextFor('copy', programName: 'airclone'),
      contains(
        'Example: airclone copy "Google Drive:Photos" "NAS:Backup/Photos"',
      ),
    );
    final mcp = helpTextFor('--mcp', programName: 'airclone');
    expect(mcp, contains('"airclone":{"command":"airclone"'));
    final mcpCli = helpTextFor('--mcp');
    expect(mcpCli, contains('"airclone":{"command":"airclone-cli"'));
    expect(
      allCommandHelp.values.every((text) => !text.contains('airclone ')),
      isTrue,
    );
  });

  test('help works without a display or a bridge (in-process parse)', () async {
    final env = CliEnvironment(terminal: _CaptureTerminal());
    final code = await runAircloneCli(['ls', '--help'], environment: env);
    expect(code, 0);
  });
}

class _CaptureTerminal implements CliTerminal {
  final StringBuffer out = StringBuffer();
  final StringBuffer err = StringBuffer();
  @override
  void writeOut(String text) => out.write(text);
  @override
  void writeOutBytes(List<int> bytes) =>
      writeOut(utf8.decode(bytes, allowMalformed: true));
  @override
  void writeErr(String text) => err.write(text);
  @override
  void writeErrBytes(List<int> bytes) =>
      writeErr(utf8.decode(bytes, allowMalformed: true));
  @override
  Future<void> flush() async {}
  @override
  bool get stdinHasTerminal => false;
  @override
  bool get stdoutHasTerminal => false;
  @override
  Future<String?> readLine() async => null;
}

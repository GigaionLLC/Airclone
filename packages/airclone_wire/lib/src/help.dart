/// Help texts (golden-tested in test/help_test.dart).
library;

const String kCommandsBlock = '''Commands:
  places [--json]                          List places (all saved places for the terminal switch)
  ls <place>[:<path>] [--limit N] [--json] List a folder
  find <place>[:<path>] <words...>         Search names below a folder
  stat <place>:<path>                      File or folder details
  size <place>:<path>                      Count files and bytes (may take minutes)
  cat <place>:<path>                       Print a text file
  mkdir <place>:<path>                     Make one folder
  copy|move <src> <dst>                    Copy or move between places (never replaces unasked)
  rename <place>:<path> <newName>          Rename one entry
  delete <place>:<path>...                 Always asks in an Airclone window
  task list | task run <id> [--no-wait]    Saved tasks
  transfers | stop <jobId>                 Running transfers
  console <rclone command>...              Run an rclone command as the app console does
  cli status|on|off                        Let commands in a terminal use Airclone (typed yes)
  mcp status|allow|deny|off                Assistant access for MCP (typed yes)
Global: --json  --dry-run  --limit N  --timeout SEC  --wait  --no-wait
Exit: 0 ok, 1 failed, 2 bad args/could not start, 3 asked and not approved, 4 refused by settings/permission''';

const String kExitLine =
    'Exit: 0 ok; 1 failed or partial; 2 bad arguments or could not start; 3 asked and not approved; 4 refused by settings or permission.';

const String kAlwaysAskNote =
    'Delete, replace and sync always ask in an Airclone window; a program that can run commands can use the terminal switch too.';

/// Replace the command word in the help templates with the name this program
/// was started by. The JSON server key stays `airclone`.
String _withProgram(String text, String programName) {
  if (programName == 'airclone') return text;
  return text
      .replaceAll('{"mcpServers":{"airclone":', '{"mcpServers":{"@@SERVER@@":')
      .replaceAll('airclone', programName)
      .replaceAll('{"mcpServers":{"@@SERVER@@":', '{"mcpServers":{"airclone":');
}

String rootHelpText({String programName = 'airclone-cli'}) => _withProgram('''
Airclone command line.

Usage: airclone <command> [options]
       airclone --mcp [--only look|read]

$kCommandsBlock

A place can be given by name or id; use the id when its name contains ':'.
Commands and settings changes that ask need a real terminal and a typed yes.
Run airclone <command> --help for details of one command.
''', programName);

const Map<String, String> _commandHelp = {
  'places':
      '''Usage: airclone places [--json]
Lists the saved places commands in a terminal may use: name, kind and place id.
Use the id when a place name contains ':' (for example Data (D:)).
Options: --json prints one JSON envelope. --limit and --timeout do not apply.
Example: airclone places
Example: airclone places --json
Shows no credentials or secrets; only names, kinds and ids.
$kAlwaysAskNote
$kExitLine''',
  'ls':
      '''Usage: airclone ls <place>[:<path>] [--limit N] [--json]
Lists the entries in one folder inside a saved place. Prints names and details
only; it cannot read file contents. Limit: 500 entries per call.
Options: --limit N (1..500); --json prints one JSON envelope.
Example: airclone ls "Google Drive:Backups" --json
Example: airclone ls "Google Drive:Backups/Photos"
Names with control signs are shown with U+XXXX in text; --json keeps exact escaped names.
$kAlwaysAskNote
$kExitLine''',
  'find':
      '''Usage: airclone find <place>[:<path>] <words...> [--limit N] [--timeout SEC] [--json]
Searches file and folder names below a folder inside a saved place.
Options: --limit N (1..100); --timeout SEC; --json.
Limit: 100 hits over at most 250000 scanned entries.
Example: airclone find "Google Drive:Backups" invoice
Example: airclone find "NAS:Archive" 2026 --limit 20 --json
$kAlwaysAskNote
$kExitLine''',
  'stat':
      '''Usage: airclone stat <place>:<path> [--json]
Shows details of one file or folder inside a saved place.
Options: --json prints one JSON envelope; no file contents are read.
Prints type, name, size, modification time and MIME type when known.
Example: airclone stat "Google Drive:Docs/report.pdf"
Example: airclone stat "Google Drive:Docs/report.pdf" --json
$kAlwaysAskNote
$kExitLine''',
  'size':
      '''Usage: airclone size <place>:<path> [--timeout SEC] [--json]
Counts files and bytes below a folder inside a saved place. May take minutes.
Options: --timeout SEC (up to 300); --json prints one JSON envelope.
Example: airclone size "Google Drive:Backups"
Example: airclone size "Google Drive:Backups" --timeout 60 --json
Unknown sizes are reported as sizeless; an incomplete scan exits 1.
$kAlwaysAskNote
$kExitLine''',
  'cat':
      '''Usage: airclone cat <place>:<path> [--json]
Prints the text of one file inside a saved place as raw UTF-8 on stdout.
Options: --json returns the text inside a JSON envelope instead.
Limit: 262144 bytes per file; binary files are refused.
Example: airclone cat "Google Drive:Notes/todo.txt"
Example: airclone cat "Google Drive:Notes/todo.txt" --json
$kAlwaysAskNote
$kExitLine''',
  'mkdir':
      '''Usage: airclone mkdir <place>:<path> [--json]
Makes one new folder inside a saved place; never replaces anything.
Options: --json prints one JSON envelope.
Example: airclone mkdir "Google Drive:Backups/New"
Example: airclone mkdir "Google Drive:Backups/New" --json
Names are checked for the target system; an existing name is refused.
$kAlwaysAskNote
$kExitLine''',
  'copy':
      '''Usage: airclone copy <src> <dst> [--dry-run] [--no-wait] [--json]
Copies a file or folder between saved places (cloud or local). Never replaces unasked.
Waits until the transfer ends, then says how it ended; --no-wait returns at once.
Options: --dry-run plans only; --no-wait; --json prints one JSON envelope.
Example: airclone copy "Google Drive:Photos" "NAS:Backup/Photos"
Example: airclone copy "Google Drive:Photos" "NAS:Backup/Photos" --dry-run --json
Example: airclone copy "Google Drive:Photos" "NAS:Backup/Photos" --no-wait
Replacing an existing name always asks in an Airclone window.
$kAlwaysAskNote
$kExitLine''',
  'move':
      '''Usage: airclone move <src> <dst> [--dry-run] [--no-wait] [--json]
Moves a file or folder between saved places (cloud or local). Never replaces unasked.
Waits until the transfer ends, then says how it ended; --no-wait returns at once.
Options: --dry-run plans only; --no-wait; --json prints one JSON envelope.
Example: airclone move "Google Drive:Photos" "NAS:Backup/Photos"
Example: airclone move "Google Drive:Photos" "NAS:Backup/Photos" --dry-run --json
Example: airclone move "Google Drive:Photos" "NAS:Backup/Photos" --no-wait
Replacing an existing name always asks in an Airclone window.
$kAlwaysAskNote
$kExitLine''',
  'rename':
      '''Usage: airclone rename <place>:<path> <newName> [--dry-run] [--json]
Renames one entry inside a saved place. Never replaces unasked.
Options: --dry-run plans only; --json prints one JSON envelope.
Example: airclone rename "Google Drive:Docs/report.pdf" report-2026.pdf
Example: airclone rename "Google Drive:Docs/report.pdf" report-2026.pdf --dry-run --json
Names are checked for the target system; an existing target asks in an Airclone window.
$kAlwaysAskNote
$kExitLine''',
  'delete':
      '''Usage: airclone delete <place>:<path>... [--dry-run] [--json]
Deletes entries inside one saved place. Always asks in an Airclone window.
Options: --dry-run plans only; --json prints one JSON envelope.
Limit: 100 paths per call; local disks move items to the bin.
Example: airclone delete "Google Drive:Temp/a.txt" "Google Drive:Temp/b.txt"
Example: airclone delete "Google Drive:Temp/a.txt" --dry-run --json
$kAlwaysAskNote
$kExitLine''',
  'task list':
      '''Usage: airclone task list [--json]
Lists saved tasks. Only tasks whose places are allowed for MCP are listed there;
commands in a terminal list all saved tasks.
Options: --json prints one JSON envelope.
Example: airclone task list
Example: airclone task list --json
Running a task is done with: airclone task run <id>
$kAlwaysAskNote
$kExitLine''',
  'task run':
      '''Usage: airclone task run <id> [--no-wait] [--timeout SEC] [--json]
Runs one saved task and waits until it ends, then says how it ended.
Options: --no-wait returns the job number at once; --timeout SEC; --json.
Example: airclone task run t_ab12
Example: airclone task run t_ab12 --no-wait --json
Use airclone stop <jobId> to stop a running task; --no-wait prints its number.
Tasks that sync, move or can delete always ask in an Airclone window.
$kAlwaysAskNote
$kExitLine''',
  'task':
      '''Usage: airclone task list [--json] | airclone task run <id> [--no-wait] [--json]
Lists saved tasks or runs one by id, waiting until it ends, and says how it ended.
Options: --no-wait returns the job number at once; --timeout SEC; --json.
Example: airclone task list
Example: airclone task run t_ab12 --no-wait
Use airclone transfers to see the running transfer.
$kAlwaysAskNote
$kExitLine''',
  'transfers':
      '''Usage: airclone transfers [--json]
Lists running and recent transfers with their state and progress.
Options: --json prints one JSON envelope.
Example: airclone transfers
Example: airclone transfers --json
Stop one transfer with: airclone stop <jobId>
$kAlwaysAskNote
$kExitLine''',
  'stop':
      '''Usage: airclone stop <jobId> [--json]
Stops one running transfer by its job id.
Options: --json prints one JSON envelope.
Prints whether the transfer was stopped; a refusal or failure exits 1.
Example: airclone stop 12
Example: airclone stop 12 --json
$kAlwaysAskNote
$kExitLine''',
  'console': '''Usage: airclone console [rclone] <rclone command>...
Runs one rclone command as Airclone's command console does: same command list,
same refusals, your saved clouds and folders. Everything after console is
passed to rclone as it is; the leading word rclone is dropped if you type it.
Commands that delete or overwrite run at once, just like rclone; nothing asks.
stdout is rclone's stdout; stderr is redacted; the exit code is rclone's.
Refusals print airclone: ... on stderr and exit 2, 3 or 4.
Needs both terminal switches on: Settings -> Assistant access,
"Let commands in a terminal use Airclone" and "rclone commands in the terminal".
Example: airclone console lsl "Google Drive:Photos"
Example: airclone console copy ./a work:b --checksum
$kExitLine''',
  'cli status': '''Usage: airclone cli status [--json]
Shows whether commands in a terminal may use Airclone.
Options: --json prints one JSON envelope.
Example: airclone cli status
Example: airclone cli status --json
Changes are made with: airclone cli on | airclone cli off
Also warns when assistant settings could not be read.
$kExitLine''',
  'cli on': '''Usage: airclone cli on [--json]
Turns on "Commands in a terminal": all saved places and all actions become available.
Delete, replace and sync still ask in an Airclone window.
Any program that can run commands on this computer can use this switch too.
Needs a real terminal and a typed yes; any other answer changes nothing (exit 4).
Keeps no old grants: off to on is one switch. A program that controls your whole computer can change any setting; this cannot stop that.
Example: airclone cli on
Example: airclone cli on --json
$kExitLine''',
  'cli off': '''Usage: airclone cli off [--json]
Turns off "Commands in a terminal". New terminal commands are refused at once.
Needs a real terminal and a typed yes; any other answer changes nothing (exit 4).
A program that controls your whole computer can change any setting; this cannot stop that.
Keeps saved places and assistant settings; only this terminal switch turns off.
Example: airclone cli off
Example: airclone cli off --json
$kExitLine''',
  'cli': '''Usage: airclone cli status|on|off [--json]
Shows or changes "Commands in a terminal" (all saved places and actions).
on and off need a real terminal and a typed yes; any other answer cancels (exit 4).
When on, delete, replace and sync still ask in an Airclone window.
Any program that can run commands on this computer can use this switch too.
A program that controls your whole computer can change any setting; this cannot stop that.
Example: airclone cli on
Example: airclone cli status --json
$kExitLine''',
  'mcp status': '''Usage: airclone mcp status [--json]
Shows Assistant access for MCP: master switch, places and permissions.
Also warns about damaged or unknown-version assistant settings.
Options: --json prints one JSON envelope.
Example: airclone mcp status
Example: airclone mcp status --json
Changes: airclone mcp allow <place> <permission>[,...] | deny | off.
$kExitLine''',
  'mcp allow': '''Usage: airclone mcp allow <place> <permission>[,...] [--json]
Allows the assistant to work in a place with the listed permissions.
Permissions: look,read,add,move,delete,tasks,all.
Turns Assistant access on if it was off; a place with no permissions stays absent.
<place> is a label/id from airclone places, or <remote>:<folder> / local place folder.
Needs a real terminal and a typed yes; any other answer changes nothing (exit 4).
A program that controls your whole computer can change any setting; this cannot stop that.
Example: airclone mcp allow "Google Drive:Backups" look,read
Example: airclone mcp allow "NAS" read,add --json
$kExitLine''',
  'mcp deny': '''Usage: airclone mcp deny <place> [<permission>[,...]] [--json]
Removes listed permissions from a place, or the whole place when none are listed.
Cannot widen anything.
Needs a real terminal and a typed yes; any other answer changes nothing (exit 4).
A program that controls your whole computer can change any setting; this cannot stop that.
Example: airclone mcp deny "Google Drive:Backups" read
Example: airclone mcp deny "Google Drive:Backups" --json
$kExitLine''',
  'mcp off': '''Usage: airclone mcp off [--json]
Turns Assistant access for MCP off; grants are kept for later but unusable while off.
Needs a real terminal and a typed yes; any other answer changes nothing (exit 4).
A program that controls your whole computer can change any setting; this cannot stop that.
Turning this off stops new MCP requests at once.
Example: airclone mcp off
Example: airclone mcp off --json
$kExitLine''',
  'mcp': '''Usage: airclone mcp status|allow|deny|off [--json]
Shows or changes Assistant access for MCP (ticked places and permissions).
allow/deny/off need a real terminal and a typed yes; any other answer cancels (exit 4).
Turning this off stops new requests at once; grants are kept for later.
A program that controls your whole computer can change any setting; this cannot stop that.
Example: airclone mcp status
Example: airclone mcp allow "NAS" look,read
$kExitLine''',
  'mcp server': '''Usage: airclone --mcp [--only look|read]
Starts the MCP server on stdin/stdout (newline-delimited JSON-RPC 2.0).
No network port is opened; only programs started on this computer can talk to it.
--only look narrows permissions to names and details; --only read allows reading text files too.
--only can only narrow saved Assistant access; it never widens anything.
stdout carries only protocol messages; logs go to stderr. Stdin end exits 0.
If Assistant access is off, prints one line on stderr and exits 4.
Example: {"mcpServers":{"airclone":{"command":"airclone","args":["--mcp"]}}}
Example: airclone --mcp --only look
$kExitLine''',
};

String helpTextFor(String topic, {String programName = 'airclone-cli'}) {
  final text =
      topic == '--mcp' || topic == 'mcp-server' || topic == 'mcp --only'
      ? _commandHelp['mcp server']!
      : _commandHelp[topic];
  if (text == null) return rootHelpText(programName: programName);
  return _withProgram(text, programName);
}

Map<String, String> get allCommandHelp => Map.unmodifiable({
  for (final entry in _commandHelp.entries)
    entry.key: _withProgram(entry.value, 'airclone-cli'),
});

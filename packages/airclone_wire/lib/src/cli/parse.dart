import 'package:airclone_ipc/airclone_ipc.dart' show BridgeLimits;

import '../exit_codes.dart';
import '../help.dart';
import '../json_safe.dart';
import '../wire_error.dart';

/// Top-level command words, in the order the help lists them. The Linux and
/// macOS runners hand over on these as the FIRST argument, plus `--mcp`; their
/// lists are held to this one by a test.
const List<String> kCommandNames = [
  'places',
  'ls',
  'find',
  'stat',
  'size',
  'cat',
  'mkdir',
  'copy',
  'move',
  'rename',
  'delete',
  'task',
  'transfers',
  'stop',
  'console',
  'cli',
  'mcp',
];

class GlobalOptions {
  final bool json;
  final bool dryRun;
  final bool wait;
  final bool noWait;
  final int? limit;
  final int? timeoutSeconds;

  const GlobalOptions({
    this.json = false,
    this.dryRun = false,
    this.wait = false,
    this.noWait = false,
    this.limit,
    this.timeoutSeconds,
  });

  Duration? get timeout =>
      timeoutSeconds == null ? null : Duration(seconds: timeoutSeconds!);
}

class RenderContext {
  final String? srcLabel;
  final String? dstLabel;
  final String? placeArg;
  final String? pathArg;
  final String? oldName;
  final String? newName;
  final String? taskId;
  final String? jobId;

  /// True when a place token had more than one ':' (the name itself may hold
  /// one), so a not_found error should point at the place id instead.
  final bool ambiguousColon;

  const RenderContext({
    this.srcLabel,
    this.dstLabel,
    this.placeArg,
    this.pathArg,
    this.oldName,
    this.newName,
    this.taskId,
    this.jobId,
    this.ambiguousColon = false,
  });
}

sealed class CliAction {}

class HelpAction extends CliAction {
  final String text;
  HelpAction(this.text);
}

class McpAction extends CliAction {
  final String? only;
  McpAction(this.only);
}

class CallAction extends CliAction {
  final String command;
  final Map<String, Object?> args;
  final GlobalOptions options;
  final String renderKind;
  final RenderContext context;

  CallAction({
    required this.command,
    required this.args,
    required this.options,
    required this.renderKind,
    this.context = const RenderContext(),
  });
}

class SettingsAction extends CliAction {
  final String action;
  final Map<String, Object?> args;
  final GlobalOptions options;
  final String
  kind; // cliStatus, cliOn, cliOff, mcpStatus, mcpAllow, mcpDeny, mcpOff

  SettingsAction({
    required this.action,
    required this.args,
    required this.options,
    required this.kind,
  });

  bool get needsConfirmation => kind != 'cliStatus' && kind != 'mcpStatus';

  List<String> get promptLines {
    final warning =
        'A program that controls your whole computer can change any setting; this cannot stop that.';
    switch (kind) {
      case 'cliOn':
        return [
          'This will let commands in a terminal use all saved places and all actions.',
          'Delete, replace and sync still ask in an Airclone window.',
          'Any program that can run commands on this computer can use this switch too.',
          warning,
        ];
      case 'cliOff':
        return ['This will turn commands in a terminal off.', warning];
      case 'mcpAllow':
        final placeText = _displayArg(args['place']);
        final path = args['path'];
        final place = path is String && path.isNotEmpty
            ? '$placeText:${_displayArg(path)}'
            : placeText;
        final permissions = (args['permissions'] as List?)?.join(', ') ?? '';
        return [
          'This will allow the assistant to use "$place" for: $permissions.',
          'It also turns Assistant access on if it is off.',
          warning,
        ];
      case 'mcpDeny':
        final place = _displayArg(args['place']);
        final permissions = (args['permissions'] as List?) ?? const [];
        if (permissions.isEmpty) {
          return [
            'This will remove "$place" from the assistant\'s places.',
            warning,
          ];
        }
        return [
          'This will remove ${permissions.join(', ')} from "$place".',
          warning,
        ];
      case 'mcpOff':
        return [
          'This will turn Assistant access off.',
          'Grants are kept for later, but nothing can use them while it is off.',
          warning,
        ];
      default:
        return const [];
    }
  }
}

String _displayArg(Object? value) {
  final text = value is String ? value : '';
  return displayName(text);
}

class ParsedArgs {
  final List<String> positional;
  final GlobalOptions options;
  final String? only;
  final bool sawMcpFlag;

  ParsedArgs({
    required this.positional,
    required this.options,
    required this.only,
    required this.sawMcpFlag,
  });
}

WireError _bad(String message) =>
    WireError(kBadArgumentsCode, message, exitCodeOverride: CliExit.usage);

CliAction parseCliArguments(
  List<String> argv, {
  String programName = 'airclone-cli',
  String? workingDirectory,
}) {
  if (argv.isEmpty) {
    throw _bad(
      'No command given. Run $programName --help for the list of commands.',
    );
  }

  if (argv.first == 'console') {
    final rest = argv.sublist(1);
    if (rest.isEmpty ||
        (rest.length == 1 && (rest[0] == '--help' || rest[0] == '-h'))) {
      return HelpAction(helpTextFor('console', programName: programName));
    }
    final words = rest.first == 'rclone' ? rest.sublist(1) : [...rest];
    if (words.isEmpty) {
      throw _bad('console needs an rclone command after rclone.');
    }
    if (words.length > BridgeLimits.maxConsoleWords) {
      throw _bad(
        'console takes at most ${BridgeLimits.maxConsoleWords} words.',
      );
    }
    var total = 0;
    for (final word in words) {
      if (word.length > BridgeLimits.maxConsoleWordChars) {
        throw _bad(
          'A console word is longer than '
          '${BridgeLimits.maxConsoleWordChars} characters.',
        );
      }
      total += word.length;
    }
    if (total > BridgeLimits.maxConsoleTotalChars) {
      throw _bad(
        'The console command is longer than '
        '${BridgeLimits.maxConsoleTotalChars} characters.',
      );
    }
    final cwd = workingDirectory ?? '';
    if (cwd.length > BridgeLimits.maxConsoleCwdChars) {
      throw _bad('The working folder path is too long.');
    }
    return CallAction(
      command: 'console',
      args: {'words': words, 'cwd': cwd},
      options: const GlobalOptions(),
      renderKind: 'console',
    );
  }

  if (_wantsHelp(argv)) {
    return HelpAction(_helpFor(argv, programName));
  }

  final parsed = _parseTokens(argv);
  if (parsed.sawMcpFlag) {
    if (parsed.positional.isNotEmpty) {
      throw _bad('--mcp cannot be combined with a command.');
    }
    final only = parsed.only;
    if (only != null && only != 'look' && only != 'read') {
      throw _bad('--only needs look or read.');
    }
    return McpAction(only);
  }
  if (parsed.only != null) {
    throw _bad('--only is only valid with --mcp.');
  }
  final args = parsed.positional;
  if (args.isEmpty) {
    throw _bad(
      'No command given. Run $programName --help for the list of commands.',
    );
  }
  final command = args.first;
  final rest = args.sublist(1);
  final o = parsed.options;

  switch (command) {
    case 'places':
      _expectCount(command, rest, 0);
      return CallAction(
        command: 'places',
        args: {},
        options: o,
        renderKind: 'places',
      );
    case 'ls':
      _expectCount(command, rest, 1);
      final place = _parsePlace(rest[0]);
      return CallAction(
        command: 'list',
        args: {
          'place': place.place,
          'path': place.path,
          if (o.limit != null) 'limit': o.limit,
        },
        options: o,
        renderKind: 'ls',
        context: RenderContext(
          placeArg: place.place,
          pathArg: place.path,
          ambiguousColon: _manyColons(rest[0]),
        ),
      );
    case 'find':
      if (rest.length < 2) {
        throw _bad('find needs <place>[:<path>] and at least one search word.');
      }
      final place = _parsePlace(rest[0]);
      final words = rest.sublist(1);
      return CallAction(
        command: 'search',
        args: {
          'place': place.place,
          'path': place.path,
          'query': words.join(' '),
          if (o.limit != null) 'limit': o.limit,
        },
        options: o,
        renderKind: 'find',
        context: RenderContext(
          placeArg: place.place,
          pathArg: place.path,
          ambiguousColon: _manyColons(rest[0]),
        ),
      );
    case 'stat':
      _expectCount(command, rest, 1);
      final place = _parsePlace(rest[0]);
      return CallAction(
        command: 'details',
        args: {'place': place.place, 'path': place.path},
        options: o,
        renderKind: 'stat',
        context: RenderContext(
          placeArg: place.place,
          pathArg: place.path,
          ambiguousColon: _manyColons(rest[0]),
        ),
      );
    case 'size':
      _expectCount(command, rest, 1);
      final place = _parsePlace(rest[0]);
      return CallAction(
        command: 'folder_size',
        args: {
          'place': place.place,
          'path': place.path,
          if (o.timeoutSeconds != null) 'timeout': o.timeoutSeconds,
        },
        options: o,
        renderKind: 'size',
        context: RenderContext(
          placeArg: place.place,
          pathArg: place.path,
          ambiguousColon: _manyColons(rest[0]),
        ),
      );
    case 'cat':
      _expectCount(command, rest, 1);
      final place = _parsePlace(rest[0]);
      return CallAction(
        command: 'read_file',
        args: {'place': place.place, 'path': place.path},
        options: o,
        renderKind: 'cat',
        context: RenderContext(
          placeArg: place.place,
          pathArg: place.path,
          ambiguousColon: _manyColons(rest[0]),
        ),
      );
    case 'mkdir':
      _expectCount(command, rest, 1);
      if (o.dryRun) {
        throw _bad('mkdir does not support --dry-run.');
      }
      final place = _parsePlace(rest[0]);
      if (place.path.isEmpty) {
        throw _bad('mkdir needs a folder path inside the place.');
      }
      final slash = place.path.lastIndexOf('/');
      final parent = slash < 0 ? '' : place.path.substring(0, slash);
      final name = slash < 0 ? place.path : place.path.substring(slash + 1);
      if (name.isEmpty) {
        throw _bad('mkdir needs a folder name after the last "/".');
      }
      return CallAction(
        command: 'new_folder',
        args: {'place': place.place, 'parent': parent, 'name': name},
        options: o,
        renderKind: 'mkdir',
        context: RenderContext(
          placeArg: place.place,
          pathArg: place.path,
          ambiguousColon: _manyColons(rest[0]),
        ),
      );
    case 'copy':
      _expectCount(command, rest, 2);
      final src = _parsePlace(rest[0]);
      final dst = _parsePlace(rest[1]);
      return CallAction(
        command: 'copy',
        args: {
          'srcPlace': src.place,
          'srcPath': src.path,
          'dstPlace': dst.place,
          'dstPath': dst.path,
          if (o.dryRun) 'dryRun': true,
        },
        options: o,
        renderKind: 'copy',
        context: RenderContext(
          srcLabel: _tokenLabel(rest[0], src),
          dstLabel: _tokenLabel(rest[1], dst),
          ambiguousColon: _manyColons(rest[0]) || _manyColons(rest[1]),
        ),
      );
    case 'move':
      _expectCount(command, rest, 2);
      final src = _parsePlace(rest[0]);
      final dst = _parsePlace(rest[1]);
      return CallAction(
        command: 'move',
        args: {
          'srcPlace': src.place,
          'srcPath': src.path,
          'dstPlace': dst.place,
          'dstPath': dst.path,
          if (o.dryRun) 'dryRun': true,
        },
        options: o,
        renderKind: 'move',
        context: RenderContext(
          srcLabel: _tokenLabel(rest[0], src),
          dstLabel: _tokenLabel(rest[1], dst),
          ambiguousColon: _manyColons(rest[0]) || _manyColons(rest[1]),
        ),
      );
    case 'rename':
      _expectCount(command, rest, 2);
      final place = _parsePlace(rest[0]);
      if (place.path.isEmpty) {
        throw _bad('rename needs a path inside the place.');
      }
      if (rest[1].isEmpty) {
        throw _bad('rename needs a new name.');
      }
      final oldName = place.path.contains('/')
          ? place.path.substring(place.path.lastIndexOf('/') + 1)
          : place.path;
      return CallAction(
        command: 'rename',
        args: {
          'place': place.place,
          'path': place.path,
          'newName': rest[1],
          if (o.dryRun) 'dryRun': true,
        },
        options: o,
        renderKind: 'rename',
        context: RenderContext(
          placeArg: place.place,
          pathArg: place.path,
          oldName: oldName,
          newName: rest[1],
          ambiguousColon: _manyColons(rest[0]),
        ),
      );
    case 'delete':
      if (rest.isEmpty) {
        throw _bad('delete needs at least one <place>:<path>.');
      }
      final refs = [for (final token in rest) _parsePlace(token)];
      final place = refs.first.place;
      for (final ref in refs) {
        if (ref.place != place) {
          throw _bad(
            'delete needs all paths in one place; run it once for each place.',
          );
        }
      }
      return CallAction(
        command: 'delete',
        args: {
          'place': place,
          'paths': [for (final ref in refs) ref.path],
          if (o.dryRun) 'dryRun': true,
        },
        options: o,
        renderKind: 'delete',
        context: RenderContext(
          placeArg: place,
          ambiguousColon: rest.any(_manyColons),
        ),
      );
    case 'task':
      if (rest.isEmpty) {
        throw _bad('task needs list or run.');
      }
      final sub = rest.first;
      final tail = rest.sublist(1);
      if (sub == 'list') {
        _expectCount('task list', tail, 0);
        return CallAction(
          command: 'tasks',
          args: {'action': 'list'},
          options: o,
          renderKind: 'taskList',
        );
      }
      if (sub == 'run') {
        _expectCount('task run', tail, 1);
        if (tail.first.isEmpty) {
          throw _bad('task run needs a task id.');
        }
        return CallAction(
          command: 'tasks',
          args: {'action': 'run', 'taskId': tail.first},
          options: o,
          renderKind: 'taskRun',
          context: RenderContext(taskId: tail.first),
        );
      }
      throw _bad('Unknown task subcommand: $sub');
    case 'transfers':
      _expectCount(command, rest, 0);
      return CallAction(
        command: 'transfers',
        args: {'action': 'list'},
        options: o,
        renderKind: 'transfers',
      );
    case 'stop':
      _expectCount(command, rest, 1);
      final jobId = int.tryParse(rest[0]);
      if (jobId == null || jobId <= 0) {
        throw _bad('stop needs a numeric job id.');
      }
      return CallAction(
        command: 'transfers',
        args: {'action': 'stop', 'jobId': jobId},
        options: o,
        renderKind: 'stop',
        context: RenderContext(jobId: rest[0]),
      );
    case 'cli':
      return _parseCliSettings(rest, o);
    case 'mcp':
      return _parseMcpSettings(rest, o);
    default:
      throw _bad(
        'Unknown command: $command. Run $programName --help for the list of commands.',
      );
  }
}

SettingsAction _parseCliSettings(List<String> rest, GlobalOptions o) {
  if (rest.isEmpty) {
    throw _bad('cli needs status, on or off.');
  }
  if (rest.length != 1) {
    throw _bad('cli takes exactly one of status, on or off.');
  }
  switch (rest.first) {
    case 'status':
      return SettingsAction(
        action: 'status',
        args: {},
        options: o,
        kind: 'cliStatus',
      );
    case 'on':
      return SettingsAction(
        action: 'cli.on',
        args: {},
        options: o,
        kind: 'cliOn',
      );
    case 'off':
      return SettingsAction(
        action: 'cli.off',
        args: {},
        options: o,
        kind: 'cliOff',
      );
    default:
      throw _bad('Unknown cli subcommand: ${rest.first}');
  }
}

SettingsAction _parseMcpSettings(List<String> rest, GlobalOptions o) {
  if (rest.isEmpty) {
    throw _bad('mcp needs status, allow, deny or off.');
  }
  final sub = rest.first;
  final tail = rest.sublist(1);
  if (sub == 'status') {
    _expectCount('mcp status', tail, 0);
    return SettingsAction(
      action: 'status',
      args: {},
      options: o,
      kind: 'mcpStatus',
    );
  }
  if (sub == 'off') {
    _expectCount('mcp off', tail, 0);
    return SettingsAction(
      action: 'mcp.off',
      args: {},
      options: o,
      kind: 'mcpOff',
    );
  }
  if (sub == 'allow') {
    _expectCount('mcp allow', tail, 2);
    final rawPlace = tail[0];
    if (rawPlace.isEmpty) throw _bad('mcp allow needs a place.');
    final permissions = _parsePermissions(tail[1], allowAll: true);
    if (permissions.isEmpty) {
      throw _bad('mcp allow needs at least one permission.');
    }
    final colon = rawPlace.indexOf(':');
    final String place;
    final String? path;
    if (colon >= 0) {
      place = rawPlace.substring(0, colon);
      path = rawPlace.substring(colon + 1);
      if (place.isEmpty) throw _bad('Missing place before ":" in "$rawPlace".');
    } else {
      place = rawPlace;
      path = null;
    }
    return SettingsAction(
      action: 'mcp.allow',
      args: {'place': place, 'path': ?path, 'permissions': permissions},
      options: o,
      kind: 'mcpAllow',
    );
  }
  if (sub == 'deny') {
    if (tail.isEmpty || tail.length > 2) {
      throw _bad('mcp deny takes <place> and optional <permission>[,...].');
    }
    final place = tail[0];
    if (place.isEmpty) throw _bad('mcp deny needs a place.');
    final permissions = tail.length == 2
        ? _parsePermissions(tail[1], allowAll: true)
        : <String>[];
    return SettingsAction(
      action: 'mcp.deny',
      args: {
        'place': place,
        if (permissions.isNotEmpty) 'permissions': permissions,
      },
      options: o,
      kind: 'mcpDeny',
    );
  }
  throw _bad('Unknown mcp subcommand: $sub');
}

const List<String> _permissionOrder = [
  'look',
  'read',
  'add',
  'move',
  'delete',
  'tasks',
];

List<String> _parsePermissions(String raw, {required bool allowAll}) {
  final parts = raw.split(',');
  final chosen = <String>{};
  for (final part in parts) {
    final token = part.trim();
    if (token.isEmpty) {
      throw _bad('Empty permission in "$raw".');
    }
    if (token == 'all') {
      if (!allowAll) throw _bad('Unknown permission: $token');
      chosen.addAll(_permissionOrder);
      continue;
    }
    if (!_permissionOrder.contains(token)) {
      throw _bad(
        'Unknown permission: $token (use look, read, add, move, delete, tasks, all).',
      );
    }
    chosen.add(token);
  }
  return [
    for (final name in _permissionOrder)
      if (chosen.contains(name)) name,
  ];
}

class _PlaceRef {
  final String place;
  final String path;
  const _PlaceRef(this.place, this.path);
}

bool _manyColons(String token) => ':'.allMatches(token).length > 1;

_PlaceRef _parsePlace(String token) {
  final colon = token.indexOf(':');
  if (colon < 0) return _PlaceRef(token, '');
  final place = token.substring(0, colon);
  if (place.isEmpty) {
    throw _bad('Missing place before ":" in "$token".');
  }
  return _PlaceRef(place, token.substring(colon + 1));
}

String _tokenLabel(String token, _PlaceRef ref) {
  if (ref.path.isNotEmpty) return ref.path;
  return ref.place;
}

void _expectCount(String command, List<String> rest, int count) {
  if (rest.length != count) {
    final suffix = count == 0
        ? 'takes no arguments'
        : count == 1
        ? 'needs one argument'
        : 'needs $count arguments';
    throw _bad('$command $suffix (got ${rest.length}).');
  }
}

ParsedArgs _parseTokens(List<String> argv) {
  final positional = <String>[];
  var json = false;
  var dryRun = false;
  var wait = false;
  var noWait = false;
  int? limit;
  int? timeoutSeconds;
  String? only;
  var sawMcp = false;
  var optionsEnded = false;

  for (var i = 0; i < argv.length; i++) {
    final token = argv[i];
    if (!optionsEnded && token == '--') {
      optionsEnded = true;
      continue;
    }
    if (!optionsEnded && token.startsWith('-') && token != '-') {
      if (token == '--json') {
        json = true;
        continue;
      }
      if (token == '--dry-run') {
        dryRun = true;
        continue;
      }
      if (token == '--wait') {
        wait = true;
        continue;
      }
      if (token == '--no-wait') {
        noWait = true;
        continue;
      }
      if (token == '--mcp') {
        sawMcp = true;
        continue;
      }
      if (token == '--limit' || token.startsWith('--limit=')) {
        final value = token == '--limit'
            ? (i + 1 < argv.length ? argv[++i] : null)
            : token.substring('--limit='.length);
        limit = _positiveInt('--limit', value);
        continue;
      }
      if (token == '--timeout' || token.startsWith('--timeout=')) {
        final value = token == '--timeout'
            ? (i + 1 < argv.length ? argv[++i] : null)
            : token.substring('--timeout='.length);
        timeoutSeconds = _positiveInt('--timeout', value);
        continue;
      }
      if (token == '--only' || token.startsWith('--only=')) {
        final value = token == '--only'
            ? (i + 1 < argv.length ? argv[++i] : null)
            : token.substring('--only='.length);
        if (value == null || value.isEmpty) {
          throw _bad('--only needs look or read.');
        }
        only = value;
        continue;
      }
      throw _bad('Unknown option: $token');
    }
    positional.add(token);
  }

  if (wait && noWait) {
    throw _bad('Use either --wait or --no-wait, not both.');
  }
  return ParsedArgs(
    positional: positional,
    options: GlobalOptions(
      json: json,
      dryRun: dryRun,
      wait: wait,
      noWait: noWait,
      limit: limit,
      timeoutSeconds: timeoutSeconds,
    ),
    only: only,
    sawMcpFlag: sawMcp,
  );
}

int _positiveInt(String option, String? raw) {
  final value = raw == null ? null : int.tryParse(raw);
  if (value == null || value <= 0) {
    throw _bad('$option needs a positive whole number.');
  }
  return value;
}

bool _wantsHelp(List<String> argv) {
  for (final token in argv) {
    if (token == '--help' || token == '-h') return true;
  }
  return false;
}

String _helpFor(List<String> argv, String programName) {
  final bare = <String>[];
  for (var i = 0; i < argv.length; i++) {
    final token = argv[i];
    if (token == '--help' || token == '-h') continue;
    if (token == '--mcp') {
      bare.add('--mcp');
      continue;
    }
    if (token == '--limit' || token == '--timeout' || token == '--only') {
      i++;
      continue;
    }
    if (token.startsWith('-') && token != '-') continue;
    bare.add(token);
  }
  if (bare.isEmpty) return rootHelpText(programName: programName);
  if (bare.first == '--mcp') {
    return helpTextFor('--mcp', programName: programName);
  }
  final command = bare.first;
  final second = bare.length > 1 ? bare[1] : null;
  if (!kCommandNames.contains(command)) {
    throw _bad(
      'Unknown command: $command. Run $programName --help for the list of commands.',
    );
  }
  if (command == 'console') {
    return helpTextFor('console', programName: programName);
  }
  if (command == 'task') {
    if (second == 'list' || second == 'run') {
      return helpTextFor('task $second', programName: programName);
    }
    return helpTextFor('task', programName: programName);
  }
  if (command == 'cli') {
    if (second == 'status' || second == 'on' || second == 'off') {
      return helpTextFor('cli $second', programName: programName);
    }
    return helpTextFor('cli', programName: programName);
  }
  if (command == 'mcp') {
    if (second == 'status' ||
        second == 'allow' ||
        second == 'deny' ||
        second == 'off') {
      return helpTextFor('mcp $second', programName: programName);
    }
    return helpTextFor('mcp', programName: programName);
  }
  return helpTextFor(command, programName: programName);
}

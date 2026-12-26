/// Every command there is, with what it takes. One that is not in here, or that
/// brings something else along, goes no further.
library;

import 'package:airclone_ipc/airclone_ipc.dart' show BridgeLimits;

import 'errors.dart';
import 'settings.dart';

typedef Args = Map<String, Object?>;
typedef _Check = bool Function(Object? value);

bool _path(Object? v) => v is String;
bool _text(Object? v) => v is String && v.isNotEmpty && v.length <= 1000;
bool _flag(Object? v) => v is bool;
_Check _upTo(int most) =>
    (v) => v is int && v >= 1 && v <= most;
_Check _oneOf(Set<String> all) =>
    (v) => all.contains(v);
bool _paths(Object? v) =>
    v is List && v.isNotEmpty && v.length <= 100 && v.every(_path);
bool _cursor(Object? v) => v is String && RegExp(r'^\d{1,9}$').hasMatch(v);
bool _consoleWords(Object? v) {
  if (v is! List || v.isEmpty || v.length > BridgeLimits.maxConsoleWords) {
    return false;
  }
  var total = 0;
  for (final word in v) {
    if (word is! String || word.length > BridgeLimits.maxConsoleWordChars) {
      return false;
    }
    total += word.length;
  }
  return total <= BridgeLimits.maxConsoleTotalChars;
}

bool _consoleCwd(Object? v) =>
    v is String && v.isNotEmpty && v.length <= BridgeLimits.maxConsoleCwdChars;

typedef _Takes = ({Map<String, _Check> must, Map<String, _Check> may});

const _twoPlaces = (
  must: {
    'srcPlace': _text,
    'srcPath': _path,
    'dstPlace': _text,
    'dstPath': _path,
  },
  may: {'dryRun': _flag},
);

final _commands = <String, _Takes>{
  'places': (must: const {}, may: const {}),
  'list': (
    must: const {'place': _text, 'path': _path},
    may: {'cursor': _cursor, 'limit': _upTo(500)},
  ),
  'search': (
    must: const {'place': _text, 'path': _path, 'query': _text},
    may: {'cursor': _cursor, 'limit': _upTo(100)},
  ),
  'details': (must: const {'place': _text, 'path': _path}, may: const {}),
  'folder_size': (
    must: const {'place': _text, 'path': _path},
    may: {'timeout': _upTo(300)},
  ),
  'open_in_airclone': (
    must: const {'place': _text, 'path': _path},
    may: const {},
  ),
  'read_file': (
    must: const {'place': _text, 'path': _path},
    may: {'maxBytes': _upTo(256 * 1024)},
  ),
  'new_folder': (
    must: const {'place': _text, 'parent': _path, 'name': _text},
    may: const {},
  ),
  'copy': _twoPlaces,
  'move': _twoPlaces,
  'rename': (
    must: const {'place': _text, 'path': _path, 'newName': _text},
    may: const {'dryRun': _flag},
  ),
  'transfers': (
    must: {
      'action': _oneOf(const {'list', 'stop'}),
    },
    may: {'jobId': _upTo(1 << 52)},
  ),
  'tasks': (
    must: {
      'action': _oneOf(const {'list', 'run'}),
    },
    may: const {'taskId': _text},
  ),
  'delete': (
    must: const {'place': _text, 'paths': _paths},
    may: const {'dryRun': _flag},
  ),
  'console': (
    must: const {'words': _consoleWords, 'cwd': _consoleCwd},
    may: const {},
  ),
};

bool isCommand(String name) => _commands.containsKey(name);

/// Throws unless [args] are exactly what [command] takes.
void checkArgs(String command, Args args) {
  final takes = _commands[command];
  if (takes == null ||
      !takes.must.entries.every((e) => e.value(args[e.key])) ||
      !args.entries.every(
        (e) =>
            takes.must.containsKey(e.key) ||
            (takes.may[e.key]?.call(e.value) ?? false),
      )) {
    throw const AssistantError(AssistantCode.badRequest);
  }
}

/// What has to be allowed for [command], and in the place that which argument
/// names.
///
/// What goes into another place can be read there, so its source has to allow
/// reading too.
List<(String arg, Permission needed)> needsOf(
  String command, {
  required bool samePlace,
}) => switch (command) {
  'list' ||
  'search' ||
  'details' ||
  'folder_size' ||
  'open_in_airclone' => [('place', Permission.look)],
  'read_file' => [('place', Permission.read)],
  'new_folder' => [('place', Permission.add)],
  'rename' => [('place', Permission.move)],
  'delete' => [('place', Permission.delete)],
  'copy' => [
    ('dstPlace', Permission.add),
    if (!samePlace) ('srcPlace', Permission.read),
  ],
  'move' => [
    ('srcPlace', Permission.move),
    ('dstPlace', Permission.add),
    if (!samePlace) ('srcPlace', Permission.read),
  ],
  _ => const [],
};

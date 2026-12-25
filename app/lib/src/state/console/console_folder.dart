/// How the folder that is open beside a console becomes part of a command.
///
/// One rule decides everything here: a command that only reads may get the open
/// folder by itself, and a command that can create, change or delete anything
/// never does. Such a command is refused until its whole path is written in the
/// command line, where the user sees it.
///
/// All of it works on parsed tokens, and nothing here asks a remote anything.
library;

import 'package:flutter/foundation.dart';

import '../../rclone/models/remote.dart';
import '../../ui/layout_kit/address.dart' show addressOf;
import '../browser_controller.dart' show BrowserState;
import '../host_platform.dart';
import 'console_command.dart';
import 'console_redaction.dart';
import 'rclone_commands.dart';

/// The folder open in the files above a console.
@immutable
class ConsoleFolder {
  const ConsoleFolder(this.remote, this.path);

  /// Null on the start page, where no folder is open.
  static ConsoleFolder? of(BrowserState s) {
    final remote = s.remote;
    if (remote == null || s.activeIsConsole) return null;
    return ConsoleFolder(remote, s.openFolder);
  }

  final Remote remote;
  final String path;

  /// As rclone reads it: `photos-cloud:Trips/2026`, `C:/Users`.
  String get address => addressOf(remote, path);

  /// [name] in this folder.
  String join(String name) =>
      addressOf(remote, path.isEmpty ? name : '$path/$name');

  /// Why it cannot be part of a command, or null when it can.
  String? problem({required bool windows}) {
    if (!remote.isLocal) {
      // A command names a remote by its name, so the two have to be the same.
      if (remote.fs != '${remote.name}:' ||
          !_remoteName.hasMatch(remote.name)) {
        return 'the name of this remote cannot be used in a command';
      }
      if (windows && remote.name.length == 1) {
        return 'on Windows rclone takes "${remote.name}:" for a disk';
      }
    }
    return isTypeable(address)
        ? null
        : 'its name has a character that cannot be typed in the console';
  }

  @override
  bool operator ==(Object other) =>
      other is ConsoleFolder && other.remote == remote && other.path == path;

  @override
  int get hashCode => Object.hash(remote, path);
}

/// The names rclone allows for a remote.
final _remoteName = RegExp(
  r'^[\p{L}\p{N}_.+@][\p{L}\p{N}_.+@ -]*$',
  unicode: true,
);

/// Whether [text] comes back as the same single token when it is typed, and
/// reads as what it is. The console has no way to write a quote inside a name,
/// and a character that turns the direction of the text around would make the
/// preview read as another command than the one that runs.
bool isTypeable(String text) =>
    !text.contains('"') &&
    !text.runes.any(
      (c) =>
          c < 0x20 ||
          c >= 0x7f && c < 0xa0 ||
          c >= 0x2028 && c <= 0x202e ||
          c >= 0x2066 && c <= 0x2069,
    );

/// What [resolveConsole] made of a typed command.
@immutable
class ConsoleResolution {
  const ConsoleResolution(
    this.command, {
    this.usesFolder = false,
    this.refusal,
    this.offer,
  });

  /// Exactly what would run. While [refusal] is set nothing runs.
  final ConsoleCommand command;

  /// The open folder is part of [command] although it was not typed.
  final bool usesFolder;

  /// Why it does not run as it is typed.
  final String? refusal;

  /// The command with the open folder written into it, to put into the input for
  /// the user to check. It is never run by itself.
  final ConsoleCommand? offer;
}

/// Read-only commands about one folder: they get the open one when no path is
/// typed. Not the same as [CommandTier.safe], which also has commands that
/// create and copy.
const Set<String> _reads = {
  'ls', 'lsd', 'lsl', 'lsf', 'lsjson', 'size', 'tree', 'about', //
  'md5sum', 'sha1sum', 'hashsum',
};

/// How many whole paths a command must have. `cat` and the two checks only
/// read, but not one of them means "the folder that is open".
const Map<String, int> _paths = {
  'cat': 1, 'check': 2, 'cryptcheck': 2, //
  'mkdir': 1, 'touch': 1, 'rcat': 1, 'link': 1, 'settier': 1,
  'copy': 2, 'copyto': 2, 'copyurl': 1, 'backend': 1,
  'delete': 1, 'deletefile': 1, 'purge': 1, 'rmdir': 1, 'rmdirs': 1,
  'cleanup': 1, 'dedupe': 1, 'convmv': 1,
  'sync': 2, 'move': 2, 'moveto': 2, 'bisync': 2,
};

/// Commands that have something else before their path: a tier, a web address, a
/// subcommand.
const Set<String> _wordFirst = {'settier', 'copyurl', 'backend'};

const Set<String> _dedupeModes = {
  'interactive', 'skip', 'first', 'newest', 'oldest', //
  'largest', 'smallest', 'rename', 'list',
};

/// Commands that change nothing. For the words of a refusal only.
const Set<String> _onlyRead = {'cat', 'check', 'cryptcheck'};

/// The flags a command may have and still get the open folder. An unknown one
/// may write a file, or may take the next word as its value, and then nothing is
/// filled in.
const Set<String> _readSwitches = {
  '--recursive', '-R', '--files-only', '--dirs-only', '--human-readable', //
  '--fast-list', '--absolute', '--csv', '--dir-slash', '--full',
  '--json', '--no-modtime', '--no-mimetype', '--original', '--all', '--size',
  '--modtime', '--noreport', '--progress', '-P', '--verbose', '-v', '--quiet',
  '-q', '--ignore-case', '--base64', '--download',
};
const Set<String> _readValues = {
  '--max-depth', '--include', '--exclude', '--filter', '--min-size', //
  '--max-size', '--min-age', '--max-age', '--transfers', '--checkers',
  '--format', '-F', '--separator', '--time-format', '--hash-type', '--level',
  '--tpslimit', '--retries', '--timeout', '--contimeout', '--bwlimit',
};

/// Flags that mean something else in one command than in another: whether they
/// take the next word there.
const Map<(String verb, String flag), bool> _ownFlags = {
  ('lsf', '--hash'): true, // the name of a hash
  ('lsjson', '--hash'): false,
  ('rcat', '--size'): true,
};

/// Whether [flag] takes the next word in [verb], by what is known in [switches]
/// and [values]. Null when it is not known.
bool? _takesWord(
  String verb,
  String flag, {
  required Set<String> switches,
  required Set<String> values,
}) =>
    _ownFlags[(verb, flag)] ??
    (switches.contains(flag)
        ? false
        : values.contains(flag)
        ? true
        : null);

/// Flags known to stand alone, so that the word after them is a path.
const Set<String> _switches = {
  ..._readSwitches,
  '--dry-run', '-n', '--interactive', '-i', '--checksum', '-c', //
  '--update', '-u', '--size-only', '--ignore-existing', '--ignore-times', '-I',
  '--ignore-size', '--ignore-errors', '--ignore-checksum', '--immutable',
  '--track-renames', '--inplace', '--metadata', '-M', '--links', '-l',
  '--copy-links', '-L', '--one-file-system', '-x', '--no-traverse',
  '--no-check-dest', '--create-empty-src-dirs', '--delete-empty-src-dirs',
  '--delete-during', '--delete-before', '--delete-after', '--delete-excluded',
  '--rmdirs', '--leave-root', '--server-side-across-configs', '--resync',
  '--force', '--check-access', '--no-create', '--auto-filename', '-a', '--urls',
  '--no-clobber', '--unlink', '--by-hash', '--one-way', '--stats-one-line',
  '--suffix-keep-extension', '--use-server-modtime', '--no-update-modtime',
};

/// Flags known to take the next word, so that it is no path of the command.
const Set<String> _values = {
  ..._readValues,
  '--max-delete', '--max-delete-size', '--max-transfer', '--max-duration', //
  '--max-backlog', '--order-by', '--suffix', '--backup-dir', '--compare-dest',
  '--copy-dest', '--files-from', '--files-from-raw', '--include-from',
  '--exclude-from', '--filter-from', '--exclude-if-present', '--stats',
  '--stats-log-level', '--log-level', '--log-file', '--buffer-size',
  '--multi-thread-streams', '--multi-thread-cutoff', '--low-level-retries',
  '--retries-sleep', '--tpslimit-burst', '--modify-window', '--expire',
  '--timestamp', '-t', '--dedupe-mode', '--conflict-resolve',
  '--conflict-loser', '--conflict-suffix', '--name-transform', '--user-agent',
  '--chunk-size', '--option', '-o', '--cutoff-mode', '--track-renames-strategy',
};

const Set<String> _hashes = {
  'md5', 'sha1', 'sha-1', 'sha256', 'sha-256', 'sha512', 'sha-512', //
  'whirlpool', 'crc32', 'crc-32', 'blake3', 'xxh3', 'xxh128', 'quickxor',
  'quickxorhash', 'dropbox', 'dropboxhash', 'hidrive', 'mailru',
};

/// Works out what [typed] would run beside [folder], which is null in a console
/// that has a tab to itself and on the start page.
///
/// [remotes] are the names of the configured remotes. A name in the open folder
/// is only used when it cannot mean one of those.
ConsoleResolution resolveConsole(
  ConsoleCommand typed, {
  ConsoleFolder? folder,
  Iterable<String> remotes = const [],
  bool? windows,
}) {
  final win = windows ?? HostPlatform.isWindows;
  final asTyped = ConsoleResolution(typed);
  // Those are refused elsewhere, with a better reason.
  if (typed.isEmpty ||
      typed.tier == CommandTier.blocked ||
      hasCredentialDump(typed)) {
    return asTyped;
  }
  final usable = folder != null && folder.problem(windows: win) == null;

  if (_reads.contains(typed.verb) || typed.verb == 'cat') {
    final filled = usable ? _filled(typed, folder, remotes: remotes) : null;
    if (filled != null) return ConsoleResolution(filled, usesFolder: true);
    if (typed.verb != 'cat') return _unfilled(typed, folder, remotes, win);
  }
  if (folder == null && _onlyRead.contains(typed.verb)) return asTyped;
  if (_hasNoPath(typed)) return asTyped;

  final needed = _paths[typed.verb];
  if (needed == null) return asTyped;
  final words = _wordsOf(typed);
  final relative = words.sure.where(
    (w) => !isWholePath(typed.tokens[w], windows: win),
  );
  final whole = [
    ...words.sure,
    ...words.maybe,
  ].where((w) => isWholePath(typed.tokens[w], windows: win)).length;
  // A backend command has words of its own after the path.
  final loose = typed.verb == 'backend' && whole >= needed;
  if ((relative.isEmpty || loose) && whole >= needed) return asTyped;

  final offer = !usable
      ? null
      : _offer(typed, folder, words, relative.toList());
  return ConsoleResolution(
    typed,
    refusal: _refusal(typed.verb, needed, folder, win, offer != null),
    offer: offer,
  );
}

/// The few forms of these commands that work without any path.
bool _hasNoPath(ConsoleCommand typed) => switch (typed.verb) {
  'copyurl' => typed.flags.map(flagName).contains('--stdout'),
  'backend' => typed.tokens.elementAtOrNull(1) == 'help',
  _ => false,
};

/// A read-only command that did not get the folder. It runs as it is typed,
/// unless that is not what the user sees in it.
ConsoleResolution _unfilled(
  ConsoleCommand typed,
  ConsoleFolder? folder,
  Iterable<String> remotes,
  bool windows,
) {
  final read = _readable(typed);
  if (folder == null && read != null && read.path == null) {
    return ConsoleResolution(
      typed,
      refusal:
          '"${typed.verb}" needs a path, like photos:Trips/2026. No folder is '
          'open here.',
    );
  }
  if (folder == null || read == null) return ConsoleResolution(typed);
  final name = switch (read.path) {
    final at? => typed.tokens[at],
    null => '.',
  };
  final why = folder.problem(windows: windows);
  if (why != null && (name == '.' || _isNameInFolder(name))) {
    return ConsoleResolution(
      typed,
      refusal: 'The open folder cannot be used here: $why. Type a whole path.',
    );
  }
  if (why == null && _isRemote(name, remotes)) {
    return ConsoleResolution(
      typed,
      refusal:
          '"$name" is also the name of a remote. Type "$name:" for the remote, '
          'or the whole path of the folder.',
      offer: ConsoleCommand(
        [...typed.tokens]..[read.path!] = folder.join(name),
      ),
    );
  }
  return ConsoleResolution(typed);
}

String _refusal(
  String verb,
  int needed,
  ConsoleFolder? folder,
  bool windows,
  bool offered,
) {
  final paths = needed == 1 ? 'the whole path' : 'two whole paths';
  final example = folder != null && offered
      ? ''
      : ', like photos:Trips/2026 or ${windows ? 'C:/Photos' : '/home/me/Photos'}';
  final why = _onlyRead.contains(verb)
      ? '"$verb" needs $paths$example.'
      : '"$verb" needs $paths$example. It changes things, so the open folder is '
            'never filled in by itself.';
  final problem = folder?.problem(windows: windows);
  return problem == null
      ? why
      : '$why The open folder cannot be used: $problem.';
}

/// The command with the folder in it, or null when it must not get one.
ConsoleCommand? _filled(
  ConsoleCommand typed,
  ConsoleFolder folder, {
  required Iterable<String> remotes,
}) {
  if (typed.tier != CommandTier.safe) return null;
  final read = _readable(typed);
  if (read == null) return null;
  final at = read.path;
  if (at == null) {
    return typed.verb == 'cat'
        ? null
        : ConsoleCommand([...typed.tokens, folder.address]);
  }
  final name = typed.tokens[at];
  final String whole;
  if (name == '.') {
    if (typed.verb == 'cat') return null;
    whole = folder.address;
  } else if (_isNameInFolder(name) && !_isRemote(name, remotes)) {
    whole = folder.join(name);
  } else {
    return null;
  }
  return ConsoleCommand([...typed.tokens]..[at] = whole);
}

/// Where the path is in a command of which every word is understood, with null
/// for "it has none". Null when a word is not understood.
({int? path})? _readable(ConsoleCommand typed) {
  final words = <int>[];
  final t = typed.tokens;
  for (var i = 1; i < t.length; i++) {
    if (!t[i].startsWith('-')) {
      words.add(i);
      continue;
    }
    final name = flagName(t[i]);
    final inline = name.length < t[i].length;
    final takes = _takesWord(
      typed.verb,
      name,
      switches: _readSwitches,
      values: _readValues,
    );
    if (takes == null) return null;
    if (!takes || inline) continue;
    // Its value is missing: the folder must not become that value.
    if (++i >= t.length) return null;
  }
  if (typed.verb == 'hashsum') {
    if (words.isEmpty || !_hashes.contains(t[words.first].toLowerCase())) {
      return null;
    }
    words.removeAt(0);
  }
  return switch (words.length) {
    0 => (path: null),
    1 => (path: words.single),
    _ => null,
  };
}

/// Whether [text] can only be the name of something in the open folder. A colon
/// could be a remote or a disk, a backslash is a separator on one system and part
/// of a name on another, and `..` leaves the folder.
bool _isNameInFolder(String text) {
  if (text.isEmpty || !isTypeable(text)) return false;
  if (text.startsWith('-') || text.startsWith('~') || text.startsWith('/')) {
    return false;
  }
  if (text.contains(':') || text.contains(r'\')) return false;
  final parts = _bare(text).split('/');
  return parts.every((p) => p.isNotEmpty && p != '.' && p != '..');
}

/// Whether [name] is a remote of which the colon may have been forgotten.
bool _isRemote(String name, Iterable<String> remotes) =>
    remotes.contains(_bare(name));

String _bare(String text) =>
    text.endsWith('/') ? text.substring(0, text.length - 1) : text;

/// Whether rclone finds [token] without a "current folder", which nobody can see
/// in this app: `remote:path`, `:backend:path`, `/path`, `C:/path`.
bool isWholePath(String token, {required bool windows}) {
  if (token.isEmpty) return false;
  if (token.startsWith(':')) return token.indexOf(':', 1) > 0;
  if (windows) {
    if (token.startsWith('//') || token.startsWith(r'\\')) return true;
    // From the top of whichever disk is the current one.
    if (token.startsWith('/') || token.startsWith(r'\')) return false;
  } else if (token.startsWith('/')) {
    return true;
  }
  final colon = token.indexOf(':');
  if (colon <= 0) return false;
  if (windows && colon == 1) {
    // `C:Photos` is counted from the current folder of that disk.
    return token.length > 2 && (token[2] == '/' || token[2] == r'\');
  }
  final before = token.substring(0, colon);
  return !before.contains('/') && !before.contains(r'\');
}

/// The words of a command that are no flags. [maybe] ones stand behind a flag
/// this app does not know, so they may be its value.
({List<int> sure, List<int> maybe}) _wordsOf(ConsoleCommand cmd) {
  final sure = <int>[];
  final maybe = <int>[];
  final t = cmd.tokens;
  for (var i = 1; i < t.length; i++) {
    if (!t[i].startsWith('-') || t[i] == '-') {
      sure.add(i);
      continue;
    }
    final name = flagName(t[i]);
    final takes = _takesWord(
      cmd.verb,
      name,
      switches: _switches,
      values: _values,
    );
    if (name.length < t[i].length || takes == false) continue;
    if (i + 1 >= t.length || t[i + 1].startsWith('-')) continue;
    i++;
    if (takes == null) maybe.add(i);
  }
  if (_wordFirst.contains(cmd.verb) && sure.isNotEmpty) sure.removeAt(0);
  // rclone takes a mode that stands alone for the path. Nobody who types it
  // means that, and without a whole path nothing runs.
  if (cmd.verb == 'dedupe' &&
      sure.isNotEmpty &&
      _dedupeModes.contains(t[sure.first])) {
    sure.removeAt(0);
  }
  return (sure: sure, maybe: maybe);
}

/// The command with the open folder in it where one path is missing, or before
/// the one name that is typed without its folder. Null when that is not clear.
ConsoleCommand? _offer(
  ConsoleCommand typed,
  ConsoleFolder folder,
  ({List<int> sure, List<int> maybe}) words,
  List<int> relative,
) {
  // That could be the path already, or the start of one.
  if (words.maybe.isNotEmpty) return null;
  final t = [...typed.tokens];
  switch (relative.length) {
    case 0:
      // The folder would be taken for the word that comes first.
      if (_wordFirst.contains(typed.verb) &&
          !t.skip(1).any((w) => !w.startsWith('-'))) {
        return null;
      }
      // It would print every file in it.
      if (typed.verb == 'cat') return null;
      // It would be taken for the value of that flag.
      if (t.length > 1 &&
          t.last.startsWith('-') &&
          !t.last.contains('=') &&
          _takesWord(
                typed.verb,
                t.last,
                switches: _switches,
                values: const {},
              ) !=
              false) {
        return null;
      }
      t.add(folder.address);
    case 1 when t[relative.single] == '.':
      t[relative.single] = folder.address;
    case 1 when _isNameInFolder(t[relative.single]):
      t[relative.single] = folder.join(t[relative.single]);
    default:
      return null;
  }
  return ConsoleCommand(t);
}

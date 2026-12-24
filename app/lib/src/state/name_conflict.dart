/// Those of [paths] that are the same as another one but for their case, as in a
/// listing of everything in the folder [below]. What is in a folder that is
/// named already is not.
List<String> namesAlike(Iterable<String> paths, {String below = ''}) {
  final cut = below.isEmpty ? 0 : below.length + 1;
  final first = <String, String>{};
  final alike = <String>{};
  for (final full in paths) {
    if (full.length <= cut) continue;
    final path = full.substring(cut);
    final other = first.putIfAbsent(_folded(path), () => path);
    if (other != path) alike.addAll([other, path]);
  }
  bool isIn(String path) {
    for (var at = path.indexOf('/'); at > 0; at = path.indexOf('/', at + 1)) {
      if (alike.contains(path.substring(0, at))) return true;
    }
    return false;
  }

  return [
    for (final path in alike)
      if (!isIn(path)) path,
  ]..sort();
}

/// What to do when pasted/dropped files collide with existing names.
enum ConflictChoice { skip, overwrite, keepBoth, cancel }

/// A planned paste: copy/move source name [src] to destination name [dst].
typedef PastePlan = ({String src, String dst});

String _exact(String name) => name;
String _folded(String name) => name.toLowerCase();

/// The [names] that cannot be written as they are: something in [destNames]
/// has the name already, or an earlier one of [names] does.
///
/// With [ignoreCase] `A.txt` and `a.txt` are one name, as they are on Windows.
List<String> collidingNames(
  Iterable<String> names,
  Iterable<String> destNames, {
  bool ignoreCase = false,
}) {
  final key = ignoreCase ? _folded : _exact;
  final taken = destNames.map(key).toSet();
  return [
    for (final n in names)
      if (!taken.add(key(n))) n,
  ];
}

/// Resolves [names] against [destNames] under [choice] into the concrete set of
/// transfers to run; [collidingNames] says which names collide:
/// - [ConflictChoice.skip]: colliding names are dropped.
/// - [ConflictChoice.overwrite]: every name kept as-is (rclone replaces). Only
///   what is in the folder is replaced: of two incoming files that would land
///   on each other, the second gets a name of its own.
///   So does one of [unlike]: a file and a folder cannot replace each other.
/// - [ConflictChoice.keepBoth]: a colliding name gets one that nothing has,
///   neither in the folder nor among [names].
/// [ConflictChoice.cancel] is handled by the caller and yields an empty plan.
///
/// [ours] are names that other files of the same transfer will have there. One of
/// [names] that is among them gets a name of its own whatever the choice, which
/// was about what is in the folder: nothing may replace a file just moved in.
///
/// [folders] are those of [names] that are folders, for [numberedName].
List<PastePlan> planPaste(
  List<String> names,
  Set<String> destNames,
  ConflictChoice choice, {
  bool ignoreCase = false,
  Set<String> unlike = const {},
  Set<String> ours = const {},
  Set<String> folders = const {},
}) {
  if (choice == ConflictChoice.cancel) return const [];
  final key = ignoreCase ? _folded : _exact;
  final there = destNames.map(key).toSet();
  final used = {...destNames.map(_folded), ...names.map(_folded)};
  final incoming = <String>{};
  final coming = ours.map(key).toSet();
  final out = <PastePlan>[];
  for (final name in names) {
    final inFolder = there.contains(key(name));
    final twice = !incoming.add(key(name));
    var dst = name;
    if (coming.contains(key(name))) {
      dst = _free(name, used, folders.contains(name));
      used.add(_folded(dst));
    } else if (inFolder || twice) {
      if (choice == ConflictChoice.skip) continue;
      if (twice || choice == ConflictChoice.keepBoth || unlike.contains(name)) {
        dst = _free(name, used, folders.contains(name));
        used.add(_folded(dst));
      }
    }
    out.add((src: name, dst: dst));
  }
  return out;
}

/// [name] with a number, for one of its kind beside another: `report.pdf` →
/// `report (2).pdf`. Whatever is kept beside another one gets its name here.
///
/// The number goes before the ending, and before the whole of a double one such
/// as `.tar.gz`. A folder has no ending, whatever dots are in its name, and
/// neither has a dotfile (`.gitignore`).
String numberedName(String name, int number, {bool isFolder = false}) {
  final at = isFolder ? 0 : name.indexOf(_ending);
  final end = at > 0 ? at : name.length;
  return '${name.substring(0, end)} ($number)${name.substring(end)}';
}

final _ending = RegExp(r'(\.tar)?\.[^.]*$', caseSensitive: false);

/// Returns [name] if free, else the first `name (2)`, `name (3)`… not in
/// [existing] (see [numberedName]).
///
/// The new name differs from every one in [existing] by more than its case, so
/// it is free on every remote.
String uniqueName(String name, Set<String> existing, {bool isFolder = false}) =>
    existing.contains(name)
    ? _free(name, existing.map(_folded).toSet(), isFolder)
    : name;

String _free(String name, Set<String> folded, bool isFolder) {
  for (var i = 2; ; i++) {
    final candidate = numberedName(name, i, isFolder: isFolder);
    if (!folded.contains(_folded(candidate))) return candidate;
  }
}

// ---- Places -----------------------------------------------------------------

final _windowsPath = RegExp(r'^([A-Za-z]:[/\\]|\\\\)');

/// Where [path] on [fs] really is: the remote, then one part per folder.
///
/// The same place can be written in several ways. A disk and a pinned folder on
/// it are two remotes to the app, and a running job has the folder as part of
/// its fs, where a pane has it as a path.
List<String> placeOf(String fs, [String path = '']) {
  final joined =
      path.isEmpty || fs.isEmpty || fs.endsWith(':') || fs.endsWith('/');
  var full = '$fs${joined ? '' : '/'}$path';
  if (_windowsPath.hasMatch(full)) {
    full = full.replaceAll(r'\', '/');
    full = full[0].toUpperCase() + full.substring(1);
  }
  final colon = remoteEnd(full);
  var root = full.substring(0, colon);
  // `sftp:/x` starts at the top of the server, `sftp:x` in the home folder.
  if (full.startsWith('/', colon) && !_windowsPath.hasMatch(full)) root += '/';
  return [
    root,
    for (final part in full.substring(colon).split('/'))
      if (part.isNotEmpty) part,
  ];
}

/// The folder and the last name of a place written out whole: `gd:a/` and
/// `b.zip` for `gd:a/b.zip`. The name is empty for the top of a remote.
({String folder, String name}) splitPlace(String full) {
  if (_windowsPath.hasMatch(full)) full = full.replaceAll(r'\', '/');
  final start = remoteEnd(full);
  while (full.endsWith('/') && full.length > start + 1) {
    full = full.substring(0, full.length - 1);
  }
  final slash = full.lastIndexOf('/');
  final at = slash >= start ? slash + 1 : start;
  return (folder: full.substring(0, at), name: full.substring(at));
}

/// The end of the `remote:` in front of a path, 0 when there is none. A remote
/// written out with its options can hold a colon between quotes.
int remoteEnd(String full) {
  if (full.startsWith('/')) return 0;
  String? quote;
  for (var i = 1; i < full.length; i++) {
    final c = full[i];
    if (quote != null) {
      if (c == quote) quote = null;
    } else if (c == '"' || c == "'") {
      quote = c;
    } else if (c == ':') {
      return i + 1;
    }
  }
  return 0;
}

/// Whether [place] is [folder] or somewhere below it. [ignoresCase] is asked
/// only when they differ in nothing but case.
Future<bool> isWithin(
  List<String> place,
  List<String> folder,
  Future<bool> Function() ignoresCase,
) async {
  if (place.length < folder.length) return false;
  var sameCase = true;
  for (var i = 0; i < folder.length; i++) {
    if (place[i] == folder[i]) continue;
    // The names of remotes are always told apart by case.
    if (i == 0 || _folded(place[i]) != _folded(folder[i])) return false;
    sameCase = false;
  }
  return sameCase || await ignoresCase();
}

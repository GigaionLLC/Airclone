/// Folders as text: how an address is written, read and cut into crumbs.
library;

import 'dart:math';

import '../../rclone/models/remote.dart';

/// [path] on [remote] the way it is typed: `work:Photos`, `C:/Users`.
String addressOf(Remote remote, String path) => !remote.isLocal
    ? '${remote.name}:$path'
    : remote.fs.endsWith('/')
    ? '${remote.fs}$path'
    : '${remote.fs}/$path';

/// A typed address: where it leads, or [problem] saying why it leads nowhere.
typedef TypedAddress = ({Remote? remote, String path, String? problem});

/// Reads what was typed into the address bar.
///
/// Names are taken letter by letter, spaces at either end included, because a
/// remote may hold both `Photos` and `Photos `. Only empty names (`a//b`) are
/// skipped, which no folder has. A backslash separates folders on a Windows
/// disk; anywhere else it may be part of a name and stays.
///
/// In order: a folder on this computer, `remote:path`, and otherwise a path
/// inside [current] counted from its top level.
///
/// With [onlyAdded] the disk itself is no place, only folders that the user has
/// added (`foldersNeedGrantProvider`). A path from the top of the disk is then
/// not one inside [current].
TypedAddress readAddress(
  String typed, {
  required Remote? current,
  required Iterable<Remote> places,
  bool onlyAdded = false,
}) {
  TypedAddress bad(String why) => (remote: null, path: '', problem: why);
  TypedAddress at(Remote remote, String path) {
    final names = [
      for (final n in path.split('/'))
        if (n.isNotEmpty) n,
    ];
    return names.any((n) => n == '.' || n == '..')
        ? bad('Type the whole path, without "." or "..".')
        : (remote: remote, path: names.join('/'), problem: null);
  }

  if (typed.trim().isEmpty) return bad('Type a folder, like work:Photos.');

  // The place it is in now wins, then the deepest one that holds the path.
  final local = [
    for (final r in places)
      if (r.isLocal) r,
  ]..sort((a, b) => b.fs.length.compareTo(a.fs.length));
  for (final r in [if (current != null && current.isLocal) current, ...local]) {
    final rest = _under(r.fs, typed);
    // "/Photos" while in a cloud remote means that remote's folder.
    if (rest == null || (r.fs == '/' && !(current?.isLocal ?? true))) continue;
    return at(r, rest);
  }

  if (onlyAdded &&
      (current?.isLocal ?? true) &&
      (typed.startsWith('/') || typed == '~' || typed.startsWith('~/'))) {
    return bad(
      'Airclone opens only folders that you added. Add this one first.',
    );
  }

  final colon = typed.indexOf(':');
  final name = colon < 0 ? typed : typed.substring(0, colon);
  if (colon >= 0 || current == null) {
    for (final r in [?current, ...places]) {
      if (r.isLocal || r.name != name) continue;
      return at(r, colon < 0 ? '' : typed.substring(colon + 1));
    }
  }
  if (_drive.hasMatch(typed)) return bad('There is no disk "${typed[0]}:".');
  if (colon > 0) return bad('There is no remote called "$name".');
  if (current == null) return bad('Type a folder, like work:Photos.');
  return at(
    current,
    current.isLocal && _windows(current.fs)
        ? typed.replaceAll(r'\', '/')
        : typed,
  );
}

final _drive = RegExp(r'^[A-Za-z]:([/\\]|$)');
bool _windows(String fs) => _drive.hasMatch(fs) || fs.startsWith('//');

/// The part of [typed] below [fs], or null when it is not in there. Windows
/// does not tell capitals apart, so neither does this on a Windows disk.
String? _under(String fs, String typed) {
  final root = fs.endsWith('/') ? fs : '$fs/';
  final win = _windows(fs);
  final text = win ? typed.replaceAll(r'\', '/') : typed;
  final whole = text.endsWith('/') ? text : '$text/';
  final inside = win
      ? whole.toLowerCase().startsWith(root.toLowerCase())
      : whole.startsWith(root);
  if (!inside) return null;
  return text.length <= root.length ? '' : text.substring(root.length);
}

/// The path of segment [index]; anything below 0 is the top level of the remote.
String pathAtCrumb(List<String> segments, int index) =>
    segments.take(max(0, index + 1)).join('/');

/// How many leading crumbs must go for the rest to fit in [room]. The last one
/// always stays.
int hiddenCrumbs(List<double> widths, double room, {required double more}) {
  var total = widths.fold(0.0, (a, b) => a + b);
  if (total <= room) return 0;
  var hidden = 0;
  while (hidden < widths.length - 1 && total + more > room) {
    total -= widths[hidden++];
  }
  return hidden;
}

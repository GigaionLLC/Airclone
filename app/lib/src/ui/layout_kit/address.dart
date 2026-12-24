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

/// What was typed or pasted, as an address: `~` is the user's own folder [home],
/// and the quotes that Windows puts around a copied path are not part of it.
/// Anything else is left as it is, spaces included: a name may have them.
String cleanTyped(String typed, {Remote? home}) {
  if (typed.length > 2 &&
      typed.startsWith('"') &&
      typed.endsWith('"') &&
      _windowsPath.hasMatch(typed.substring(1))) {
    return typed.substring(1, typed.length - 1);
  }
  if (home != null &&
      (typed == '~' || typed.startsWith('~/') || typed.startsWith(r'~\'))) {
    return addressOf(home, typed.length < 2 ? '' : typed.substring(2));
  }
  return typed;
}

final _windowsPath = RegExp(r'^([A-Za-z]:|\\\\)');

/// Reads what was typed into the address bar.
///
/// Names are taken letter by letter, spaces at either end included, because a
/// remote may hold both `Photos` and `Photos `. Only empty names (`a//b`) are
/// skipped, which no folder has. A backslash separates folders on a Windows
/// disk; anywhere else it may be part of a name and stays.
///
/// In order: a folder on this computer, `remote:path`, and otherwise a path
/// inside [current] counted from its top level.
TypedAddress readAddress(
  String typed, {
  required Remote? current,
  required Iterable<Remote> places,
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

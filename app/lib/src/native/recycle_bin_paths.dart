/// From an entry as the engine lists it to the one path on the disk that it
/// stands for, and which paths are never deleted.
library;

import '../state/recycle_bin.dart';

/// The names in a folder, as they are on the disk.
typedef NamesIn = Iterable<String> Function(String folder);

/// The absolute path of [path] below the disk or folder [fs]. Windows paths come
/// back in the form that has no limit on length and takes every name.
///
/// The engine shows some names otherwise than they are on the disk: Windows
/// cannot have a `?` in one, so it stores a look-alike and shows the `?`. Such a
/// name is looked up with [namesIn], and refused when not exactly one fits.
String exactPath(
  String fs,
  String path, {
  required bool windows,
  required NamesIn namesIn,
}) {
  const unclear = BinFailed('This item has no usable name.');
  final parts = path.split('/');
  if (parts.any(const {'', '.', '..'}.contains) || path.contains('\x00')) {
    throw unclear;
  }
  final sep = windows ? r'\' : '/';
  var at = binRoot(fs, windows: windows);
  if (at == null) throw unclear;
  for (final part in parts) {
    // Bytes that are no text, as the engine writes them: "a" and the byte FE are
    // "a\u201BFE". No name in here stands for that file, and another file can be
    // called "aFE".
    if (_noText.hasMatch(part)) {
      throw const BinRefused('Its name has signs in it that are no text.');
    }
    var name = part;
    if (_mayDiffer(part, windows: windows)) {
      final fold = _fold(part);
      final Iterable<String> all;
      try {
        all = namesIn(at!);
      } catch (_) {
        throw const BinFailed('Its folder cannot be read.');
      }
      final fits = _alikeIn(all)[fold] ?? const [];
      if (fits.length != 1) {
        throw BinFailed(
          fits.isEmpty
              ? 'It is not there any more.'
              : 'Several items here have a name that looks like this one.',
        );
      }
      name = fits.single;
    }
    at = at!.endsWith(sep) ? '$at$name' : '$at$sep$name';
  }
  return at!;
}

/// [fs] as an absolute path of the system, or null when it is not one.
String? binRoot(String fs, {required bool windows}) {
  if (fs.contains('\x00')) return null;
  if (!windows) {
    if (!fs.startsWith('/')) return null;
    final parts = fs.split('/').where((p) => p.isNotEmpty);
    return parts.any(const {'.', '..'}.contains) ? null : '/${parts.join('/')}';
  }
  var p = fs.replaceAll('/', r'\');
  if (p.startsWith(r'\\?\UNC\')) {
    p = '\\\\${p.substring(8)}';
  } else if (p.startsWith(r'\\?\')) {
    p = p.substring(4);
  }
  final share = p.startsWith(r'\\');
  if (!share && !RegExp(r'^[A-Za-z]:\\').hasMatch(p)) return null;
  final parts = p.split(r'\').where((s) => s.isNotEmpty).toList();
  if (parts.any(const {'.', '..', '?'}.contains)) return null;
  if (share && parts.length < 2) return null;
  final joined = parts.join(r'\');
  if (share) return '\\\\?\\UNC\\$joined';
  return parts.length == 1 ? '\\\\?\\$joined\\' : '\\\\?\\$joined';
}

final _windowsOdd = RegExp(
  '[\x00-\x1f"*:<>?|\\\\\x7f\u201B\u2400-\u2421\uFF01-\uFF5E\uFFFD]|[ .]\$',
);
final _otherOdd = RegExp(
  '[\x00-\x1f\x7f\u201B\u2400-\u2421\uFF01-\uFF5E\uFFFD]',
);

final _noText = RegExp('\u201B[0-9A-F]{2}');

/// Whether the engine may show [name] otherwise than it is on the disk.
bool _mayDiffer(String name, {required bool windows}) =>
    (windows ? _windowsOdd : _otherOdd).hasMatch(name);

/// [name] with every look-alike as the sign it stands for. Coarser than what the
/// engine does, so two names it tells apart can be the same here, but never the
/// other way round.
String _fold(String name) => String.fromCharCodes([
  for (final c in name.codeUnits)
    if (c == 0x201B)
      ...const <int>[]
    else if (c >= 0x2400 && c <= 0x2420)
      c - 0x2400
    else if (c == 0x2421)
      0x7f
    else if (c >= 0xFF01 && c <= 0xFF5E)
      c - 0xFEE0
    else
      c,
]);

/// Names by their [_fold]. For a caller that asks about many files of a folder,
/// and gives the same list each time, it is gone through once.
Map<String, List<String>> _alikeIn(Iterable<String> names) =>
    _alike[names] ??= () {
      final alike = <String, List<String>>{};
      for (final n in names) {
        (alike[_fold(n)] ??= []).add(n);
      }
      return alike;
    }();
final _alike = Expando<Map<String, List<String>>>();

/// Folders that nobody deletes on purpose, by the environment of the system.
List<String> protectedFolders(
  Map<String, String> environment, {
  required bool windows,
}) => windows
    ? [
        for (final key in const [
          ...['SystemRoot', 'ProgramFiles', 'ProgramFiles(x86)'],
          ...['ProgramW6432', 'ProgramData', 'USERPROFILE', 'PUBLIC'],
          ...['APPDATA', 'LOCALAPPDATA'],
        ])
          if (environment[key] case final String at when at.isNotEmpty) at,
      ]
    : [
        if (environment['HOME'] case final String at when at.startsWith('/'))
          at,
        ...['/bin', '/boot', '/dev', '/etc', '/lib', '/lib64', '/opt', '/proc'],
        ...['/root', '/run', '/sbin', '/sys', '/usr', '/var', '/home', '/mnt'],
        ...['/media', '/srv', '/tmp'],
        ...['/Applications', '/Library', '/System', '/Users', '/Volumes'],
        ...['/private/etc', '/private/tmp', '/private/var', '/cores'],
      ];

/// Whether [path] is one of [folders], has one of them in it, or is the top of a
/// disk.
bool isProtected(
  String path,
  Iterable<String> folders, {
  required bool windows,
}) {
  List<String> partsOf(String p) => [
    for (final s in _plain(p, windows).split(windows ? r'\' : '/'))
      if (s.isNotEmpty) windows ? s.toLowerCase() : s,
  ];
  final own = partsOf(path);
  if (own.length < (windows ? 2 : 1)) return true;
  for (final folder in folders) {
    final other = partsOf(folder);
    if (other.length < own.length) continue;
    var within = true;
    for (var i = 0; i < own.length && within; i++) {
      within = own[i] == other[i];
    }
    if (within) return true;
  }
  return false;
}

/// Whether [path] is a bin or is in one already.
bool isInBin(String path, {required bool windows}) {
  final parts = _plain(path, windows).split(windows ? r'\' : '/');
  if (windows) return parts.any((p) => p.toLowerCase() == r'$recycle.bin');
  for (var i = 0; i < parts.length; i++) {
    final p = parts[i];
    if (p == '.Trash' || p == '.Trashes' || p.startsWith('.Trash-')) {
      return true;
    }
    if (p == 'Trash' && i > 1 && parts[i - 1] == 'share') return true;
  }
  return false;
}

String _plain(String path, bool windows) {
  if (!windows) return path;
  final p = path.replaceAll('/', r'\');
  if (p.startsWith(r'\\?\UNC\')) return p.substring(8);
  return p.startsWith(r'\\?\') ? p.substring(4) : p;
}

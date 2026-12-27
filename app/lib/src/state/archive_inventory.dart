import 'display_name.dart';
import 'name_conflict.dart';

/// Checks the sized listing before rclone opens a destination. The declared
/// byte total is also enforced by the extractor, even when free space is unknown.
class ArchiveInventory {
  ArchiveInventory({this.freeBytes, this.appends = false});

  final int? freeBytes;

  /// A tar can name a file twice: `tar -r` puts the newer one at the end, and
  /// the engine writes them in order, so the last one stays.
  final bool appends;

  static final _tar = RegExp(
    r'\.(tar(\.\w+)?|tgz|tbz2?|txz|tzst)$',
    caseSensitive: false,
  );

  static bool isTar(String name) => _tar.hasMatch(name);
  final paths = <String>{};
  int bytes = 0;
  String? problem;

  /// A line could not be read, so the list says nothing more. No reason to
  /// refuse: that is only for what was seen.
  bool unreadable = false;

  /// Whether reading on can change anything.
  bool get over => problem != null || unreadable;

  static final _line = RegExp(r'^ *([0-9]+) (.+)$');
  static final _drive = RegExp(r'^[A-Za-z]:(/|$)');
  static const _largestExactSize = 0x1FFFFFFFFFFFFF;
  static const _noRoom =
      'There is not enough free space. Nothing was extracted.';

  void read(String line) {
    if (over) return;
    final item = _line.firstMatch(line);
    if (item == null) {
      unreadable = true;
      return;
    }
    final size = int.tryParse(item[1]!);
    if (size == null || size > _largestExactSize - bytes) {
      problem = _noRoom;
      return;
    }
    // `tar -C folder .` names everything "./..."; rclone drops that itself.
    var path = item[2]!.replaceAll(r'\', '/');
    while (path.startsWith('./')) {
      path = path.substring(2);
    }
    if (path.isEmpty && item[2]!.startsWith('.')) return;
    final directory = path.endsWith('/');
    final name = directory ? path.substring(0, path.length - 1) : path;
    if (name.isEmpty ||
        _drive.hasMatch(name) ||
        name.contains('\u0000') ||
        name
            .split('/')
            .any((part) => part.isEmpty || part == '.' || part == '..')) {
      problem =
          'Could not unpack "${displayName(item[2]!)}". '
          'The name would not stay inside the folder. Nothing was extracted.';
      return;
    }
    if (paths.contains(directory ? name : '$name/') ||
        !paths.add(path) && !directory && !appends) {
      problem =
          'The archive uses "${displayName(name)}" more than once. '
          'Nothing was extracted.';
      return;
    }
    bytes += size;
    if (freeBytes case final free? when bytes > free) {
      problem = _noRoom;
    }
  }

  String? checkNames({
    Iterable<String> existing = const [],
    bool ignoreCase = false,
  }) {
    if (problem != null) return problem;
    for (final path in paths) {
      for (
        var slash = path.indexOf('/');
        slash >= 0;
        slash = path.indexOf('/', slash + 1)
      ) {
        final parent = path.substring(0, slash);
        if (paths.contains(parent)) {
          return 'The archive uses "${displayName(parent)}" as a file and a folder. '
              'Nothing was extracted.';
        }
      }
    }
    // Two spellings of an accent are refused only within the archive: against
    // a file that is there already they are that file, and it is replaced.
    if (canonicalPathCollision(paths, ignoreCase: ignoreCase) ||
        ignoreCase && _onlyCaseDiffers(existing)) {
      return 'Two names would land in the same place. Nothing was extracted.';
    }
    return null;
  }

  /// Whether something in the archive is named as something in [existing] is,
  /// but for its case.
  bool _onlyCaseDiffers(Iterable<String> existing) {
    Iterable<String> andFolders(String path) sync* {
      var end = path.endsWith('/') ? path.length - 1 : path.length;
      for (; end > 0; end = path.lastIndexOf('/', end - 1)) {
        yield path.substring(0, end);
      }
    }

    final there = <String, Set<String>>{};
    for (final path in existing.expand(andFolders)) {
      (there[path.toLowerCase()] ??= {}).add(path);
    }
    return paths
        .expand(andFolders)
        .any((path) => there[path.toLowerCase()]?.contains(path) == false);
  }
}

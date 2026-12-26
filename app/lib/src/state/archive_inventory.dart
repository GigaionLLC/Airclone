import 'display_name.dart';
import 'name_conflict.dart';

/// Checks the sized listing before rclone opens a destination. The declared
/// byte total is also enforced by the extractor, even when free space is unknown.
class ArchiveInventory {
  ArchiveInventory({this.freeBytes});

  final int? freeBytes;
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

  void read(String line) {
    if (over) return;
    final item = _line.firstMatch(line);
    final size = item == null ? null : int.tryParse(item[1]!);
    if (item == null || size == null || size > _largestExactSize - bytes) {
      unreadable = true;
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
        !paths.add(path) && !directory) {
      problem =
          'The archive uses "${displayName(name)}" more than once. '
          'Nothing was extracted.';
      return;
    }
    bytes += size;
    if (freeBytes case final free? when bytes > free) {
      problem = 'There is not enough free space. Nothing was extracted.';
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
    if (canonicalPathCollision([
      ...paths,
      ...existing,
    ], ignoreCase: ignoreCase)) {
      return 'Two names would land in the same place. Nothing was extracted.';
    }
    return null;
  }
}

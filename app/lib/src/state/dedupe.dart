import 'package:flutter/foundation.dart';

/// One file considered for de-duplication. Built from an `operations/list`
/// (lsjson) item that was requested with `showHash:true`.
@immutable
class DupFile {
  const DupFile({
    required this.path,
    required this.name,
    required this.size,
    required this.signature,
  });

  /// Path relative to the scanned root (rclone's `remote` param), unique per
  /// object — so `operations/deletefile` can target exactly this copy.
  final String path;
  final String name;
  final int size;

  /// Content signature: size + every available hash. `null` when the backend
  /// exposed no hash for this file (then it is NOT a de-dupe candidate — we
  /// never guess identity from size alone).
  final String? signature;

  /// Parses an lsjson item. Returns null for directories or files with no hash.
  static DupFile? fromJson(Map<String, dynamic> json) {
    if ((json['IsDir'] ?? false) as bool) return null;
    final hashes = json['Hashes'];
    if (hashes is! Map || hashes.isEmpty) return null;
    // Keep only non-empty hash values; sort by type for a stable signature.
    final entries = <String>[];
    for (final e in hashes.entries) {
      final v = e.value;
      if (v is String && v.isNotEmpty) entries.add('${e.key}:$v');
    }
    if (entries.isEmpty) return null;
    entries.sort();
    final size = (json['Size'] is num) ? (json['Size'] as num).toInt() : -1;
    return DupFile(
      path: (json['Path'] ?? '') as String,
      name: (json['Name'] ?? '') as String,
      size: size,
      signature: '$size|${entries.join('|')}',
    );
  }
}

/// The paths that more than one file of an `operations/list` answer has. Google
/// Drive allows that; such a file cannot be deleted on purpose, because deleting
/// its path may remove the other one, whatever is in it.
Set<String> sharedPaths(Iterable<Map<String, dynamic>> items) {
  final seen = <String>{};
  return {
    for (final m in items)
      if (m['IsDir'] != true && !seen.add((m['Path'] ?? '') as String))
        (m['Path'] ?? '') as String,
  };
}

/// The paths that lead to a file which the answer has under another path too: a
/// Google Drive shortcut, or what is in a folder behind one. The engine shows
/// them with the size and the hashes of the real file, but there is no second
/// copy, and deleting one of the two can delete the only file.
Set<String> linkedPaths(Iterable<Map<String, dynamic>> items) {
  final seen = <String>{};
  final out = <String>{};
  for (final m in items) {
    if (m['IsDir'] == true) continue;
    final id = m['ID'];
    if (id is! String || id.isEmpty) continue;
    // The ID of a shortcut is that of the file, a tab, and its own.
    if (id.contains('\t') || !seen.add(id)) {
      out.add((m['Path'] ?? '') as String);
    }
  }
  return out;
}

/// [fs] for looking for copies. An SFTP server shows a link as what it leads to,
/// with nothing that tells the two apart, so links are not listed at all.
String dedupeScanFs({required String fs, required String type}) {
  final colon = fs.indexOf(':');
  if (type != 'sftp' || colon <= 0 || fs.contains('skip_links')) return fs;
  return '${fs.substring(0, colon)},skip_links=true${fs.substring(colon)}';
}

/// A set of two-or-more files with identical content (same signature).
@immutable
class DupGroup {
  const DupGroup({required this.files});

  /// Distinct-path copies sharing one content signature. Always length >= 2.
  final List<DupFile> files;

  int get size => files.first.size;

  /// Bytes reclaimable if all but one copy are deleted.
  int get reclaimable => size * (files.length - 1);
}

/// Groups [files] into duplicate sets: same [DupFile.signature] across two or
/// more DISTINCT paths. Files with a null signature are ignored. Groups are
/// returned largest-reclaimable-first; within a group, files are path-sorted.
List<DupGroup> findDuplicateGroups(Iterable<DupFile> files) {
  final bySig = <String, List<DupFile>>{};
  for (final f in files) {
    final sig = f.signature;
    if (sig == null) continue;
    bySig.putIfAbsent(sig, () => <DupFile>[]).add(f);
  }
  final groups = <DupGroup>[];
  for (final list in bySig.values) {
    // Collapse accidental duplicate paths (defensive); need >= 2 real copies.
    final seen = <String>{};
    final distinct = <DupFile>[];
    for (final f in list) {
      if (seen.add(f.path)) distinct.add(f);
    }
    if (distinct.length < 2) continue;
    distinct.sort(
      (a, b) => a.path.toLowerCase().compareTo(b.path.toLowerCase()),
    );
    groups.add(DupGroup(files: distinct));
  }
  groups.sort((a, b) => b.reclaimable.compareTo(a.reclaimable));
  return groups;
}

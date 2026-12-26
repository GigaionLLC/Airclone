import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../rclone/models/remote.dart';
import 'disk_links.dart';
import 'engine_controller.dart';
import 'host_platform.dart';
import 'remotes_provider.dart';

typedef UndoPlace = ({Remote remote, String path});

class UndoItem {
  const UndoItem(this.old, this.arrived, this.record);

  final UndoPlace old;
  final UndoPlace arrived;
  final UndoSnapshot record;

  String get name => arrived.path.split('/').last;
  bool get changesCase =>
      old.remote == arrived.remote &&
      old.path != arrived.path &&
      old.path.toLowerCase() == arrived.path.toLowerCase();
}

class UndoAction {
  UndoAction({required this.rename, required Iterable<UndoItem> items})
    : items = List.unmodifiable(items);

  final bool rename;
  final List<UndoItem> items;

  String get label => rename
      ? 'Undo rename of "${items.single.name}"'
      : 'Undo move of ${items.length} ${items.length == 1 ? 'item' : 'items'}';
}

/// This revision also expires work which was still settling when a remote or
/// engine went away. A late reply must never be used against the new location.
class UndoHistory extends Notifier<List<UndoAction>> {
  int _generation = 0;
  int get generation => _generation;

  @override
  List<UndoAction> build() {
    ref.listen(engineControllerProvider.select((e) => e.client), (old, next) {
      if (!identical(old, next)) _clear();
    });
    Set<Remote>? known;
    ref.listen(remotesProvider, (_, next) {
      if (next is! AsyncData<List<Remote>>) return;
      final current = next.value.toSet();
      if (known?.difference(current).isNotEmpty ?? false) _clear();
      known = current;
    }, fireImmediately: true);
    return const [];
  }

  void _clear() {
    _generation++;
    state = const [];
  }

  void remember(UndoAction action, int generation) {
    if (_generation != generation || action.items.isEmpty) return;
    state = [action, ...state.take(19)];
  }

  UndoAction? take() {
    final next = state.firstOrNull;
    if (next != null) state = state.sublist(1);
    return next;
  }
}

final undoHistoryProvider = NotifierProvider<UndoHistory, List<UndoAction>>(
  UndoHistory.new,
);

final undoRunningProvider = StateProvider<bool>((ref) => false);

/// Names, kinds and metadata for the whole item. Keys below the root are paths
/// relative to that root; a folder whose contents changed is a different item.
class UndoSnapshot {
  UndoSnapshot(this.entries, {this.link = false});

  final Map<String, RcloneFile> entries;
  final bool link;
  bool get isDir => entries['']!.isDir;

  bool matches(UndoSnapshot other, {bool traveled = false}) {
    if (link != other.link || entries.length != other.entries.length)
      return false;
    for (final MapEntry(:key, :value) in entries.entries) {
      final after = other.entries[key];
      if (after == null ||
          value.isDir != after.isDir ||
          !value.isDir && value.size != after.size) {
        return false;
      }
      if (!traveled &&
          (value.modTime != after.modTime ||
              value.id != after.id ||
              !mapEquals(value.hashes, after.hashes))) {
        return false;
      }
      if (traveled) {
        for (final MapEntry(:key, :value) in value.hashes.entries) {
          if (after.hashes.containsKey(key) && after.hashes[key] != value) {
            return false;
          }
        }
      }
    }
    return true;
  }
}

/// Reads only metadata and uses a real parent listing for name conflicts.
/// Missing, unreadable and ambiguous are separate states.
class FileUndoChecks {
  FileUndoChecks(this.client);

  final RcloneClient client;
  RcOperations get _ops => RcApi(client).operations;
  late final DiskLinks _links = DiskLinks(client);

  Future<List<RcloneFile>> _parent(UndoPlace place) async {
    final slash = place.path.lastIndexOf('/');
    final folder = slash < 0 ? '' : place.path.substring(0, slash);
    final remote = place.remote;
    final reply = await _ops.listOrNull(
      remote.isDisk ? remote.unlinkedFs : remote.fs,
      folder,
      opt: Remote.listOpt,
    );
    if (reply == null ||
        folder.isNotEmpty &&
            (await _ops.stat(remote.listFs, folder))?.isDir != true) {
      throw const _UndoUnclear('The folder could not be checked.');
    }
    return reply;
  }

  Future<UndoSnapshot?> snapshot(UndoPlace place) async {
    final name = place.path.split('/').last;
    final remote = place.remote;
    final named = (await _parent(place)).where((e) => e.name == name);
    if (named.length > 1) throw const _UndoUnclear('The name is shared.');
    final location = (fs: remote.fs, path: place.path);
    final link = await _links.isAt(location);
    final root = link ? await _links.stat(location) : named.firstOrNull;
    if (root == null) {
      if (link) throw const _UndoUnclear('The link could not be checked.');
      return null;
    }
    final contents = <String, RcloneFile>{'': root};
    if (root.isDir && !link) {
      final fs = remote.isDisk && !HostPlatform.isWeb
          ? remote.unlinkedFs.replaceFirst(
              'copy_links=false',
              'copy_links=false,links=true',
            )
          : remote.isDisk
          ? remote.unlinkedFs
          : remote.fs;
      final children = await _ops.listOrNull(
        fs,
        place.path,
        opt: {...Remote.listOpt, 'recurse': true},
      );
      if (children == null || children.length > 50000) {
        throw const _UndoUnclear('The contents could not be checked.');
      }
      final prefix = '${place.path}/';
      for (final child in children) {
        final path = child.path.startsWith(prefix)
            ? child.path.substring(prefix.length)
            : child.path;
        if (path.isEmpty || contents.containsKey(path)) {
          throw const _UndoUnclear('The contents could not be told apart.');
        }
        contents[path] = child;
      }
    }
    if (contents.values.any(
      (e) =>
          !e.isDir &&
          (e.size < 0 || e.modTime == null && e.id == null && e.hashes.isEmpty),
    )) {
      throw const _UndoUnclear('The item could not be identified.');
    }
    return UndoSnapshot(contents, link: link);
  }

  Future<bool> free(UndoPlace place, {UndoPlace? caseOf}) async {
    final name = place.path.split('/').last;
    final caseName = caseOf == null ? null : caseOf.path.split('/').last;
    final entries = await _parent(place);
    if (entries.any(
      (e) => e.name != caseName && e.name.toLowerCase() == name.toLowerCase(),
    )) {
      return false;
    }
    if (HostPlatform.isWeb) {
      final checked = await client.rpc('operations/stat', {
        'fs': place.remote.fs,
        'remote': place.path,
        'aircloneUndoLink': true,
      });
      return checked['AircloneUndoLink'] == false;
    }
    return !await _links.hasName((fs: place.remote.fs, path: place.path));
  }

  /// A failed or partial operation may have moved a folder's contents. Only
  /// remember a whole arrival with its old name gone and no previous target.
  Future<UndoItem?> arrival(
    UndoPlace old,
    UndoPlace target,
    UndoSnapshot? before, {
    required bool rename,
  }) async {
    if (before == null) return null;
    try {
      final now = await snapshot(target);
      if (now == null ||
          !before.matches(now, traveled: !rename || before.isDir) ||
          await snapshot(old) != null) {
        return null;
      }
      return UndoItem(old, target, now);
    } catch (_) {
      return null;
    }
  }

  Future<String?> canRestore(UndoItem item) async {
    try {
      final at = await snapshot(item.arrived);
      if (at == null) return 'It is missing from its new place.';
      if (!item.record.matches(at)) return 'It has changed in its new place.';
      try {
        if (!await free(
          item.old,
          caseOf: item.changesCase ? item.arrived : null,
        )) {
          return 'The old name is taken.';
        }
      } catch (_) {
        return 'The old folder is missing or could not be checked.';
      }
      return null;
    } catch (_) {
      return 'The item could not be checked in its new place.';
    }
  }

  Future<String?> result(UndoItem item, {required bool rename}) async {
    String whereNew;
    try {
      final now = await snapshot(item.arrived);
      whereNew = now == null
          ? 'The new place is empty.'
          : item.record.matches(now)
          ? 'The item is still in its new place.'
          : 'Something different is in the new place.';
    } catch (_) {
      whereNew = 'The new place could not be checked.';
    }
    try {
      final old = await snapshot(item.old);
      if (old == null) return 'Nothing arrived in the old place. $whereNew';
      if (!item.record.matches(old, traveled: !rename || item.record.isDir)) {
        return 'The old place holds something different. $whereNew';
      }
      if (whereNew != 'The new place is empty.') {
        return 'The item reached its old place. $whereNew';
      }
      return null;
    } catch (_) {
      return 'The old place could not be checked. $whereNew';
    }
  }
}

class _UndoUnclear implements Exception {
  const _UndoUnclear(this.message);

  final String message;

  @override
  String toString() => message;
}

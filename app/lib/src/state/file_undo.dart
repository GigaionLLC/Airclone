import 'package:airclone_rc/airclone_rc.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../rclone/models/remote.dart';
import 'disk_links.dart';
import 'display_name.dart';
import 'engine_controller.dart';
import 'host_platform.dart';
import 'remotes_provider.dart';

typedef UndoPlace = ({Remote remote, String path});

class UndoItem {
  const UndoItem(this.old, this.arrived, this.record);

  final UndoPlace old;
  final UndoPlace arrived;
  final UndoRecord record;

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
      ? 'Undo rename of "${displayName(items.single.name)}"'
      : 'Undo move of ${items.length} ${items.length == 1 ? 'item' : 'items'}';
}

/// This revision also expires work which was still settling when a remote or
/// engine went away. A late reply must never be used against the new location.
class UndoHistory extends Notifier<List<UndoAction>> {
  int _generation = 0;
  int get generation => _generation;
  bool _watchesRemotes = false;

  @override
  List<UndoAction> build() {
    ref.listen(engineControllerProvider.select((e) => e.client), (old, next) {
      if (!identical(old, next)) _clear();
    });
    _watchesRemotes = false;
    return const [];
  }

  /// Only once there is something to forget: the history does not ask the
  /// engine for the list of remotes by itself.
  void _watchRemotes() {
    if (_watchesRemotes) return;
    _watchesRemotes = true;
    Set<Remote>? known;
    ref.listen(remotesProvider, (_, next) {
      if (next is! AsyncData<List<Remote>>) return;
      final current = next.value.toSet();
      if (known?.difference(current).isNotEmpty ?? false) _clear();
      known = current;
    }, fireImmediately: true);
  }

  void _clear() {
    _generation++;
    state = const [];
  }

  void remember(UndoAction action, int generation) {
    if (_generation != generation || action.items.isEmpty) return;
    _watchRemotes();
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

/// What is known of an item where it arrived: enough to say at the moment of
/// undoing that it is still that one. Of a folder only that it is a folder; what
/// is in it may have changed and moves back as it is then.
class UndoRecord {
  const UndoRecord(this.file, {this.link = false});

  final RcloneFile file;
  final bool link;
  bool get isDir => file.isDir;

  bool matches(UndoRecord other, {bool traveled = false}) {
    if (link != other.link || isDir != other.isDir) return false;
    if (isDir) return true;
    if (file.size != other.file.size) return false;
    // Between two remotes the time and the id may differ.
    if (traveled) {
      return file.hashes.entries.every(
        (e) =>
            !other.file.hashes.containsKey(e.key) ||
            other.file.hashes[e.key] == e.value,
      );
    }
    return file.modTime == other.file.modTime &&
        file.id == other.file.id &&
        mapEquals(file.hashes, other.file.hashes);
  }
}

/// Reads only metadata. Recording costs one look at what arrived; the careful
/// checks are made when something is undone, and the listing of a folder is
/// asked for once however many of its items are put back.
class FileUndoChecks {
  FileUndoChecks(this.client, {DiskLinks? links}) : _given = links;

  final RcloneClient client;
  final DiskLinks? _given;
  RcOperations get _ops => RcApi(client).operations;
  late final DiskLinks _links = _given ?? DiskLinks(client);
  final _listings = <(Remote, String), List<RcloneFile>>{};

  Future<bool> isLink(UndoPlace place) =>
      _links.isAt((fs: place.remote.fs, path: place.path));

  Future<List<RcloneFile>> _parent(UndoPlace place) async {
    final slash = place.path.lastIndexOf('/');
    final folder = slash < 0 ? '' : place.path.substring(0, slash);
    final remote = place.remote;
    final known = _listings[(remote, folder)];
    if (known != null) return known;
    final reply = await _ops.listOrNull(
      remote.isDisk ? remote.unlinkedFs : remote.fs,
      folder,
      opt: Remote.namesOpt,
    );
    if (reply == null ||
        folder.isNotEmpty &&
            (await _ops.stat(remote.listFs, folder))?.isDir != true) {
      throw const _UndoUnclear('The folder could not be checked.');
    }
    return _listings[(remote, folder)] = reply;
  }

  /// What is at [place] now, or null when there is nothing. A link is looked at
  /// itself, not what it leads to.
  Future<UndoRecord?> current(UndoPlace place) async {
    final remote = place.remote;
    final location = (fs: remote.fs, path: place.path);
    if (await _links.isAt(location)) {
      final link = await _links.stat(location);
      if (link == null) {
        throw const _UndoUnclear('The link could not be checked.');
      }
      return UndoRecord(link, link: true);
    }
    final file = await _ops.stat(
      remote.isDisk ? remote.unlinkedFs : remote.fs,
      place.path,
    );
    return file == null ? null : UndoRecord(file);
  }

  Future<bool> free(UndoPlace place, {UndoPlace? caseOf}) async {
    final name = place.path.split('/').last;
    final caseName = caseOf?.path.split('/').last;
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

  /// One look at what arrived after a move or rename that succeeded and can have
  /// replaced nothing. [size] and [link] are what was known of it before.
  Future<UndoItem?> arrival(
    UndoPlace old,
    UndoPlace target, {
    required bool isDir,
    int? size,
    bool link = false,
  }) async {
    try {
      final now = await current(target);
      if (now == null || now.link != link) return null;
      if (!link) {
        if (now.isDir != isDir) return null;
        final file = now.file;
        if (!isDir &&
            (file.size < 0 ||
                size != null && size >= 0 && file.size != size ||
                file.modTime == null &&
                    file.id == null &&
                    file.hashes.isEmpty)) {
          return null;
        }
      }
      return UndoItem(old, target, now);
    } catch (_) {
      return null;
    }
  }

  Future<String?> canRestore(UndoItem item) async {
    try {
      final at = await current(item.arrived);
      if (at == null) return 'It is missing from its new place.';
      if (!item.record.matches(at)) return 'It has changed in its new place.';
      final name = item.arrived.path.split('/').last;
      final named = (await _parent(item.arrived)).where((e) => e.name == name);
      if (named.length > 1) return 'Several items there share the name.';
      try {
        if (!await free(
              item.old,
              caseOf: item.changesCase ? item.arrived : null,
            ) ||
            // A folder that has come since would be merged into, and the
            // listing may be from before it did.
            at.isDir && !item.changesCase && await current(item.old) != null) {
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

  /// Where the item is after an undo that did not go through cleanly, or null
  /// when it reached its old place after all.
  Future<String?> result(UndoItem item, {required bool rename}) async {
    String whereNew;
    try {
      final now = await current(item.arrived);
      whereNew = now == null || item.changesCase
          ? 'The new place is empty.'
          : item.record.matches(now)
          ? 'The item is still in its new place.'
          : 'Something different is in the new place.';
    } catch (_) {
      whereNew = 'The new place could not be checked.';
    }
    try {
      final old = await current(item.old);
      if (old == null) return 'Nothing arrived in the old place. $whereNew';
      if (!item.record.matches(old, traveled: !rename)) {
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

import 'dart:io';

import 'package:airclone_rc/airclone_rc.dart';

import '../rclone/rclone_engine.dart';

import 'disk_identity.dart';
import 'name_conflict.dart';
import 'same_place.dart';

/// Links on a disk of this computer, as what they are.
///
/// Since 1.76.1 the engine says of a link that there is nothing, unless it is
/// told to follow links or to show them. So it neither moves one nor sees that
/// one is in the way: a file that is sent there replaces it without a word.
///
/// Told to show links, it knows each by its name with a [_mark] behind it, and
/// moves and deletes the link itself, never what it leads to. A browser may not
/// set that option and sees no disk, so there everything here answers no.
class DiskLinks {
  DiskLinks(this._client, {SamePlace? places, this._isLink = isLinkAt})
    : _places = places ?? SamePlace(_client);

  final RcloneClient _client;
  final SamePlace _places;
  final LinkCheck _isLink;

  static const _mark = '.rclonelink';

  RcOperations get _ops => RcApi(_client).operations;

  Future<void> _requireSafeLinkEngine() async {
    final version = await RcApi(_client).core.version();
    if (version == null ||
        RcloneEngine.compareRcloneVersions(version, '1.76.1') < 0) {
      throw RcloneException(
        'core/version',
        'This link action needs rclone 1.76.1 or newer. Nothing was changed.',
      );
    }
  }

  /// The path of [place] on the disk when there is a link, wherever it leads.
  Future<String?> _linkAt(Place place) async {
    final path = (await _places.diskPath(place)).path;
    if (path == null || !await _isLink(path)) return null;
    await _requireSafeLinkEngine();
    return path;
  }

  /// Lists the link itself when rclone hides it from the normal listing.
  Future<RcloneFile?> stat(Place place) async {
    final disk = await _linkAt(place);
    if (disk == null) return null;
    final (:fs, :remote) = _shown(disk);
    return _ops.stat(fs, remote);
  }

  /// A hidden or broken link, including one whose name differs only by case.
  Future<bool> hasName(Place place) async {
    final path = (await _places.diskPath(place)).path;
    if (path == null) return false;
    final (:folder, :name) = splitPlace(path);
    await for (final entry in Directory(folder).list(followLinks: false)) {
      if (entry is Link &&
          splitPlace(entry.path).name.toLowerCase() == name.toLowerCase()) {
        await _requireSafeLinkEngine();
        return true;
      }
    }
    return false;
  }

  /// Whether there is a link at [place], also one that leads nowhere.
  Future<bool> isAt(Place place) async => await _linkAt(place) != null;

  /// Whether there is a link at [place] of which the engine says that there is
  /// nothing. An older one moves and deletes it like a file.
  Future<bool> isUnseenAt(Place place) async =>
      await isAt(place) && await _ops.stat(place.fs, place.path) == null;

  static ({String fs, String remote}) _shown(String path) {
    final (:folder, :name) = splitPlace(path);
    return (
      fs: ':local,links=true,copy_links=false:$folder',
      remote: '$name$_mark',
    );
  }

  /// What moves the link at [from] to [to] with `operations/movefile`, or null
  /// when [to] is not on a disk. It goes with [renameOnly].
  Future<Map<String, String>?> moving(Place from, Place to) async {
    final a = (await _places.diskPath(from)).path;
    final b = (await _places.diskPath(to)).path;
    if (a == null || b == null) return null;
    await _requireSafeLinkEngine();
    final (one, other) = (_shown(a), _shown(b));
    return {
      'srcFs': one.fs,
      'srcRemote': one.remote,
      'dstFs': other.fs,
      'dstRemote': other.remote,
    };
  }

  /// As nothing may be sent, it is a rename or nothing: the engine would make the
  /// link anew on another disk.
  static const renameOnly = {'MaxTransfer': 0};

  /// Whether [error] says that it would not have been a rename.
  static bool isOtherDisk(String error) =>
      error.contains('max transfer limit reached');

  /// Why the link at [from] cannot be renamed to [to], or null when it can.
  ///
  /// Where a disk takes `a` and `A` for one name, the engine changes the case
  /// through a name of its own, which it then does not take for that of a link.
  Future<String?> onlyCase(Place from, Place to) async {
    final a = (await _places.diskPath(from)).path;
    final b = (await _places.diskPath(to)).path;
    if (a == null || b == null || a.toLowerCase() != b.toLowerCase()) {
      return null;
    }
    try {
      final features = (await _ops.fsInfo(from.fs))['Features'];
      if (features is Map && features['CaseInsensitive'] == false) return null;
    } catch (_) {
      // Then it may be one.
    }
    return 'This is a link, and only the case of its name would change. Give it '
        'another name first. Nothing was changed.';
  }

  /// Renames the link at [from] on its disk. Throws when it is still there.
  Future<void> rename(Place from, Place to) async {
    const method = 'operations/movefile';
    if (await onlyCase(from, to) case final why?) {
      throw RcloneException(method, why);
    }
    final where = await moving(from, to);
    if (where == null) throw RcloneException(method, 'object not found');
    await _ops.moveFile(
      srcFs: where['srcFs']!,
      srcRemote: where['srcRemote']!,
      dstFs: where['dstFs']!,
      dstRemote: where['dstRemote']!,
      options: const RcOptions(config: {'IgnoreExisting': true, ...renameOnly}),
    );
    if (await isAt(from)) {
      throw RcloneException(
        method,
        'The link was not renamed. There may be something with the new name by '
        'now, which was not replaced.',
      );
    }
  }

  /// Deletes the link at [place], and nothing of what it leads to.
  Future<void> delete(Place place) async {
    final path = await _linkAt(place);
    if (path == null) return;
    final (:fs, :remote) = _shown(path);
    await _ops.deleteFile(fs, remote);
  }
}

import 'package:airclone_rc/airclone_rc.dart';

import 'disk_links.dart';
import 'name_conflict.dart';

/// Beginnings of the names that the app gives to what it needs for a moment.
const _oldMark = 'airclone-old-';
const unpackMark = 'airclone-extract-';

/// What to call a file or folder [name] (or a path to it) that a transfer has
/// set aside or not put in place yet, or null when it is not one of these.
String? leftoverLabel(String name) {
  final own = name.substring(name.lastIndexOf('/') + 1);
  final tag = RegExp(r'^[a-z0-9]{8,}$');
  final at = own.lastIndexOf(_oldMark);
  if (at >= 0 && tag.hasMatch(own.substring(at + _oldMark.length))) {
    if (at == 0) return 'Old files kept by Airclone';
    if (own[at - 1] == '.') return 'Old file kept by Airclone';
  }
  return own.startsWith(unpackMark) &&
          tag.hasMatch(own.substring(unpackMark.length))
      ? 'Unfinished extraction by Airclone'
      : null;
}

/// Goes with a move that renames within one Windows drive. Several renames from
/// folder to folder at once hold each other up there: with the old files set
/// aside, 1000 of them take 28 seconds eight at a time, and 2 one at a time.
Map<String, Object?> oneByOne(String srcFs, String dstFs) {
  final (from, to) = (placeOf(srcFs).first, placeOf(dstFs).first);
  return from == to && RegExp(r'^[A-Za-z]:$').hasMatch(from)
      ? const {'Transfers': 1, 'Checkers': 1}
      : const {};
}

/// Keeps the file at [path] on [fs] while another one takes its place, so that
/// it is not gone when the other one does not arrive.
///
/// It costs a rename and a delete where the engine would delete, and nothing is
/// copied. When the app or the engine is ended in between, the old file stays
/// under the name [aside].
class SetAside {
  SetAside(this._client, this.fs, this.path, String tag) : suffix = _mark(tag);

  /// For one that was set aside earlier, and is now at [aside].
  SetAside.at(this._client, this.fs, this.path, String aside)
    : suffix = aside.substring(path.length);

  final RcloneClient _client;
  final String fs;
  final String path;

  /// For the engine's `Suffix`, which sets a file aside right before it moves
  /// another one there.
  final String suffix;
  String get aside => '$path$suffix';

  static String _mark(String tag) => '.$_oldMark$tag';

  /// A folder next to the folder [path], for the engine's `BackupDir`.
  static String folderFor(String path, String tag) {
    final parent = path.contains('/')
        ? path.substring(0, path.lastIndexOf('/') + 1)
        : '';
    return '$parent$_oldMark$tag';
  }

  static String tagFor(int jobId) =>
      '${DateTime.now().millisecondsSinceEpoch.toRadixString(36)}$jobId';

  /// Whether a remote moves by itself. The engine deletes the old file there
  /// before it asks for the move; elsewhere the new one is written over it.
  static Future<bool> neededOn(RcloneClient client, String fs) async {
    try {
      final f = (await RcApi(client).operations.fsInfo(fs))['Features'];
      return !(f is Map && f['Move'] == false);
    } catch (_) {
      return true;
    }
  }

  RcOperations get _ops => RcApi(_client).operations;

  late final _links = DiskLinks(_client);
  Future<bool> _isUnseen(String at) => _links.isUnseenAt((fs: fs, path: at));

  /// Whether there is anything called [at], be it a link that the engine does
  /// not see.
  Future<bool> _isThere(String at) async =>
      await _ops.stat(fs, at) != null || await _isUnseen(at);

  Future<void> _rename(String from, String to) async => await _isUnseen(from)
      ? await _links.rename((fs: fs, path: from), (fs: fs, path: to))
      : await _ops.moveFile(
          srcFs: fs,
          srcRemote: from,
          dstFs: fs,
          dstRemote: to,
          options: const RcOptions(config: {'IgnoreExisting': true}),
        );

  /// Sets the file aside now, and says whether there was one. Throws when it is
  /// still in its place.
  Future<bool> take() async {
    if (!await _isThere(path)) return false;
    await _rename(path, aside);
    if (await _isThere(path)) {
      throw RcloneException(
        'operations/movefile',
        'The old file could not be set aside, so it was not replaced.',
      );
    }
    return true;
  }

  /// The new file is there: removes the old one. Returns what is wrong, or null.
  Future<String?> drop() async {
    try {
      if (await _isUnseen(aside)) {
        await _links.delete((fs: fs, path: aside));
      } else {
        await _ops.deleteFile(fs, aside);
      }
      return null;
    } catch (_) {
      // Mostly because there was no old one.
    }
    try {
      if (!await _isThere(aside)) return null;
    } catch (_) {
      // Said below.
    }
    return 'The new file is there, but the old one could not be deleted. It is '
        'now called "$_asideName".';
  }

  /// The new file may not be there: puts the old one back unless [arrived] says
  /// of what has its place now that it is the new one. With [discard], what is
  /// there is only a part and goes. A link there is the new one when [asLink]
  /// says that one was sent. Returns what is wrong, or null.
  Future<String?> putBack({
    Future<bool> Function(RcloneFile now)? arrived,
    bool asLink = false,
    bool discard = false,
  }) async {
    try {
      if (!await _isThere(aside)) return null;
      if (asLink && await _links.isAt((fs: fs, path: path))) {
        return await drop();
      }
      if (await _isUnseen(path)) return _leftBehind;
      final now = await _ops.stat(fs, path);
      if (now != null) {
        if (discard) {
          await _ops.deleteFile(fs, path);
        } else {
          return await (arrived?.call(now) ?? Future.value(false))
              ? await drop()
              : _leftBehind;
        }
      }
      await _rename(aside, path);
      if (!await _isThere(aside)) return null;
    } catch (_) {
      // Said below.
    }
    return _leftBehind;
  }

  String get _asideName => aside.substring(aside.lastIndexOf('/') + 1);
  String get _leftBehind =>
      'The file that was to be replaced is now called "$_asideName".';
}

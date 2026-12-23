import 'package:airclone_rc/airclone_rc.dart';

/// Keeps the file at [path] on [fs] while another one takes its place, so that
/// it is not gone when the other one does not arrive.
///
/// It costs a rename and a delete where the engine would delete, and nothing is
/// copied. When the app or the engine is ended in between, the old file stays
/// under the name [aside].
class SetAside {
  SetAside(this._client, this.fs, this.path, String tag) : suffix = _mark(tag);

  final RcloneClient _client;
  final String fs;
  final String path;

  /// For the engine's `Suffix`, which sets a file aside right before it moves
  /// another one there.
  final String suffix;
  String get aside => '$path$suffix';

  static String _mark(String tag) => '.airclone-old-$tag';

  /// A folder next to the folder [path], for the engine's `BackupDir`.
  static String folderFor(String path, String tag) {
    final parent = path.contains('/')
        ? path.substring(0, path.lastIndexOf('/') + 1)
        : '';
    return '${parent}airclone-old-$tag';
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

  Future<void> _rename(String from, String to) => _ops.moveFile(
    srcFs: fs,
    srcRemote: from,
    dstFs: fs,
    dstRemote: to,
    options: const RcOptions(config: {'IgnoreExisting': true}),
  );

  /// Sets the file aside now. Throws when it is still in its place.
  Future<void> take() async {
    if (await _ops.stat(fs, path) == null) return;
    await _rename(path, aside);
    if (await _ops.stat(fs, path) != null) {
      throw RcloneException(
        'operations/movefile',
        'The old file could not be set aside, so it was not replaced.',
      );
    }
  }

  /// The new file is there: removes the old one. Returns what is wrong, or null.
  Future<String?> drop() async {
    try {
      await _ops.deleteFile(fs, aside);
      return null;
    } catch (_) {
      // Mostly because there was no old one.
    }
    try {
      if (await _ops.stat(fs, aside) == null) return null;
    } catch (_) {
      // Said below.
    }
    return 'The new file is there, but the old one could not be deleted. It is '
        'now called "$_asideName".';
  }

  /// The new file may not be there: puts the old one back unless [arrived] says
  /// of what has its place now that it is the new one. With [discard], what is
  /// there is only a part and goes. Returns what is wrong, or null.
  Future<String?> putBack({
    Future<bool> Function(RcloneFile now)? arrived,
    bool discard = false,
  }) async {
    try {
      if (await _ops.stat(fs, aside) == null) return null;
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
      if (await _ops.stat(fs, aside) == null) return null;
    } catch (_) {
      // Said below.
    }
    return _leftBehind;
  }

  String get _asideName => aside.substring(aside.lastIndexOf('/') + 1);
  String get _leftBehind =>
      'The file that was to be replaced is now called "$_asideName".';
}

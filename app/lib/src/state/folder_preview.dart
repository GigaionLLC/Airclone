import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:airclone_rc/airclone_rc.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../rclone/models/remote.dart';
import '../ui/file_icon.dart';
import 'cache_crypto.dart';
import 'cloud_placeholder.dart';
import 'engine_controller.dart';
import 'thumbnail_prefs.dart';
import 'thumbnail_queue.dart';

/// The folder a cover is for.
@immutable
class FolderCoverRequest {
  const FolderCoverRequest({
    required this.remote,
    required this.path,
    this.modTime,
  });

  final Remote remote;

  /// The folder's path within [remote].
  final String path;

  /// The folder's own modification time, from its parent's listing.
  final DateTime? modTime;

  /// Identifies the folder, whatever its age.
  Object get place => (remote.fs, path);

  /// Cache key. Made only from what the parent's listing already says, so a
  /// cover can be looked up without asking the remote anything.
  String get key =>
      sha1.convert(utf8.encode('cover2|${remote.fs}|$path')).toString();

  /// On this machine, so listing it is cheap and always worth doing. Covers the
  /// synthetic disks and a `local` remote from the config.
  bool get onThisMachine => remote.isLocal || remote.type == 'local';

  String get _modKey => modTime?.toUtc().toIso8601String() ?? '';
}

/// What is known about one folder's cover.
@immutable
class FolderCover {
  const FolderCover({
    required this.png,
    required this.checkedAt,
    required this.modKey,
    required this.picked,
  });

  /// The picture, or null when the folder holds nothing to draw. That answer is
  /// kept too: most folders have no images, and each would otherwise be listed
  /// again every time it scrolls into view.
  final Uint8List? png;

  /// When the folder was last listed.
  final DateTime checkedAt;

  /// The folder's modification time at that point.
  final String modKey;

  /// Which images the picture was made from. Empty when one of them failed to
  /// download, so that the next check draws the cover again.
  final String picked;

  /// Bytes of a cache file once decrypted: one line of JSON, then the PNG.
  Uint8List _encode() => Uint8List.fromList([
    ...utf8.encode(
      jsonEncode({
        'checked': checkedAt.millisecondsSinceEpoch,
        'mod': modKey,
        'picked': picked,
      }),
    ),
    _newline,
    ...?png,
  ]);

  static FolderCover _decode(Uint8List data) {
    final split = data.indexOf(_newline);
    final head = jsonDecode(utf8.decode(data.sublist(0, split))) as Map;
    final png = data.sublist(split + 1);
    return FolderCover(
      png: png.isEmpty ? null : png,
      checkedAt: DateTime.fromMillisecondsSinceEpoch(head['checked'] as int),
      modKey: head['mod'] as String,
      picked: head['picked'] as String,
    );
  }

  static const _newline = 0x0A;
}

/// Builds a Windows-style folder thumbnail by compositing a few of the
/// folder's images into a 2x2 grid on a subtle card background.
///
/// Covers are kept in RAM and, sealed by [CacheCrypto], on disk. [cached] never
/// uses the network. [refresh] lists the folder, and downloads images only when
/// the first ones are not the ones the cover was made from.
///
/// **When a cover is checked again** ([isStale]): the folder's modification time
/// changed, the last check is older than [recheckAfter], or a pane has since
/// listed the folder and seen other images ([folderListed]). Time alone is not
/// enough because many cloud backends never change a folder's time when a file
/// is added to it. A local folder is checked every time its tile appears. Until the
/// check is done the tile shows the old cover. "Rebuild thumbnails" redraws
/// every cover on screen from scratch.
class FolderPreviewService {
  FolderPreviewService(this._ref, {this.now = DateTime.now});
  final Ref _ref;

  /// The clock, replaceable in tests.
  final DateTime Function() now;

  static const recheckAfter = Duration(minutes: 15);

  static const _bg = Color(0xFF101216); // surfaceSunken-ish
  static const _gap = 2.0;
  static const _size = 256;

  /// A listing that never answers must not keep its place in the queue.
  static const _listTimeout = Duration(seconds: 60);

  /// Covers in RAM, least recently used first. Bounded by bytes, with a flat
  /// charge per entry so that folders without a picture count too.
  final _mem = <String, FolderCover>{};
  int _memBytes = 0;
  static const _memBudget = 16 * 1024 * 1024;

  static int _cost(FolderCover c) => 512 + (c.png?.length ?? 0);

  void _remember(String key, FolderCover cover) {
    _forget(key);
    _mem[key] = cover;
    _memBytes += _cost(cover);
    while (_memBytes > _memBudget && _mem.length > 1) {
      _forget(_mem.keys.first);
    }
  }

  void _forget(String key) {
    final old = _mem.remove(key);
    if (old != null) _memBytes -= _cost(old);
  }

  /// Drop everything held in RAM. Pairs with `clearDiskCaches()`.
  void clearMemoryCache() {
    _mem.clear();
    _memBytes = 0;
  }

  /// The cover already known for [req], from RAM or disk. Null when there is
  /// none, when thumbnails are off for this remote, or when [want] was released
  /// before the cover had to be decrypted.
  Future<FolderCover?> cached(FolderCoverRequest req, {ThumbWant? want}) async {
    if (!await _allowed(req.remote)) return null;
    final key = req.key;
    final hit = _mem[key];
    if (hit != null) {
      _remember(key, hit); // now the most recently used
      return hit;
    }
    if (_ref.read(cacheMemoryOnlyProvider)) return null;
    final data = await _open(key, req.remote, want: want);
    if (data == null) return null;
    try {
      final cover = FolderCover._decode(data);
      _remember(key, cover);
      return cover;
    } catch (_) {
      return null; // Not a cover we can read: make it again.
    }
  }

  /// Whether [cover] should be checked against the folder again.
  bool isStale(FolderCoverRequest req, FolderCover cover) {
    if (req.onThisMachine || cover.modKey != req._modKey) return true;
    final age = now().difference(cover.checkedAt);
    return age.isNegative || age > recheckAfter;
  }

  /// A pane listed the folder at [path], so whether its cover still fits is known
  /// without asking the remote. If it does not, the next tile to show it checks,
  /// however recent the last check was: someone who adds or deletes pictures in a
  /// folder and goes back up must not find the old cover.
  void folderListed(Remote remote, String path, List<RcloneFile> entries) {
    final req = FolderCoverRequest(remote: remote, path: path);
    final cover = _mem[req.key];
    if (cover == null || req.onThisMachine) return;
    if (cover.picked == _fingerprint(_imagesIn(req, entries))) return;
    _remember(
      req.key,
      FolderCover(
        png: cover.png,
        checkedAt: DateTime.fromMillisecondsSinceEpoch(0),
        modKey: cover.modKey,
        picked: cover.picked,
      ),
    );
  }

  /// Lists the folder and brings its cover up to date. [known] is what [cached]
  /// returned; leave it out to draw the cover from scratch. Null when the check
  /// failed or [want] was released before it started.
  Future<FolderCover?> refresh(
    FolderCoverRequest req, {
    FolderCover? known,
    bool force = false,
    ThumbWant? want,
  }) {
    final queue = _ref.read(thumbQueueProvider);
    return queue.run<FolderCover>(
      // Not shared: a rebuild with a check that may keep the old picture, and a
      // folder that changed with a check from before the change.
      '${force ? 'rebuild' : 'cover'}|${req._modKey}|${req.key}',
      gates: req.onThisMachine
          ? [queue.localFolder]
          : [queue.folder, queue.general],
      want: want,
      work: (keepGoing) => _check(req, force ? null : known, force, keepGoing),
    );
  }

  Future<FolderCover?> _check(
    FolderCoverRequest req,
    FolderCover? known,
    bool force,
    bool Function() keepGoing,
  ) async {
    final remote = req.remote;
    // Before the first network call, and again for work that sat in the queue
    // while the user turned thumbnails off.
    if (!await _allowed(remote)) return null;
    final client = _ref.read(engineControllerProvider).client;
    if (client == null) return null;

    final list = await RcApi(client).operations
        .list(remote.listFs, req.path, opt: Remote.listOpt)
        .timeout(_listTimeout);
    // Another tile may have finished this cover since [known] was read.
    if (!force) known = _mem[req.key] ?? known;
    final images = _imagesIn(req, list);
    var picked = _fingerprint(images);

    Uint8List? png;
    if (known != null && known.picked == picked) {
      png = known.png;
    } else if (images.isNotEmpty) {
      // The downloads are the expensive half, so ask again before them.
      if (!keepGoing()) return null;
      if (known == null && !force) {
        png = await _takeOldCover(req, list.length);
      }
      if (png == null) {
        final built = await _build([
          for (final e in images)
            client.objectRef(remote.fs, '${req.path}/${e.name}'),
        ], _size);
        png = built.png;
        if (!built.complete) {
          if (png == null) return null;
          picked = '';
        }
      }
    }

    final cover = FolderCover(
      png: png,
      checkedAt: now(),
      modKey: req._modKey,
      picked: picked,
    );
    _remember(req.key, cover);
    // A local cover is checked every time anyway, so when nothing changed there
    // is nothing worth writing.
    final unchanged =
        known != null && known.picked == picked && known.modKey == req._modKey;
    if (!(unchanged && req.onThisMachine)) unawaited(_store(req, cover));
    return cover;
  }

  Future<bool> _allowed(Remote remote) async =>
      remote.isLocal ||
      await _ref.read(thumbnailsDisabledProvider.notifier).isEnabled(remote.fs);

  /// The images a cover is made from. Skips online-only cloud placeholders
  /// (composing a folder cover would hydrate up to 4 files PER folder) and
  /// absurdly large originals.
  static List<RcloneFile> _imagesIn(
    FolderCoverRequest req,
    List<RcloneFile> entries,
  ) => entries
      .where(
        (e) =>
            !e.isDir &&
            isImageThumbnailable(e) &&
            e.size <= kMaxPreviewImageBytes &&
            !wouldHydrateOnRead(req.remote, '${req.path}/${e.name}', entry: e),
      )
      .take(4)
      .toList();

  /// Names, sizes and times of the images a cover is made from.
  static String _fingerprint(List<RcloneFile> images) => sha1
      .convert(
        utf8.encode(
          jsonEncode([
            for (final e in images)
              [e.name, e.size, e.modTime?.toUtc().toIso8601String()],
          ]),
        ),
      )
      .toString();

  /// Versions up to 1.1.0 stored a bare PNG under a key that includes the number
  /// of files in the folder. Take such a cover over instead of downloading its
  /// images again after an update, and remove the file.
  Future<Uint8List?> _takeOldCover(FolderCoverRequest req, int count) async {
    if (_ref.read(cacheMemoryOnlyProvider)) return null;
    final oldKey = folderThumbCacheKey(
      req.remote.fs,
      req.path,
      req.modTime,
      count,
    );
    final name = sha1.convert(utf8.encode(oldKey)).toString();
    final png = await _open(name, req.remote);
    if (png == null) return null;
    try {
      await (await _cacheFile(name)).delete();
    } catch (_) {
      // It only wastes a little space.
    }
    return png;
  }

  /// Read and decrypt one cache file; null when missing or unreadable.
  Future<Uint8List?> _open(
    String name,
    Remote remote, {
    ThumbWant? want,
  }) async {
    try {
      final file = await _cacheFile(name);
      if (!await file.exists()) return null;
      final blob = await file.readAsBytes();
      // The decrypts run one after another, so one for a tile that has already
      // gone would hold up the tiles on screen.
      if (want != null && want.released) return null;
      return await _ref.read(cacheCryptoProvider).open(blob, remote.name);
    } catch (_) {
      return null;
    }
  }

  Future<void> _store(FolderCoverRequest req, FolderCover cover) async {
    if (_ref.read(cacheMemoryOnlyProvider)) return;
    try {
      final blob = await _ref
          .read(cacheCryptoProvider)
          .seal(cover._encode(), req.remote.name);
      final file = await _cacheFile(req.key);
      await file.parent.create(recursive: true);
      await file.writeAsBytes(blob, flush: true);
    } catch (_) {
      // Cache write is best-effort; the tile already has the cover.
    }
  }

  /// Fetch + decode [images] and draw them into a grid. `complete` is false when
  /// a download failed; an image that arrived but cannot be decoded never will
  /// be, so that one does not count.
  Future<({Uint8List? png, bool complete})> _build(
    List<ObjectRef> images,
    int size,
  ) async {
    final tiles = <ui.Image>[];
    var complete = true;
    for (final ref in images) {
      final got = await _load(ref, size ~/ 2);
      final img = got.image;
      if (img != null) tiles.add(img);
      if (!got.arrived) complete = false;
    }
    if (tiles.isEmpty) return (png: null, complete: complete);

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final dim = size.toDouble();
    canvas.drawRect(Rect.fromLTWH(0, 0, dim, dim), Paint()..color = _bg);

    final cells = _cells(tiles.length, dim);
    final paint = Paint()
      ..filterQuality = FilterQuality.medium
      ..isAntiAlias = true;
    for (var i = 0; i < tiles.length; i++) {
      final img = tiles[i];
      final src = Rect.fromLTWH(
        0,
        0,
        img.width.toDouble(),
        img.height.toDouble(),
      );
      canvas.drawImageRect(img, src, cells[i], paint);
      img.dispose();
    }

    final picture = recorder.endRecording();
    try {
      final out = await picture.toImage(size, size);
      try {
        final data = await out.toByteData(format: ui.ImageByteFormat.png);
        return (png: data?.buffer.asUint8List(), complete: complete);
      } finally {
        out.dispose();
      }
    } finally {
      picture.dispose();
    }
  }

  /// Destination rects for [count] tiles (1/2/3 laid out neatly, 4 as 2x2),
  /// with [_gap]px gaps.
  List<Rect> _cells(int count, double dim) {
    final half = (dim - _gap) / 2;
    switch (count) {
      case 1:
        return [Rect.fromLTWH(0, 0, dim, dim)];
      case 2:
        // Side by side, full height.
        return [
          Rect.fromLTWH(0, 0, half, dim),
          Rect.fromLTWH(half + _gap, 0, half, dim),
        ];
      case 3:
        // One full-height left, two stacked right.
        return [
          Rect.fromLTWH(0, 0, half, dim),
          Rect.fromLTWH(half + _gap, 0, half, half),
          Rect.fromLTWH(half + _gap, half + _gap, half, half),
        ];
      default:
        // 2x2 grid.
        return [
          Rect.fromLTWH(0, 0, half, half),
          Rect.fromLTWH(half + _gap, 0, half, half),
          Rect.fromLTWH(0, half + _gap, half, half),
          Rect.fromLTWH(half + _gap, half + _gap, half, half),
        ];
    }
  }

  /// HTTP GET + decode one image at [targetWidth].
  Future<({ui.Image? image, bool arrived})> _load(
    ObjectRef ref,
    int targetWidth,
  ) async {
    final Uint8List bytes;
    try {
      final resp = await http
          .get(Uri.parse(ref.url), headers: ref.headers)
          .timeout(const Duration(seconds: 15));
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        return (image: null, arrived: false);
      }
      bytes = resp.bodyBytes;
    } catch (_) {
      return (image: null, arrived: false);
    }
    try {
      final codec = await ui.instantiateImageCodec(
        bytes,
        targetWidth: targetWidth < 1 ? 1 : targetWidth,
      );
      final frame = await codec.getNextFrame();
      codec.dispose();
      return (image: frame.image, arrived: true);
    } catch (_) {
      return (image: null, arrived: true);
    }
  }

  Future<File> _cacheFile(String name) async {
    final dir = await getApplicationCacheDirectory();
    return File('${dir.path}/airclone_folderthumbs/$name.bin');
  }
}

/// The key covers were stored under up to 1.1.0, still used to take those over:
/// sha1 hex of "fs|path|modtime-or-empty|childCount".
String folderThumbCacheKey(
  String fs,
  String path,
  DateTime? modTime,
  int childCount,
) {
  final mod = modTime?.toUtc().toIso8601String() ?? '';
  final raw = '$fs|$path|$mod|$childCount';
  return sha1.convert(utf8.encode(raw)).toString();
}

final folderPreviewServiceProvider = Provider<FolderPreviewService>(
  (ref) => FolderPreviewService(ref),
);

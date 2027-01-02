import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:airclone_rc/airclone_rc.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../rclone/models/remote.dart';
import '../ui/file_icon.dart';
import 'cache_crypto.dart';
import 'cloud_placeholder.dart';
import 'engine_controller.dart';
import 'thumbnail_disk.dart';
import 'thumbnail_download.dart';
import 'thumbnail_prefs.dart';
import 'thumbnail_queue.dart';
import 'thumbnail_rule.dart';
import 'thumbnail_service.dart' show kThumbPx, scaleThumb;
import 'browse_listing.dart';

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
      sha1.convert(utf8.encode('cover3|${remote.fs}|$path')).toString();

  /// Listing it is cheap and always worth doing.
  bool get onThisMachine => isOnThisMachine(remote);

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

  /// Which image the picture was made from.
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

/// Finds the picture a folder shows: the first image in it, whole.
///
/// Covers are kept in RAM and, sealed by [CacheCrypto], on disk. [cached] never
/// uses the network. [refresh] lists the folder, and downloads the image
/// only when it is not the one the cover was made from.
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

  /// Folders whose remote went silent, until the user asks again.
  final _gaveUp = <String>{};

  /// Folders whose picture may not be downloaded on mobile data. They are not
  /// listed again while that lasts.
  final _forWifi = <String>{};

  void retryGivenUp() {
    _gaveUp.clear();
    _forWifi.clear();
  }

  bool gaveUpOn(FolderCoverRequest req) => _gaveUp.contains(req.key);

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

  /// Drop everything held in RAM. Pairs with `clearThumbCache()`.
  void clearMemoryCache() {
    _mem.clear();
    _memBytes = 0;
  }

  /// The cover already known for [req], from RAM or disk. Null when there is
  /// none, when folder pictures are off for this remote, or when [want] was released
  /// before the cover had to be decrypted.
  Future<FolderCover?> cached(FolderCoverRequest req, {ThumbWant? want}) async {
    if (!await _allowed(req.remote)) return null;
    final key = req.key;
    final hit = _mem[key];
    if (hit != null) {
      _remember(key, hit); // now the most recently used
      return hit;
    }
    final data = await _ref
        .read(thumbDiskProvider)
        .read(
          folderThumbCacheDirName,
          key,
          req.remote.temporary ? kNotOnDisk : req.remote.name,
          gone: want == null ? null : () => want.released,
        );
    // A check that finished meanwhile knows better than the disk did, and saves
    // listing the folder a second time.
    final newer = _mem[key];
    if (newer != null) return newer;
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
    if (cover.picked == _fingerprint(_imageIn(req, entries))) return;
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
  }) async {
    if (force) _gaveUp.remove(req.key);
    if (_gaveUp.contains(req.key)) return null;
    if (_forWifi.contains(req.key)) {
      await _ref.read(mobileDataProvider.notifier).check();
      if (_ref.read(thumbRuleProvider).saving) {
        return known ?? await cached(req, want: want);
      }
      _forWifi.remove(req.key);
    }
    final queue = _ref.read(thumbQueueProvider);
    return queue.run<FolderCover>(
      // Not shared: a rebuild with a check that may keep the old picture, and a
      // folder that changed with a check from before the change.
      '${force ? 'rebuild' : 'cover'}|${req._modKey}|${req.key}',
      gates: queue.gates(thumbPlaceOf(req.remote), folder: true),
      want: want,
      work: (turn) => _check(req, force ? null : known, force, turn),
    );
  }

  Future<FolderCover?> _check(
    FolderCoverRequest req,
    FolderCover? known,
    bool force,
    ThumbTurn turn,
  ) async {
    final remote = req.remote;
    // Before the first network call, and again for work that sat in the queue
    // while the user turned thumbnails off.
    if (!await _allowed(remote)) return null;
    final client = _ref.read(engineControllerProvider).client;
    if (client == null) return null;

    final List<RcloneFile> list;
    try {
      list = await listFolderFast(
        client,
        remote,
        req.path,
      ).timeout(_listTimeout);
    } on TimeoutException {
      _gaveUp.add(req.key);
      return null;
    }
    // Which images can be shown depends on these.
    await _ref.read(decodableKindsProvider.notifier).known;
    if (!req.onThisMachine) {
      await _ref.read(mobileDataProvider.notifier).check();
    }
    // Another tile may have finished this cover since [known] was read.
    if (!force) known = _mem[req.key] ?? known;
    final image = _imageIn(req, list);
    final picked = _fingerprint(image);

    Uint8List? png;
    if (known != null && known.picked == picked) {
      png = known.png;
    } else if (image != null) {
      if (_ref.read(thumbRuleProvider).refuses(_source(req, image)) != null) {
        // Only for now, so it is no answer to keep: a stored cover stays.
        _forWifi.add(req.key);
        return cached(req);
      }
      // The download is the expensive half, so ask again before it.
      if (!turn()) return null;
      final from = client.objectRef(remote.fs, '${req.path}/${image.name}');
      final got = await downloadThumbSource(from.url, from.headers, turn: turn);
      if (got.stalled) _gaveUp.add(req.key);
      final bytes = got.bytes;
      if (bytes == null) return null;
      // One that cannot be decoded never will be: remembered as no picture.
      png = (await scaleThumb(bytes, const [kThumbPx]))?.first;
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
    if (!(unchanged && req.onThisMachine)) {
      unawaited(
        _ref
            .read(thumbDiskProvider)
            .write(
              folderThumbCacheDirName,
              req.key,
              remote.temporary ? kNotOnDisk : remote.name,
              cover._encode(),
            ),
      );
    }
    return cover;
  }

  Future<bool> _allowed(Remote remote) async {
    final prefs = _ref.read(thumbnailPrefsProvider.notifier);
    if (!prefs.isReady) await prefs.ready;
    return _ref.read(thumbnailPrefsProvider).showsFolderPictures(remote);
  }

  /// The image a cover is made from: the first that may be loaded unasked, as
  /// for a file of its own. That leaves out online-only cloud placeholders and
  /// whatever is too large. Which one it is does not depend on the network, or a
  /// phone leaving the Wi-Fi would find every cover out of date.
  RcloneFile? _imageIn(FolderCoverRequest req, List<RcloneFile> entries) {
    final now = _ref.read(thumbRuleProvider);
    final rule = ThumbRule(prefs: now.prefs, decodable: now.decodable);
    bool fits(RcloneFile f) =>
        !f.isDir &&
        isImageThumbnailable(f) &&
        rule.refuses(_source(req, f)) == null &&
        !wouldHydrateOnRead(req.remote, '${req.path}/${f.name}', entry: f);
    return entries.where(fits).firstOrNull;
  }

  static ThumbSource _source(FolderCoverRequest req, RcloneFile f) =>
      ThumbSource(
        place: thumbPlaceOf(req.remote),
        local: req.onThisMachine,
        kind: thumbKindOf(f),
        size: f.size,
      );

  /// Name, size and time of the image a cover is made from.
  static String _fingerprint(RcloneFile? f) => f == null
      ? ''
      : sha1
            .convert(
              utf8.encode(
                jsonEncode([
                  f.name,
                  f.size,
                  f.modTime?.toUtc().toIso8601String(),
                ]),
              ),
            )
            .toString();
}

final folderPreviewServiceProvider = Provider<FolderPreviewService>(
  (ref) => FolderPreviewService(ref),
);

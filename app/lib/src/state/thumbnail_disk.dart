import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'cache_crypto.dart';
import 'host_platform.dart';

/// How much room stored thumbnails may take: phones and televisions have less.
int get thumbDiskLimit =>
    HostPlatform.isMobile ? 250 * 1024 * 1024 : 1024 * 1024 * 1024;

/// In place of the secret: this thumbnail is only kept in memory. Of a server of
/// Quick Connect nothing is written down.
const kNotOnDisk = '\u0000memory';

/// The stored thumbnails and folder pictures, sealed by [CacheCrypto] and kept
/// under [limit]. The ones not looked at for the longest go first.
class ThumbDisk {
  ThumbDisk(this._ref, {int? limit}) : limit = limit ?? thumbDiskLimit;

  final Ref _ref;
  final int limit;

  /// Bytes on disk, counted once and then kept up. Null when it has to be
  /// counted again.
  int? _used;

  /// Writes run one after another, so that two never trim at the same time.
  Future<void> _writes = Future.value();

  /// Sealed under this name but maybe not on disk yet.
  final _pending = <String, Uint8List>{};

  int _lookups = 0;

  /// Whether somebody is waiting for what is on disk right now.
  @visibleForTesting
  bool get isReading => _lookups > 0;

  /// Whether something is still to be written.
  @visibleForTesting
  bool get isWriting => _writing > 0;
  int _writing = 0;

  bool get _off => _ref.read(cacheMemoryOnlyProvider);

  Future<File> _file(String folder, String name) async =>
      File('${(await cacheBase()).path}/$folder/$name.bin');

  /// The names of all there are in [folder].
  Future<Set<String>> names(String folder) async {
    if (_off) return const {};
    _lookups++;
    final out = {
      for (final key in _pending.keys)
        if (key.startsWith('$folder/')) key.substring(folder.length + 1),
    };
    try {
      final dir = Directory('${(await cacheBase()).path}/$folder');
      if (!await dir.exists()) return out;
      await for (final f in dir.list()) {
        final name = f.uri.pathSegments.last;
        if (name.endsWith('.bin')) out.add(name.substring(0, name.length - 4));
      }
    } catch (_) {
      // No folder to keep anything in, as in a browser.
    } finally {
      _lookups--;
    }
    return out;
  }

  /// What [read] would find without looking on disk: bytes still being written.
  Uint8List? unsaved(String folder, String name) =>
      _off ? null : _pending['$folder/$name'];

  /// The decrypted bytes, or null when there are none or they cannot be read.
  /// [gone] is asked before the decrypt: those run one after another, so one
  /// for a tile that has left would hold up the tiles on screen.
  Future<Uint8List?> read(
    String folder,
    String name,
    String secret, {
    bool Function()? gone,
  }) async {
    if (_off || secret == kNotOnDisk) return null;
    final pending = unsaved(folder, name);
    if (pending != null) return pending;
    _lookups++;
    try {
      final file = await _file(folder, name);
      final stat = await file.stat();
      if (stat.type == FileSystemEntityType.notFound) return null;
      final blob = await file.readAsBytes();
      if (gone != null && gone()) return null;
      final now = DateTime.now();
      if (now.difference(stat.modified) > const Duration(days: 1)) {
        unawaited(file.setLastModified(now).catchError((_) {}));
      }
      return await _ref.read(cacheCryptoProvider).open(blob, secret);
    } catch (_) {
      return null;
    } finally {
      _lookups--;
    }
  }

  /// Best effort: a thumbnail that cannot be stored is made again.
  Future<void> write(
    String folder,
    String name,
    String secret,
    Uint8List bytes,
  ) {
    if (_off || secret == kNotOnDisk) return Future.value();
    final key = '$folder/$name';
    _pending[key] = bytes;
    _writing++;
    return _writes = _writes.then((_) async {
      try {
        final blob = await _ref.read(cacheCryptoProvider).seal(bytes, secret);
        final file = await _file(folder, name);
        // "Clear" deletes the folder while the app runs.
        await file.parent.create(recursive: true);
        await file.writeAsBytes(blob, flush: true);
        _used = (_used ?? await _count(except: file.path)) + blob.length;
        if (_used! > limit) await _trim();
      } catch (_) {
        // Kept in memory only.
      } finally {
        _writing--;
        if (identical(_pending[key], bytes)) _pending.remove(key);
      }
    });
  }

  /// The user cleared the folders.
  void forget() => _used = null;

  Future<List<File>> _files() async {
    final base = (await cacheBase()).path;
    final out = <File>[];
    for (final name in thumbCacheDirNames) {
      final dir = Directory('$base/$name');
      if (!await dir.exists()) continue;
      await for (final f in dir.list()) {
        if (f is File) out.add(f);
      }
    }
    return out;
  }

  Future<int> _count({required String except}) async {
    var sum = 0;
    for (final f in await _files()) {
      if (f.absolute.path != File(except).absolute.path) {
        sum += (await f.stat()).size;
      }
    }
    return sum;
  }

  Future<void> _trim() async {
    final files = <({File file, int size, DateTime at})>[];
    for (final f in await _files()) {
      final s = await f.stat();
      files.add((file: f, size: s.size, at: s.modified));
    }
    files.sort((a, b) => a.at.compareTo(b.at));
    var used = files.fold(0, (sum, f) => sum + f.size);
    // A little more than needed, or every next write would trim again.
    final goal = limit * 9 ~/ 10;
    for (final f in files) {
      if (used <= goal) break;
      try {
        await f.file.delete();
        used -= f.size;
      } catch (_) {
        // In use; it goes the next time.
      }
    }
    _used = used;
  }

  /// Waits until everything asked for so far is written.
  @visibleForTesting
  Future<void> get settled => _writes;
}

final thumbDiskProvider = Provider<ThumbDisk>(ThumbDisk.new);

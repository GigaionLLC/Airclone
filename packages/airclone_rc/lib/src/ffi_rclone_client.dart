import 'dart:convert';
import 'dart:io';

import 'job_expiry_sweep.dart';
import 'librclone_ffi.dart';
import 'librclone_object_server.dart';
import 'playlist_exts.dart';
import 'rclone_client.dart';
import 'rclone_log.dart';

/// In-process [RcloneClient]: drives rclone via `librclone` over `dart:ffi`
/// instead of spawning `rcd`. The engine runs INSIDE the app process, so there is
/// no subprocess, no loopback HTTP, and no port — `rpc` maps straight onto
/// librclone's `RcloneRPC`. This is the only legal way to run rclone on iOS / the
/// Mac App Store (no `fork`/`exec`), and a tidier option on desktop.
/// See dev/archive-plans/dual-engine-plan.md and [LibrcloneEngine].
class FfiRcloneClient implements RcloneClient, ObjectUploader {
  FfiRcloneClient({
    required this.libraryPath,
    this.configPath,
    this.configPassword,
    this.previewCacheDir,
    this.logSink = discardRcloneLog,
    LibrcloneEngine? engine,
  }) : _engine = engine ?? LibrcloneEngine();

  /// Asked before anything is done that goes to the files, and throws to refuse
  /// it: with the rc method and its parameters, as on `HttpRcloneClient`. The
  /// preview bridge is not asked: it only reads, like rcd's file server.
  Future<void> Function(String method, Map<String, dynamic> params)? before;

  /// Where engine events go, forwarded to the preview byte bridge. Defaults to
  /// discarding them.
  final RcloneLogSink logSink;

  /// Absolute path to the bundled librclone shared library
  /// (`librclone.dll`/`.dylib`/`.so`) — resolve with [defaultLibrclonePath].
  final String libraryPath;

  /// Optional explicit config-file path, applied via the `config/setpath` RC
  /// method after Initialize. Null lets rclone use its default location.
  final String? configPath;

  /// Config-encryption password (handed over by `config/unlock`, which does not
  /// check it: the first read of the config does). Null for unencrypted configs.
  final String? configPassword;

  /// Writable dir for the preview byte bridge ([LibrcloneObjectServer]). When
  /// null, [objectRef] throws — previews are unavailable but browse/transfer
  /// still work. The caller resolves it (e.g. path_provider's temp dir).
  final String? previewCacheDir;

  final LibrcloneEngine _engine;
  RcJobExpirySweep? _jobSweep;
  LibrcloneObjectServer? _objectServer;
  String? _version;
  bool _started = false;

  /// Present for interface parity with [RcloneClient] consumers that assign it
  /// (e.g. the engine controller). The in-process engine cannot "die" out from
  /// under the app the way a subprocess can, so this never fires.
  void Function()? onDied;

  @override
  Future<void> start() async {
    if (_started) return;
    await _engine.start(
      libPath: libraryPath,
      configPath: configPath,
      configPass: configPassword,
    );
    _started = true;
    // librclone leaves rclone's normal JobExpireDuration at its default
    // 1m0s (short already), so the shared sweep is present but disabled.
    _jobSweep = RcJobExpirySweep(send: _rpcUnwatched, normalExpire: null);
    // Prove the engine answers RC before we report ready (mirrors the HTTP
    // client awaiting core/version), and cache the version for status().
    final res = await rpc('core/version');
    _version = res['version'] as String?;
    // Bring up the preview byte bridge (the in-process engine has no file
    // server of its own). Best-effort: a bridge failure must not sink the
    // engine — browse/transfer keep working, only previews go dark.
    final cacheDir = previewCacheDir;
    if (cacheDir != null && cacheDir.isNotEmpty) {
      try {
        final server = LibrcloneObjectServer(
          rpc: _call,
          cacheDir: cacheDir,
          logSink: logSink,
        );
        await server.start();
        _objectServer = server;
      } catch (_) {
        _objectServer = null;
      }
    }
  }

  @override
  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    final p = params ?? const <String, dynamic>{};
    await before?.call(method, p);
    return _call(method, p);
  }

  /// [rpc] without [before].
  Future<Map<String, dynamic>> _call(
    String method, [
    Map<String, dynamic>? params,
  ]) async {
    final p = params ?? const <String, dynamic>{};
    final sweep = _jobSweep;
    await sweep?.beforeCall(method, p);
    final int status;
    final String output;
    var bytes = 0;
    Map<String, dynamic>? body;
    Object? error;
    try {
      try {
        final r = await _engine.rpc(method, jsonEncode(p));
        status = r.$1;
        output = r.$2;
        if (sweep?.isEnabled ?? false) {
          bytes = utf8.encode(output).length;
        }
      } on Object catch (e) {
        error = RcloneException(method, 'ffi error: $e');
        throw error;
      }
      try {
        body = mapRpcResult(method, status, output);
        return body;
      } on Object catch (e) {
        error = e;
        rethrow;
      }
    } finally {
      sweep?.afterCall(method, p, body: body, error: error, bytes: bytes);
    }
  }

  Future<Map<String, dynamic>> _rpcUnwatched(
    String method,
    Map<String, dynamic> params,
  ) async {
    final r = await _engine.rpc(method, jsonEncode(params));
    return mapRpcResult(method, r.$1, r.$2);
  }

  @override
  Future<void> quit() async {
    _started = false;
    _version = null;
    _jobSweep?.dispose();
    _jobSweep = null;
    final server = _objectServer;
    _objectServer = null;
    await server?.stop();
    await _engine.stop();
  }

  @override
  Future<void> restart() async {
    await quit();
    await start();
  }

  @override
  Future<EngineStatus> status() async {
    if (!_started) return EngineStatus.stopped;
    try {
      final res = await rpc('core/version');
      return EngineStatus(
        EngineState.running,
        version: res['version'] as String?,
      );
    } catch (e) {
      return EngineStatus(EngineState.error, version: _version, message: '$e');
    }
  }

  /// Stages to disk, then copies. The in-process engine has no HTTP server and
  /// `RcloneRPC` speaks JSON only, so there is no socket to stream bytes down —
  /// the same constraint that makes [LibrcloneObjectServer] materialize an
  /// object before it can serve one, mirrored.
  ///
  /// The staging file is deleted on success AND on failure. Preview temp files
  /// are left for cache policy to reclaim because they are small and
  /// regenerable; a half-finished upload is neither. It is the user's data, it
  /// can be enormous, and nothing will ever ask for it again.
  @override
  Future<void> putObject(
    String fs,
    String remote,
    Stream<List<int>> bytes, {
    int? length,
  }) async {
    // Asked about the destination, as on the program.
    await before?.call('operations/uploadfile', {'fs': fs, 'remote': remote});
    final dir = previewCacheDir;
    if (dir == null || dir.isEmpty) {
      throw StateError('No staging directory is available for uploads.');
    }
    final stageDir = Directory('$dir${Platform.pathSeparator}uploads');
    await stageDir.create(recursive: true);

    // NO free-space preflight, deliberately. A reliable free-byte count means
    // shelling out to `df` or `dir` and parsing locale-dependent text, and a
    // wrong answer is worse than none: it would refuse uploads that would have
    // succeeded. The write below fails honestly when the disk is full, and the
    // staging file is removed either way. If this becomes a real complaint the
    // fix is a platform channel returning a number, not a subprocess returning
    // text.
    final stamp = DateTime.now().microsecondsSinceEpoch.toRadixString(16);
    final staged = File('${stageDir.path}${Platform.pathSeparator}$stamp.part');
    try {
      final sink = staged.openWrite();
      try {
        await sink.addStream(bytes);
      } finally {
        await sink.close();
      }
      final slash = remote.lastIndexOf('/');
      final dstDir = slash < 0 ? '' : remote.substring(0, slash);
      final name = slash < 0 ? remote : remote.substring(slash + 1);
      if (name.isEmpty) throw ArgumentError('remote has no file name: $remote');
      await _call('operations/copyfile', {
        'srcFs': staged.parent.path,
        'srcRemote': staged.uri.pathSegments.last,
        'dstFs': dstDir.isEmpty ? fs : '$fs/$dstDir',
        'dstRemote': name,
      });
    } finally {
      // Both paths: a failed upload leaves nothing behind either.
      try {
        if (staged.existsSync()) await staged.delete();
      } catch (_) {
        /* the OS will reclaim it; never mask the real error */
      }
    }
  }

  @override
  ObjectRef objectRef(String fs, String remote) {
    // The in-process engine has no file server; the loopback bridge serves
    // object bytes (see LibrcloneObjectServer). It exists only when a preview
    // cache dir was provided AND start() brought the bridge up.
    final server = _objectServer;
    if (server == null || !server.isRunning) {
      throw UnsupportedError(
        'Previews are unavailable in library mode (no preview cache configured).',
      );
    }
    // A streaming manifest needs the path-shaped URL: its segment names are
    // relative, and a query-shaped URL loses the remote entirely when they are
    // resolved. Everything else keeps the query form it has always used.
    final ext = remote.split('.').last.toLowerCase();
    return isPlaylistExt(ext)
        ? server.objectRefPathShaped(fs, remote)
        : server.objectRef(fs, remote);
  }
}

/// Maps a librclone `(httpStatus, jsonOutput)` pair to the same result/exception
/// shape as the HTTP client: a decoded JSON map on 2xx, else an [RcloneException]
/// carrying rclone's `error` field. Pure — unit-tested without any native lib.
Map<String, dynamic> mapRpcResult(String method, int status, String output) {
  final body = output.trim().isEmpty
      ? const <String, dynamic>{}
      : jsonDecode(output) as Map<String, dynamic>;
  if (status ~/ 100 != 2) {
    final msg = (body['error'] ?? 'HTTP $status').toString();
    throw RcloneException(method, msg, statusCode: status);
  }
  return body;
}

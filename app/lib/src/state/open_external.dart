/// Handing a cloud object to *another* app.
///
/// Other apps cannot read our objects directly: the engine serves them from a
/// loopback URL behind Basic auth, which no external player/viewer can present.
/// So the bytes are STAGED — streamed into the app's own cache dir — and the
/// resulting real file is what the OS receives:
///
///  * Android — a `content://` URI from our `FileProvider` (authority
///    `<applicationId>.fileprovider`) attached to an ACTION_VIEW / ACTION_SEND
///    chooser with a one-shot read grant. See MainActivity.kt.
///  * iOS — viewing opens QuickLook (QLPreviewController, AppDelegate.swift),
///    the previewer Files and Mail use: Word, Excel, PowerPoint, Pages,
///    Numbers, Keynote, RTF, PDF and more, with its own share button (#49).
///    Sharing goes through the system share sheet (`share_plus`), which offers
///    Save to Files, AirDrop and other apps.
///  * Desktop — a `file:` URL through `url_launcher`, i.e. the shell's default
///    handler.
///
/// A LOCAL remote needs none of this; callers pass its real OS path straight to
/// [handOffToOs] and skip staging entirely. On Android that path must still fall
/// inside a FileProvider root (file_paths.xml lists the staging dir and primary
/// shared storage) — a file on an SD card or USB volume does not, so
/// [handOffToOs] catches the platform side's `not_shareable` and stages a copy.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:airclone_rc/airclone_rc.dart';
import 'host_platform.dart';

/// The label for [ExternalOpenMode.view]. On iOS it opens QuickLook, which is
/// a previewer rather than another app; Android and desktop have no built-in
/// previewer, so there it really is another app.
String get openExternallyLabel =>
    HostPlatform.isIOS ? 'Open in Quick Look' : 'Open in another app';

/// Whether the staged file is opened for viewing or offered to a share target.
/// Desktop has no share concept and always opens.
enum ExternalOpenMode { view, share }

/// Whether this platform can hand a file to another app (or, on iOS, to
/// QuickLook) at all. Callers hide the action elsewhere rather than failing at
/// the tap.
bool get canOpenExternally =>
    HostPlatform.isAndroid ||
    HostPlatform.isIOS ||
    HostPlatform.isWindows ||
    HostPlatform.isMacOS ||
    HostPlatform.isLinux;

/// Cancellation handle for one [stageForExternalOpen] run.
///
/// Cancelling does two things: it sets the flag the stream loop checks, AND it
/// aborts the in-flight HTTP request. The flag alone isn't enough — a cloud read
/// that has stalled delivers no further chunks, so the loop would never notice
/// and Cancel would appear to do nothing.
class ExternalOpenTask {
  bool _cancelled = false;
  void Function()? _abort;

  bool get cancelled => _cancelled;

  void cancel() {
    _cancelled = true;
    final abort = _abort;
    _abort = null;
    abort?.call();
  }
}

/// Staged files live here, under the app cache so the OS can reclaim them.
const String _stageDirName = 'airclone_open';

/// How long a staged file survives. The receiving app has usually finished with
/// it long before this; the TTL just stops the directory growing forever.
const Duration _stageTtl = Duration(hours: 12);

/// Streams [object] into the staging dir under [name] and returns the staged
/// path, or null if [task] was cancelled first.
///
/// [onProgress] reports `(received, total)`; `total` is null when the server
/// sends no Content-Length. Throws on transport/HTTP failure — the caller
/// surfaces the message.
Future<String?> stageForExternalOpen({
  required ObjectRef object,
  required String name,
  required ExternalOpenTask task,
  void Function(int received, int? total)? onProgress,
}) async {
  final dir = await _stageDir();
  final leaf = _safeLeaf(name);
  await _pruneStage(dir, keep: leaf);

  final target = File('${dir.path}/$leaf');
  // Write to `.part` first so a cancelled or failed run can never hand a
  // truncated file to another app.
  final partial = File('${target.path}.part');

  final client = http.Client();
  // Closing the client mid-stream is what makes Cancel instant on a stalled
  // read; the resulting stream error is recognised as cancellation below.
  task._abort = client.close;
  IOSink? sink;
  try {
    final request = http.Request('GET', Uri.parse(object.url))
      ..headers.addAll(object.headers);
    final response = await client.send(request);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception('HTTP ${response.statusCode}');
    }

    final total = response.contentLength;
    var received = 0;
    sink = partial.openWrite();
    await for (final chunk in response.stream) {
      if (task.cancelled) break;
      sink.add(chunk);
      received += chunk.length;
      onProgress?.call(received, total);
    }
    await sink.flush();
    await sink.close();
    sink = null;

    if (task.cancelled) {
      await _quietDelete(partial);
      return null;
    }
    // Replace any previous staging of the same name (Windows rename won't
    // clobber, and a stale same-name file would otherwise be re-opened).
    await _quietDelete(target);
    await partial.rename(target.path);
    return target.path;
  } catch (_) {
    await _quietDelete(partial);
    // An abort raised by cancel() lands here — that's a cancellation, not a
    // failure the user should see an error about.
    if (task.cancelled) return null;
    rethrow;
  } finally {
    task._abort = null;
    try {
      await sink?.close();
    } catch (_) {
      // Already closed, or the write failed — nothing left to do.
    }
    client.close();
  }
}

/// Hands the real file at [path] to the OS. [mime] steers Android's chooser;
/// desktop ignores it and lets the shell decide from the extension.
///
/// [origin] is where the share sheet points from on an iPad (in global
/// coordinates); without one it points from the middle of the screen.
Future<void> handOffToOs(
  String path, {
  required String mime,
  ExternalOpenMode mode = ExternalOpenMode.view,
  Rect? origin,
}) async {
  if (HostPlatform.isIOS && mode == ExternalOpenMode.share) {
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(path, mimeType: mime)],
        sharePositionOrigin: origin ?? _screenCentre(),
      ),
    );
    return;
  }
  if (HostPlatform.isIOS) {
    final shown = await const MethodChannel(
      'airclone/native',
    ).invokeMethod<bool>('quickLook', {'path': path});
    // A type QuickLook cannot preview: the share sheet lists the apps that
    // can open it ("Open in…").
    if (shown != true) {
      await handOffToOs(
        path,
        mime: mime,
        mode: ExternalOpenMode.share,
        origin: origin,
      );
    }
    return;
  }
  if (HostPlatform.isAndroid) {
    try {
      await _androidOpen(path, mime, mode);
    } on PlatformException catch (e) {
      // The file lives outside every FileProvider root (file_paths.xml): an SD
      // card or USB volume. Copy it into the staging dir — which IS a root — and
      // hand over that copy. Only removable volumes reach here; primary shared
      // storage and the staging dir both resolve directly, so the common case
      // still costs no copy even for a 40 GB video.
      if (e.code != 'not_shareable') rethrow;
      final copy = await _stageLocalCopy(path);
      await _androidOpen(copy, mime, mode);
    }
    return;
  }
  if (HostPlatform.isWindows || HostPlatform.isMacOS || HostPlatform.isLinux) {
    if (!await launchUrl(Uri.file(path))) {
      throw Exception('No app is registered to open this kind of file.');
    }
    return;
  }
  throw Exception('Opening in another app is not supported on this platform.');
}

/// A 1-point rect in the middle of the screen: an iPad's share sheet is a
/// popover and must point at something, and a caller with no button to hand
/// over still gets a sheet instead of an error.
Rect _screenCentre() {
  final view = WidgetsBinding.instance.platformDispatcher.views.first;
  final size = view.physicalSize / view.devicePixelRatio;
  return Rect.fromCenter(center: size.center(Offset.zero), width: 1, height: 1);
}

Future<void> _androidOpen(String path, String mime, ExternalOpenMode mode) =>
    const MethodChannel('airclone/native').invokeMethod<bool>('openExternal', {
      'path': path,
      'mime': mime,
      'share': mode == ExternalOpenMode.share,
    });

/// Writes [text] into the staging dir under [name] and returns its path, ready
/// to hand to [handOffToOs] (the staging dir is a FileProvider root, so Android
/// can mint a share URI for it). Used by the diagnostics report's mobile "Share"
/// action, where there is no save dialog worth offering.
Future<String> writeSharableTextFile(String name, String text) async {
  final dir = await _stageDir();
  final leaf = _safeLeaf(name);
  await _pruneStage(dir, keep: leaf);
  final target = File('${dir.path}/$leaf');
  await target.writeAsString(text, flush: true);
  return target.path;
}

/// [writeSharableTextFile] for binary content (an encrypted config export).
Future<String> writeSharableBytesFile(String name, List<int> bytes) async {
  final dir = await _stageDir();
  final leaf = _safeLeaf(name);
  await _pruneStage(dir, keep: leaf);
  final target = File('${dir.path}/$leaf');
  await target.writeAsBytes(bytes, flush: true);
  return target.path;
}

/// Copies a real local file into the staging dir so FileProvider can mint a URI
/// for it, returning the copy's path. Used only for the removable-volume case
/// above; the copy ages out of the stage like any other ([_stageTtl]).
Future<String> _stageLocalCopy(String path) async {
  final dir = await _stageDir();
  final leaf = _safeLeaf(path.split(RegExp(r'[/\\]')).last);
  await _pruneStage(dir, keep: leaf);
  final target = File('${dir.path}/$leaf');
  await _quietDelete(target);
  await File(path).copy(target.path);
  return target.path;
}

/// [mountedOsPath] for a FOLDER, which can also be the one that is mounted.
String? mountedFolderPath({
  required List<MountInfo> mounts,
  required String fs,
  required String path,
  required bool windows,
}) {
  // By a file that would be in it.
  final inside = mountedOsPath(
    mounts: mounts,
    fs: fs,
    path: path.isEmpty ? 'x' : '$path/x',
    windows: windows,
  );
  if (inside == null) return null;
  final folder = inside.substring(0, inside.length - 2);
  if (folder.isEmpty) return '/';
  return folder.endsWith(':') ? '$folder\\' : folder;
}

/// The OS path of a remote file inside an ACTIVE `rclone mount` of that
/// remote, or null when no mount covers it.
///
/// **Why.** "Open in another app" used to stage every non-local object — a
/// full download into the cache — before the other app saw a byte, even when
/// the remote was already mounted and the file sat at a real path on this
/// machine. Through the mount, VLC (or whatever the OS default is) streams it
/// via rclone's VFS cache instead: instant, and only the parts it reads.
///
/// [fs] is the remote's rclone fs (`gdrive:`, or `gdrive:Films` for a
/// remote rooted at a folder); [path] is the file within it. A mount matches
/// when its fs names the same remote and its root is at or above the file —
/// `gdrive:work` mounting `work/` serves `work/a.mkv` as `a.mkv`. The deepest
/// matching mount wins. Trailing `:` and `/` are normalised on both sides.
///
/// **The result can only ever be inside the mount.** Every path segment comes
/// from a remote listing, and a remote can name a file `..`, or (on a backend
/// that allows it) put a `\` or a `:` in a name, which Windows would read as a
/// separator or a drive. Any such segment, or an empty one, refuses the whole
/// path rather than being cleaned up, and the joined result is checked to
/// start with the mount point.
String? mountedOsPath({
  required List<MountInfo> mounts,
  required String fs,
  required String path,
  required bool windows,
}) {
  (String, String)? split(String value) {
    final v = value.trim();
    final colon = v.indexOf(':');
    if (colon <= 0) return null;
    // Exactly: rclone can have `Work:` and `work:`, two different clouds.
    final name = v.substring(0, colon);
    final root = v
        .substring(colon + 1)
        .split('/')
        .where((s) => s.isNotEmpty)
        .join('/');
    return (name, root);
  }

  final remote = split(fs);
  if (remote == null) return null;
  final full = [
    if (remote.$2.isNotEmpty) remote.$2,
    ...path.split('/'),
  ].join('/');

  String? best;
  var bestDepth = -1;
  for (final m in mounts) {
    final point = m.mountPoint.trim();
    final mount = split(m.fs);
    if (point.isEmpty || mount == null || mount.$1 != remote.$1) continue;
    final root = mount.$2;
    final String rel;
    if (root.isEmpty) {
      rel = full;
    } else if (full.startsWith('$root/')) {
      rel = full.substring(root.length + 1);
    } else {
      continue;
    }
    final segments = rel.split('/');
    final unsafe = segments.any(
      (s) =>
          s.isEmpty ||
          s == '.' ||
          s == '..' ||
          (windows && (s.contains(r'\') || s.contains(':'))),
    );
    if (unsafe) continue;
    final sep = windows ? r'\' : '/';
    var base = point;
    while (base.length > 1 && (base.endsWith('/') || base.endsWith(r'\'))) {
      base = base.substring(0, base.length - 1);
    }
    final prefix = base.endsWith(sep) ? base : '$base$sep';
    final candidate = '$prefix${segments.join(sep)}';
    if (!candidate.startsWith(prefix)) continue;
    final depth = root.isEmpty ? 0 : root.split('/').length;
    if (depth > bestDepth) {
      best = candidate;
      bestDepth = depth;
    }
  }
  return best;
}

/// Best-effort MIME type for [name], preferring rclone's own [fallback]
/// (`RcloneFile.mimeType`) when it is meaningful.
///
/// Android's chooser is only as good as the type we give it: `*/*` offers every
/// app on the device, so an extension we recognise always wins over a generic
/// `application/octet-stream` from the backend.
String mimeForName(String name, {String fallback = ''}) {
  final dot = name.lastIndexOf('.');
  final ext = dot < 0 || dot == name.length - 1
      ? ''
      : name.substring(dot + 1).toLowerCase();
  final known = _mimeByExt[ext];
  if (known != null) return known;
  final trimmed = fallback.trim();
  if (trimmed.isNotEmpty && trimmed != 'application/octet-stream') {
    return trimmed;
  }
  return 'application/octet-stream';
}

/// Extensions the app itself previews (see preview_dialog.dart) plus the common
/// document/archive types a phone is likely to have a handler for.
const Map<String, String> _mimeByExt = {
  // images
  'png': 'image/png',
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
  'gif': 'image/gif',
  'webp': 'image/webp',
  'bmp': 'image/bmp',
  'heic': 'image/heic',
  'heif': 'image/heif',
  'svg': 'image/svg+xml',
  // video
  'mp4': 'video/mp4',
  'm4v': 'video/x-m4v',
  'mkv': 'video/x-matroska',
  'webm': 'video/webm',
  'mov': 'video/quicktime',
  'avi': 'video/x-msvideo',
  'mpg': 'video/mpeg',
  'mpeg': 'video/mpeg',
  'wmv': 'video/x-ms-wmv',
  '3gp': 'video/3gpp',
  // The rest of kVideoExts, so Android's chooser is offered a player rather
  // than every app on the device (`*/*`).
  'flv': 'video/x-flv',
  'ogv': 'video/ogg',
  '3g2': 'video/3gpp2',
  'm2ts': 'video/mp2t',
  'mts': 'video/mp2t',
  'm2t': 'video/mp2t',
  'vob': 'video/mpeg',
  'divx': 'video/x-msvideo',
  'asf': 'video/x-ms-asf',
  'f4v': 'video/mp4',
  'rm': 'application/vnd.rn-realmedia',
  'rmvb': 'application/vnd.rn-realmedia-vbr',
  'mxf': 'application/mxf',
  'mk3d': 'video/x-matroska',
  // audio
  'mp3': 'audio/mpeg',
  'flac': 'audio/flac',
  'wav': 'audio/wav',
  'ogg': 'audio/ogg',
  'opus': 'audio/opus',
  'm4a': 'audio/mp4',
  'aac': 'audio/aac',
  'wma': 'audio/x-ms-wma',
  'mka': 'audio/x-matroska',
  'oga': 'audio/ogg',
  'spx': 'audio/ogg',
  'm4b': 'audio/mp4',
  'aiff': 'audio/aiff',
  'aif': 'audio/aiff',
  'ape': 'audio/x-ape',
  'wv': 'audio/x-wavpack',
  'tta': 'audio/x-tta',
  'dsf': 'audio/x-dsf',
  'ac3': 'audio/ac3',
  'eac3': 'audio/eac3',
  'dts': 'audio/vnd.dts',
  // documents / text
  'pdf': 'application/pdf',
  'txt': 'text/plain',
  'log': 'text/plain',
  'md': 'text/markdown',
  'csv': 'text/csv',
  'json': 'application/json',
  'xml': 'application/xml',
  'yaml': 'application/x-yaml',
  'yml': 'application/x-yaml',
  'html': 'text/html',
  'htm': 'text/html',
  'doc': 'application/msword',
  'docx':
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  'xls': 'application/vnd.ms-excel',
  'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  'ppt': 'application/vnd.ms-powerpoint',
  'pptx':
      'application/vnd.openxmlformats-officedocument.presentationml.presentation',
  // archives
  'zip': 'application/zip',
  'gz': 'application/gzip',
  '7z': 'application/x-7z-compressed',
  'rar': 'application/vnd.rar',
  'tar': 'application/x-tar',
};

Future<Directory> _stageDir() async {
  Directory base;
  try {
    base = await getApplicationCacheDirectory();
  } catch (_) {
    base = await getTemporaryDirectory();
  }
  final dir = Directory('${base.path}/$_stageDirName');
  if (!await dir.exists()) await dir.create(recursive: true);
  return dir;
}

/// Deletes staged files older than [_stageTtl], never touching [keep] (the leaf
/// we are about to write). Best-effort: a file the receiving app still holds
/// open simply stays and is retried on the next hand-off.
Future<void> _pruneStage(Directory dir, {String? keep}) async {
  try {
    final cutoff = DateTime.now().subtract(_stageTtl);
    await for (final entity in dir.list()) {
      if (entity is! File) continue;
      final leaf = entity.uri.pathSegments.last;
      if (leaf == keep || leaf == '$keep.part') continue;
      try {
        if ((await entity.stat()).modified.isBefore(cutoff)) {
          await entity.delete();
        }
      } catch (_) {
        // Locked or already gone — skip it.
      }
    }
  } catch (_) {
    // Pruning is housekeeping; never let it block an open.
  }
}

Future<void> _quietDelete(File file) async {
  try {
    if (await file.exists()) await file.delete();
  } catch (_) {
    // Locked by a receiving app, or already gone.
  }
}

/// Strips path separators and characters Windows rejects, so a remote name can
/// never escape the staging dir or produce an unopenable file.
String _safeLeaf(String name) {
  final cleaned = name
      .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_')
      .replaceAll(RegExp(r'^\.+'), '')
      .trim();
  return cleaned.isEmpty ? 'file' : cleaned;
}

/// MIME types derived from the ending of a file name.
///
/// A browse listing asks rclone for no MIME type (on S3, swift and Oracle the
/// type would read object metadata again, a request per file), so the app
/// takes the type from the name instead. This also keeps Android's chooser and
/// the preview logic working for rows from such a listing.
library;

import 'package:airclone_rc/airclone_rc.dart';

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

/// The MIME type of [file], taking the ending of its name first and the
/// backend's value only when the name has no known extension. Empty for a
/// folder (matching what a listing's MimeType used to say for one).
String mimeTypeOf(RcloneFile file) {
  if (file.isDir) return '';
  return mimeForName(file.name, fallback: file.mimeType);
}

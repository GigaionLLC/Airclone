/// The words in a file list's Type column.
library;

import 'package:airclone_rc/airclone_rc.dart';

import 'set_aside.dart';

/// A plain name for what [file] is, such as "PDF document" or "File folder".
///
/// Goes by the extension, because that is what the user can see and what other
/// apps go by. Only a name without one falls back to the type the remote
/// reports. An unknown extension reads "XYZ file". Nothing is ever opened or
/// fetched to find out.
///
/// What a transfer that was cut off has left behind says so.
String fileTypeLabel(RcloneFile file) {
  if (leftoverLabel(file.name) case final left?) return left;
  if (file.isDir) return 'File folder';
  final ext = _extensionOf(file.name);
  if (ext != null) return _byExtension[ext] ?? '${ext.toUpperCase()} file';

  final mime = file.mimeType.toLowerCase().split(';').first.trim();
  final known = _byMimeType[mime];
  if (known != null) return known;
  if (mime.startsWith('image/')) return 'Image';
  if (mime.startsWith('video/')) return 'Video';
  if (mime.startsWith('audio/')) return 'Audio file';
  return 'File';
}

/// The lower-case extension, or null when [name] has none: no dot, only a
/// leading one (".profile"), a dot at the end, or text after the dot that is
/// clearly part of a sentence ("Notes v1. final draft").
String? _extensionOf(String name) {
  final dot = name.lastIndexOf('.');
  if (dot <= 0 || dot == name.length - 1) return null;
  final ext = name.substring(dot + 1).toLowerCase();
  if (ext.length > _longestExtension || ext.contains(RegExp(r'\s'))) {
    return null;
  }
  return ext;
}

const int _longestExtension = 16;

const Map<String, String> _byMimeType = {
  'application/pdf': 'PDF document',
  'application/zip': 'ZIP archive',
  'application/json': 'JSON file',
  'text/plain': 'Text document',
  'text/html': 'HTML document',
  'text/csv': 'CSV spreadsheet',
  'image/jpeg': 'JPEG image',
  'image/png': 'PNG image',
  'image/gif': 'GIF image',
};

const Map<String, String> _byExtension = {
  // Documents
  'pdf': 'PDF document',
  'txt': 'Text document',
  'log': 'Log file',
  'md': 'Markdown document',
  'markdown': 'Markdown document',
  'rtf': 'Rich text document',
  'doc': 'Word document',
  'docx': 'Word document',
  'docm': 'Word document with macros',
  'dotx': 'Word template',
  'odt': 'OpenDocument text',
  'pages': 'Pages document',
  'tex': 'LaTeX document',
  'epub': 'EPUB book',
  'mobi': 'Mobipocket book',
  'azw3': 'Kindle book',
  'djvu': 'DjVu document',
  'xps': 'XPS document',
  // Spreadsheets and data
  'xls': 'Excel spreadsheet',
  'xlsx': 'Excel spreadsheet',
  'xlsm': 'Excel spreadsheet with macros',
  'ods': 'OpenDocument spreadsheet',
  'numbers': 'Numbers spreadsheet',
  'csv': 'CSV spreadsheet',
  'tsv': 'TSV spreadsheet',
  'db': 'Database file',
  'sqlite': 'SQLite database',
  'mdb': 'Access database',
  'accdb': 'Access database',
  'sql': 'SQL script',
  // Presentations
  'ppt': 'PowerPoint presentation',
  'pptx': 'PowerPoint presentation',
  'ppsx': 'PowerPoint slide show',
  'odp': 'OpenDocument presentation',
  'key': 'Keynote presentation',
  // Images
  'jpg': 'JPEG image',
  'jpeg': 'JPEG image',
  'jfif': 'JPEG image',
  'png': 'PNG image',
  'gif': 'GIF image',
  'webp': 'WebP image',
  'bmp': 'BMP image',
  'heic': 'HEIC image',
  'heif': 'HEIF image',
  'avif': 'AVIF image',
  'jxl': 'JPEG XL image',
  'tif': 'TIFF image',
  'tiff': 'TIFF image',
  'svg': 'SVG image',
  'ico': 'Icon',
  'icns': 'Icon',
  'psd': 'Photoshop image',
  'ai': 'Illustrator drawing',
  'xcf': 'GIMP image',
  'raw': 'Raw photo',
  'dng': 'DNG raw photo',
  'cr2': 'Canon raw photo',
  'cr3': 'Canon raw photo',
  'nef': 'Nikon raw photo',
  'arw': 'Sony raw photo',
  'orf': 'Olympus raw photo',
  'rw2': 'Panasonic raw photo',
  'raf': 'Fujifilm raw photo',
  // Video
  'mp4': 'MP4 video',
  'm4v': 'MP4 video',
  'f4v': 'Flash video',
  'mov': 'QuickTime video',
  'mkv': 'Matroska video',
  'mk3d': 'Matroska 3D video',
  'webm': 'WebM video',
  'avi': 'AVI video',
  'divx': 'DivX video',
  'wmv': 'Windows Media video',
  'asf': 'Windows Media file',
  'flv': 'Flash video',
  'mpg': 'MPEG video',
  'mpeg': 'MPEG video',
  'ogv': 'Ogg video',
  '3gp': '3GP video',
  '3g2': '3GP video',
  'm2ts': 'AVCHD video',
  'mts': 'AVCHD video',
  'm2t': 'MPEG transport stream',
  'vob': 'DVD video',
  // Audio
  'mp3': 'MP3 audio',
  'flac': 'FLAC audio',
  'wav': 'WAV audio',
  'aac': 'AAC audio',
  'm4a': 'MPEG-4 audio',
  'm4b': 'Audiobook',
  'ogg': 'Ogg audio',
  'oga': 'Ogg audio',
  'opus': 'Opus audio',
  'spx': 'Speex audio',
  'wma': 'Windows Media audio',
  'mka': 'Matroska audio',
  'aif': 'AIFF audio',
  'aiff': 'AIFF audio',
  'ape': "Monkey's Audio",
  'wv': 'WavPack audio',
  'tta': 'True Audio',
  'dsf': 'DSD audio',
  'ac3': 'Dolby Digital audio',
  'dts': 'DTS audio',
  'mpc': 'Musepack audio',
  'mid': 'MIDI music',
  'midi': 'MIDI music',
  // Playlists and subtitles
  'm3u': 'Playlist',
  'm3u8': 'Playlist',
  'pls': 'Playlist',
  'mpd': 'Streaming manifest',
  'srt': 'Subtitles',
  'vtt': 'Subtitles',
  'ass': 'Subtitles',
  'ssa': 'Subtitles',
  // Archives and disk images
  'zip': 'ZIP archive',
  'rar': 'RAR archive',
  '7z': '7-Zip archive',
  'tar': 'TAR archive',
  'tgz': 'Compressed TAR archive',
  'gz': 'Gzip archive',
  'bz2': 'Bzip2 archive',
  'xz': 'XZ archive',
  'zst': 'Zstandard archive',
  'iso': 'Disc image',
  'img': 'Disk image',
  'dmg': 'macOS disk image',
  'vhd': 'Virtual hard disk',
  'vhdx': 'Virtual hard disk',
  'vmdk': 'Virtual hard disk',
  // Apps and installers
  'exe': 'Windows application',
  'msi': 'Windows installer',
  'msix': 'Windows app package',
  'dll': 'Windows library',
  'bat': 'Batch script',
  'cmd': 'Batch script',
  'ps1': 'PowerShell script',
  'lnk': 'Shortcut',
  'url': 'Internet shortcut',
  'app': 'macOS application',
  'pkg': 'Installer package',
  'deb': 'Debian package',
  'rpm': 'RPM package',
  'appimage': 'AppImage application',
  'apk': 'Android app',
  'aab': 'Android app bundle',
  'ipa': 'iOS app',
  'jar': 'Java application',
  // Source code and settings. `.ts` is TypeScript here as it is for the icon and
  // the preview, not a video stream.
  'dart': 'Dart source file',
  'js': 'JavaScript file',
  'mjs': 'JavaScript file',
  'ts': 'TypeScript file',
  'jsx': 'JavaScript file',
  'tsx': 'TypeScript file',
  'json': 'JSON file',
  'yaml': 'YAML file',
  'yml': 'YAML file',
  'toml': 'TOML file',
  'xml': 'XML file',
  'html': 'HTML document',
  'htm': 'HTML document',
  'css': 'CSS stylesheet',
  'go': 'Go source file',
  'py': 'Python script',
  'rb': 'Ruby script',
  'php': 'PHP script',
  'rs': 'Rust source file',
  'java': 'Java source file',
  'kt': 'Kotlin source file',
  'swift': 'Swift source file',
  'cs': 'C# source file',
  'c': 'C source file',
  'cpp': 'C++ source file',
  'h': 'C header file',
  'hpp': 'C++ header file',
  'sh': 'Shell script',
  'ipynb': 'Jupyter notebook',
  'ini': 'Settings file',
  'cfg': 'Settings file',
  'conf': 'Settings file',
  // Everything else people keep
  'ttf': 'TrueType font',
  'otf': 'OpenType font',
  'woff': 'Web font',
  'woff2': 'Web font',
  'eml': 'Email message',
  'msg': 'Outlook message',
  'pst': 'Outlook data file',
  'ics': 'Calendar file',
  'vcf': 'Contact card',
  'torrent': 'Torrent file',
  'bak': 'Backup file',
  'tmp': 'Temporary file',
  'part': 'Unfinished download',
  'partial': 'Unfinished download',
  'crdownload': 'Unfinished download',
  'stl': '3D model',
  'obj': '3D model',
  '3mf': '3D model',
  'dwg': 'AutoCAD drawing',
  'dxf': 'CAD drawing',
  'gpx': 'GPS track',
  'kml': 'Map places',
};

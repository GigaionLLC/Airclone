/// What the file manager of a Mac or of Linux has on its left side, as far as it
/// can be known by reading files. For Windows see `explorer_places.dart`.
///
/// Finder keeps its favorites in a file that macOS protects from other apps, so on
/// a Mac these are only the folders of iCloud Drive, OneDrive and the like.
/// Files, Nemo, Caja and Thunar share one list of bookmarks, and Dolphin has its
/// own.
library;

import 'explorer_places.dart' show ExplorerFolder;
export 'file_manager_places_io.dart'
    if (dart.library.js_interop) 'file_manager_places_web.dart';

/// The lines of GTK's `bookmarks`: `file:///home/me/My%20Music Tunes`.
List<ExplorerFolder> gtkBookmarks(String text) => [
  for (final line in text.split('\n'))
    if (line.trim() case final line when line.isNotEmpty)
      if (_pathOf(line.split(' ').first) case final path?)
        (
          name: line.contains(' ')
              ? line.substring(line.indexOf(' ') + 1).trim()
              : _last(path),
          path: path,
          program: null,
        ),
];

/// The places a user added to Dolphin, from its `user-places.xbel`. Not those it
/// has by itself, nor hidden ones.
List<ExplorerFolder> dolphinPlaces(String xml) => [
  for (final m in RegExp(
    r'<bookmark\s[^>]*?href="([^"]*)"[^>]*>(.*?)</bookmark>',
    dotAll: true,
  ).allMatches(xml))
    if (!RegExp(r'<(isSystemItem|IsHidden)>\s*true\s*<').hasMatch(m.group(2)!))
      if (_pathOf(_plain(m.group(1)!)) case final path?)
        (
          name: switch (RegExp(
            '<title>([^<]*)</title>',
          ).firstMatch(m.group(2)!)?.group(1)?.trim()) {
            final title? when title.isNotEmpty => _plain(title),
            _ => _last(path),
          },
          path: path,
          program: null,
        ),
];

/// The names in `~/Library/CloudStorage`, such as `GoogleDrive-me@example.com`,
/// as Finder shows them. With the account only where there are two of one kind.
List<ExplorerFolder> macCloudFolders(String folder, List<String> names) {
  String program(String name) => name
      .split('-')
      .first
      .replaceAllMapped(
        // ProtonDrive, but not OneDrive or pCloud.
        RegExp(r'^(Google|Proton|Synology|Creative|Adobe)(?=[A-Z])'),
        (m) => '${m[1]} ',
      );
  final shown = [
    for (final n in names)
      if (!n.startsWith('.')) n,
  ]..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  final kinds = [for (final n in shown) program(n)];
  return [
    for (final (i, n) in shown.indexed)
      (
        name: kinds.where((k) => k == kinds[i]).length > 1 && n.contains('-')
            ? '${kinds[i]} - ${n.substring(n.indexOf('-') + 1)}'
            : kinds[i],
        path: '$folder/$n',
        program: kinds[i],
      ),
  ];
}

/// Null for what is no folder of this computer.
String? _pathOf(String uri) {
  if (!uri.startsWith('file:///')) return null;
  try {
    final path = Uri.decodeComponent(uri.substring('file://'.length));
    return path.contains('\x00') ? null : path;
  } catch (_) {
    return null;
  }
}

String _last(String path) =>
    path.split('/').lastWhere((p) => p.isNotEmpty, orElse: () => '/');

String _plain(String xml) => xml
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&apos;', "'")
    .replaceAll('&amp;', '&');

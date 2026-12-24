/// Reads the files for `file_manager_places.dart`. It never writes one.
library;

import 'dart:io';

import 'explorer_places.dart' show ExplorerFolder;
import 'file_manager_places.dart';

List<ExplorerFolder> macFinderFolders(String home) {
  const drive = 'Library/Mobile Documents/com~apple~CloudDocs';
  final storage = Directory('$home/Library/CloudStorage');
  return [
    if (Directory('$home/$drive').existsSync())
      (name: 'iCloud Drive', path: '$home/$drive', program: 'iCloud Drive'),
    ...macCloudFolders(storage.path, [
      for (final e in _in(storage))
        if (e is Directory) e.path.split('/').last,
    ]),
  ];
}

List<FileSystemEntity> _in(Directory folder) {
  try {
    return folder.listSync(followLinks: false);
  } catch (_) {
    return const [];
  }
}

List<ExplorerFolder> linuxFileManagerFolders(Map<String, String> env) {
  final home = env['HOME'] ?? '';
  // In a Flatpak the usual variable leads to a folder of its own.
  String? dir(String name) => [
    env['HOST_$name'],
    if (!env.containsKey('FLATPAK_ID')) env[name],
  ].where((d) => d != null && d.startsWith('/')).firstOrNull;
  final config = dir('XDG_CONFIG_HOME') ?? '$home/.config';
  final data = dir('XDG_DATA_HOME') ?? '$home/.local/share';
  final seen = <String>{};
  return [
    for (final f in [
      ...gtkBookmarks(_read('$config/gtk-3.0/bookmarks')),
      ...dolphinPlaces(_read('$data/user-places.xbel')),
    ])
      if (seen.add(f.path) && Directory(f.path).existsSync()) f,
  ];
}

String _read(String path) {
  try {
    return File(path).readAsStringSync();
  } catch (_) {
    return '';
  }
}

/// The user's own folders, by the names of `LocalKind`.
Map<String, String> homeFolders(String home) => {
  'home': home,
  'desktop': '$home/Desktop',
  'documents': '$home/Documents',
  'downloads': '$home/Downloads',
  'pictures': '$home/Pictures',
  'videos': Platform.isMacOS ? '$home/Movies' : '$home/Videos',
  'music': '$home/Music',
};

import 'dart:io';

import '../state/other_programs/server_list.dart';
import 'registry_read_io.dart';

const _winScpKey = r'Software\Martin Prikryl\WinSCP 2\Sessions';

/// The lists of the programs that are on this computer and have a server in them.
/// It only reads. [environment] says where the folders of the user are.
List<ServerList> otherProgramLists(Map<String, String> environment) {
  final windows = Platform.isWindows;
  final home = environment[windows ? 'USERPROFILE' : 'HOME'] ?? '';
  final data = environment['APPDATA'] ?? '';
  if ((windows ? data : home).isEmpty) return const [];
  final config = environment['XDG_CONFIG_HOME'] ?? '$home/.config';
  return [
    ?_first(
      windows
          ? ['$data\\FileZilla\\sitemanager.xml']
          : [
              '$config/filezilla/sitemanager.xml',
              '$home/.filezilla/sitemanager.xml',
            ],
    ),
    if (windows) ?_first(['$data\\WinSCP.ini']) ?? _winScpOfRegistry(),
    if (windows)
      ?_bookmarks('$data\\Cyberduck\\Bookmarks')
    else if (Platform.isMacOS)
      ?_bookmarks(
            '$home/Library/Group Containers/G69SCX94XU.duck/Library/'
            'Application Support/duck/Bookmarks',
          ) ??
          _bookmarks('$home/Library/Application Support/Cyberduck/Bookmarks'),
  ];
}

ServerList? _first(List<String> paths) {
  for (final path in paths) {
    if (_read([File(path)]) case final list?) return list;
  }
  return null;
}

ServerList? _bookmarks(String folder) {
  try {
    return _read([
      for (final f in Directory(folder).listSync())
        if (f is File && f.path.toLowerCase().endsWith('.duck')) f,
    ]);
  } on FileSystemException {
    return null;
  }
}

ServerList? _read(List<File> files) {
  try {
    return _orNull(
      readServerLists([for (final f in files) f.readAsBytesSync()]),
    );
  } on FileSystemException {
    return null;
  }
}

ServerList? _winScpOfRegistry() => _orNull(
  readWinScp({
    for (final name in registryKeys(registryCurrentUser, _winScpKey))
      name: {
        for (final value in winScpTexts)
          value: ?registryText(
            registryCurrentUser,
            '$_winScpKey\\$name',
            value,
          ),
        for (final value in winScpNumbers)
          if (registryNumber(registryCurrentUser, '$_winScpKey\\$name', value)
              case final n?)
            value: '$n',
      },
  }),
);

/// Without a server in it there is nothing to offer.
ServerList? _orNull(ServerList? list) =>
    list == null || list.servers.isEmpty ? null : list;

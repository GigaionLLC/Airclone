/// A browser has no file manager; see `file_manager_places.dart`.
library;

import 'explorer_places.dart' show ExplorerFolder;

List<ExplorerFolder> macFinderFolders(String home) => const [];

List<ExplorerFolder> linuxFileManagerFolders(Map<String, String> env) =>
    const [];

Map<String, String> homeFolders(String home) => const {};

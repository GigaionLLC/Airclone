/// A browser has no Windows Explorer; see `explorer_places.dart`.
library;

typedef ExplorerFolder = ({String name, String path, String? program});

List<ExplorerFolder> windowsExplorerFolders([Object? _]) => const [];

Map<String, String> windowsKnownFolders([Object? _]) => const {};

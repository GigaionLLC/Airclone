import 'package:flutter/material.dart';

import '../state/local_locations.dart';

/// Icon for a local location kind — shared by the destination picker and the
/// places lists so the same place never wears two different icons.
IconData localKindIcon(LocalKind kind) => switch (kind) {
  LocalKind.home => Icons.home_outlined,
  LocalKind.desktop => Icons.desktop_windows_outlined,
  LocalKind.documents => Icons.description_outlined,
  LocalKind.downloads => Icons.download_outlined,
  LocalKind.pictures => Icons.image_outlined,
  LocalKind.videos => Icons.movie_outlined,
  LocalKind.music => Icons.library_music_outlined,
  LocalKind.drive => Icons.storage_outlined,
  LocalKind.root => Icons.computer_outlined,
  LocalKind.folder => Icons.folder_outlined,
  LocalKind.device => Icons.smartphone_outlined,
};

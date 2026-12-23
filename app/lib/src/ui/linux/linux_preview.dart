import '../commands/app_commands.dart';
import '../commands/file_actions.dart';
import 'linux_properties.dart';

/// Looks at what [s] is about: Space, and Preview in the menus. For `linuxSpec`,
/// which every command for it goes through.
///
/// Stand-in: the preview of the other layouts for a file, and the properties of
/// a folder or several items.
void showLinuxPreview(CommandScope s) {
  final file = s.oneFile;
  if (file == null) return showLinuxProperties(s);
  previewEntry(s.context, s.state, file, ref: s.ref, index: s.pane);
}

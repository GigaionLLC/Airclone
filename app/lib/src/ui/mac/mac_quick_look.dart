import '../commands/app_commands.dart';
import '../commands/file_actions.dart';
import 'mac_info.dart';

/// Looks at what [s] is about: Space, and Quick Look in the menus. For
/// `macSpec`, which every command for it goes through.
///
/// Stand-in: the preview of the other layouts for a file, and the details for a
/// folder or several items.
void showMacQuickLook(CommandScope s) {
  final file = s.oneFile;
  if (file == null) return showMacInfo(s);
  previewEntry(s.context, s.state, file, ref: s.ref, index: s.pane);
}

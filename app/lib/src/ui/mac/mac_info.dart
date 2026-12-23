import '../commands/app_commands.dart';

/// Get Info for what [s] is about: the selection, the entry that was clicked, a
/// place, or the open folder. For `macSpec`.
///
/// Stand-in: the details pane, which is about the selection.
void showMacInfo(CommandScope s) => AppCommands.properties.call(s);

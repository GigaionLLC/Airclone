import '../commands/app_commands.dart';

/// The properties of what [s] is about: the selection, the entry that was
/// clicked, a place, or the open folder. For `linuxSpec`.
///
/// Stand-in: the details pane, which is about the selection.
void showLinuxProperties(CommandScope s) => AppCommands.properties.call(s);

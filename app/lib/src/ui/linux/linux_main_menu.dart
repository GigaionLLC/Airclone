import '../commands/app_commands.dart';

/// What is in the main menu, in order. Split is not: its button is always in
/// sight, and with one row more the settings fall off a window 700 high. Encrypting a
/// remote is for the same reason only under New.
final linuxMainMenu = <List<AppCommand>>[
  [AppCommands.newTab, MoreCommands.tabOverview, AppCommands.reopenTab],
  [AppCommands.addRemote, AppCommands.quickConnect, AppCommands.addLocation],
  [
    AppCommands.networkStream,
    AppCommands.console,
    AppCommands.consoleTab,
    AppCommands.openTerminalHere,
    AppCommands.mount,
    AppCommands.serve,
  ],
  [
    AppCommands.showTransfers,
    AppCommands.savedTasks,
    AppCommands.backupWizard,
    AppCommands.bandwidth,
  ],
  [AppCommands.navPane, AppCommands.palette],
  [AppCommands.settings, AppCommands.keyboardHelp],
];

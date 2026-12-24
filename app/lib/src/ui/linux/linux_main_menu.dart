import '../commands/app_commands.dart';

/// What is in the main menu, in order.
final linuxMainMenu = <List<AppCommand>>[
  [AppCommands.newTab, MoreCommands.tabOverview, AppCommands.reopenTab],
  [AppCommands.addRemote, AppCommands.encryptRemote, AppCommands.addLocation],
  [
    AppCommands.networkStream,
    AppCommands.console,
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
  [AppCommands.splitView, AppCommands.navPane, AppCommands.palette],
  [AppCommands.settings, AppCommands.keyboardHelp],
];

import 'package:flutter/widgets.dart' show MediaQuery;

import '../../state/device_form.dart';
import '../commands/app_commands.dart';
import '../commands/touch_commands.dart';
import 'linux_fit.dart';

bool _narrow(CommandScope s) => LinuxFit.of(
  MediaQuery.sizeOf(s.context),
  s.ref.read(deviceFormProvider),
).isNarrow;

/// The two ways to have a console, where there is room for the first.
final _console = AppCommand(
  id: AppCommands.console.id,
  label: AppCommands.console.label,
  icon: AppCommands.console.icon,
  mark: AppCommands.console.mark,
  isOn: AppCommands.console.isOn,
  detail: AppCommands.console.detail,
  blocked: AppCommands.console.blocked,
  applies: (s) => !_narrow(s) && AppCommands.console.applies(s),
  run: AppCommands.console.run,
);
final _consoleTab = AppCommand(
  id: AppCommands.consoleTab.id,
  label: AppCommands.consoleTab.label,
  icon: AppCommands.consoleTab.icon,
  applies: (s) => !_narrow(s) && AppCommands.consoleTab.applies(s),
  run: AppCommands.consoleTab.run,
);

/// What is in the main menu, in order. Split is not: its button is always in
/// sight, and with one row more the settings fall off a window 700 high.
final linuxMainMenu = <List<AppCommand>>[
  [AppCommands.newTab, MoreCommands.tabOverview, AppCommands.reopenTab],
  [AppCommands.addRemote, AppCommands.encryptRemote, AppCommands.addLocation],
  [
    AppCommands.networkStream,
    _console,
    _consoleTab,
    TouchCommands.consoleWhen(_narrow),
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

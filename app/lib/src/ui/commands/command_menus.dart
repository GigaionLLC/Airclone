/// Which commands each menu shows, and in what order.
library;

import 'app_commands.dart';

/// The menus, as ordered groups of commands. Pass them through [menuGroups].
abstract final class CommandMenus {
  /// The command bar between New and "See more".
  static final bar = [
    [
      AppCommands.cut,
      AppCommands.copy,
      AppCommands.paste,
      AppCommands.rename,
      AppCommands.share,
      AppCommands.delete,
    ],
    [AppCommands.copyToOther, AppCommands.moveToOther],
    [AppCommands.sort, AppCommands.view],
    [AppCommands.transfer],
  ];

  /// "See more", after what did not fit on the bar.
  static final overflow = [
    [AppCommands.undo],
    [
      AppCommands.selectAll,
      AppCommands.selectNone,
      AppCommands.invertSelection,
    ],
    [
      AppCommands.pin,
      AppCommands.copyPath,
      AppCommands.openTerminalHere,
      AppCommands.properties,
    ],
    [AppCommands.download, AppCommands.extractHere, AppCommands.extractTo],
    [
      AppCommands.folderSize,
      AppCommands.calculateFolderSizes,
      AppCommands.storageBreakdown,
      AppCommands.findDuplicates,
      AppCommands.emptyTrash,
    ],
    [
      AppCommands.networkStream,
      AppCommands.console,
      AppCommands.consoleTab,
      AppCommands.mount,
      AppCommands.serve,
    ],
    [
      AppCommands.splitOrientation,
      AppCommands.savedTasks,
      AppCommands.backupWizard,
      AppCommands.bandwidth,
      AppCommands.showTransfers,
    ],
    [AppCommands.palette, AppCommands.keyboardHelp, AppCommands.settings],
  ];

  /// The row of buttons at the top of [item].
  static final itemStrip = [
    [
      AppCommands.cut,
      AppCommands.copy,
      AppCommands.pasteInto,
      AppCommands.rename,
      AppCommands.share,
      AppCommands.delete,
    ],
  ];

  /// Right-click on one or more entries.
  static final item = [
    [
      AppCommands.showInFolder,
      AppCommands.open,
      AppCommands.openFile,
      AppCommands.preview,
      AppCommands.openWith,
      AppCommands.openExternal,
      AppCommands.openNewTab,
      AppCommands.openOtherPane,
      AppCommands.pin,
    ],
    [
      AppCommands.copyToOther,
      AppCommands.moveToOther,
      AppCommands.transfer,
      AppCommands.download,
    ],
    [
      AppCommands.compress,
      AppCommands.extractHere,
      AppCommands.extractTo,
      AppCommands.listArchive,
    ],
    [
      AppCommands.reveal,
      AppCommands.copyPath,
      AppCommands.publicLink,
      AppCommands.checksums,
      AppCommands.showThumbnail,
      AppCommands.properties,
      AppCommands.calculateFolder,
    ],
    [AppCommands.openTerminal],
  ];

  /// Right-click on empty space in a folder.
  static final folder = [
    [
      AppCommands.view,
      AppCommands.sort,
      AppCommands.groupBy,
      AppCommands.refresh,
    ],
    [AppCommands.paste, AppCommands.undo],
    [AppCommands.newMenu],
    [AppCommands.calculateFolderSizes],
    [AppCommands.transfer],
    [AppCommands.pin, AppCommands.copyPath, AppCommands.properties],
    [AppCommands.openTerminal],
  ];

  /// Right-click on a drive, a remote, a location or a pin.
  static final place = [
    [
      AppCommands.open,
      AppCommands.openNewTab,
      AppCommands.openOtherPane,
      AppCommands.pin,
    ],
    [AppCommands.pasteInto, AppCommands.setSyncSource, AppCommands.syncToHere],
    [AppCommands.saveQuick, AppCommands.disconnectQuick],
    [
      AppCommands.testRemote,
      AppCommands.editRemote,
      AppCommands.signInAgain,
      AppCommands.duplicateRemote,
      AppCommands.mount,
      AppCommands.serve,
    ],
    [AppCommands.thumbnails],
    [AppCommands.copyPath, AppCommands.openTerminal],
    [AppCommands.removeLocation, AppCommands.deleteRemote],
  ];

  /// Right-click on a tab.
  static final tab = [
    [
      AppCommands.newTab,
      AppCommands.splitView,
      AppCommands.splitOrientation,
      AppCommands.duplicateTab,
    ],
    [
      AppCommands.closeTab,
      AppCommands.closeOtherTabs,
      AppCommands.closeTabsRight,
    ],
    [AppCommands.reopenTab],
  ];
}

/// What the sheets of the compact form hold: the shared commands, put in the
/// order one looks for them on a phone.
library;

import 'package:flutter/foundation.dart' show setEquals;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../../state/clipboard_controller.dart';
import '../../state/jobs_controller.dart';
import '../commands/app_commands.dart';
import '../commands/command_menus.dart';
import '../scan_from_desktop_sheet.dart';
import '../settings_screen.dart' show SettingsContent;
import '../theme/tokens.dart';
import 'explorer_menu_commands.dart' show explorerOpening;
import 'explorer_style.dart';

typedef ExplorerCommandGroups = List<List<AppCommand>>;

/// Pass the groups through `explorerMenuRows`, which leaves out what does not
/// apply.
abstract final class ExplorerCompactCommands {
  // -- Commands that work a little differently here ---------------------------

  /// Takes remotes over from a computer that shows them as a QR code.
  static final importQr = AppCommand(
    id: 'importQr',
    label: (_) => 'Import with a QR code…',
    icon: (_) => FluentIcons.qr_code_20_regular,
    run: (s) => showScanFromDesktopSheet(s.context),
  );

  /// The shared one is for desktops only, where the console has more use.
  static final console = AppCommand(
    id: AppCommands.console.id,
    label: AppCommands.console.label,
    icon: AppCommands.console.icon,
    applies: (s) => s.advanced,
    run: (s) => AppCommands.console.run!(s),
  );

  /// A page of its own: a dialog leaves too little of a phone's width.
  static final settings = AppCommand(
    id: AppCommands.settings.id,
    label: AppCommands.settings.label,
    icon: AppCommands.settings.icon,
    run: (s) => Navigator.of(
      s.context,
    ).push<void>(MaterialPageRoute(builder: (_) => const _SettingsPage())),
  );

  /// Also says how many are left out here: a phone has no status bar for that.
  static final hiddenItems = AppCommand(
    id: AppCommands.hiddenItems.id,
    label: (s) {
      final n = s.state.leftOutIn(s.state.path);
      final name = AppCommands.hiddenItems.label(s);
      return n == 0 ? name : '$name ($n not shown)';
    },
    icon: AppCommands.hiddenItems.icon,
    mark: AppCommands.hiddenItems.mark,
    part: AppCommands.hiddenItems.part,
    applies: AppCommands.hiddenItems.applies,
    isOn: AppCommands.hiddenItems.isOn,
    run: AppCommands.hiddenItems.run,
  );

  static final cut = _staging(AppCommands.cut, 'Cut');
  static final copy = _staging(AppCommands.copy, 'Copied');

  /// Ends the selection, which has done its work, and says what comes next:
  /// there is no paste button in sight.
  static AppCommand _staging(AppCommand base, String did) => AppCommand(
    id: base.id,
    label: base.label,
    icon: base.icon,
    blocked: base.blocked,
    run: (s) {
      final n = _items(s);
      base.run!(s);
      s.controller.clearSelection();
      _say(s, '$did $n. Open a folder, then press New and Paste.');
    },
  );

  static String _items(CommandScope s) =>
      s.files.length == 1 ? '1 item' : '${s.files.length} items';

  static void _say(CommandScope s, String text) =>
      ScaffoldMessenger.maybeOf(s.context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(text)));

  /// The places of [to], which is "Copy to" or "Move to". Once one is chosen
  /// and the transfer is there, the selection ends: it has done its work, and
  /// it hides the button that shows the transfers.
  static ExplorerCommandGroups send(CommandScope s, AppCommand to) => [
    for (final group in to.children!(s))
      [for (final c in group) _sending(c, move: to == AppCommands.moveTo)],
  ];

  static AppCommand _sending(AppCommand base, {required bool move}) =>
      AppCommand(
        id: base.id,
        label: base.label,
        icon: base.icon,
        detail: base.detail,
        blocked: base.blocked,
        run: (s) async {
          final n = _items(s);
          final ctrl = s.controller;
          final tab = ctrl.currentTab;
          final picked = s.state.selected;
          final last = s.ref.read(jobsControllerProvider).lastOrNull?.id;
          var started = false;
          final jobs = ProviderScope.containerOf(s.context).listen(
            jobsControllerProvider,
            (_, all) {
              final job = all.lastOrNull;
              if (started || job == null || job.id == last) return;
              started = true;
              if (identical(ctrl.currentTab, tab) &&
                  setEquals(
                    s.ref.read(paneProvider(s.pane)).selected,
                    picked,
                  )) {
                ctrl.clearSelection();
              }
              // The one before the last / or : is the folder.
              final to = job.dest.replaceFirst(RegExp(r'[/:][^/:]*$'), '');
              _say(s, '${move ? 'Moving' : 'Copying'} $n to $to.');
            },
          );
          try {
            await base.run!(s);
          } finally {
            jobs.close();
          }
        },
      );

  // -- The sheets --------------------------------------------------------------

  static ExplorerCommandGroups create(CommandScope s) => [
    if (s.remote != null) ...[
      if (s.ref.read(clipboardControllerProvider).isNotEmpty)
        [AppCommands.paste],
      [AppCommands.newFolder, AppCommands.uploadFile, AppCommands.uploadUrl],
    ],
    [AppCommands.networkStream],
    remotes,
  ];

  static final remotes = [
    AppCommands.addRemote,
    AppCommands.encryptRemote,
    importQr,
    AppCommands.addLocation,
  ];

  static final ExplorerCommandGroups sort = [
    [
      AppCommands.sortName,
      AppCommands.sortModified,
      AppCommands.sortType,
      AppCommands.sortSize,
    ],
    [AppCommands.sortAscending, AppCommands.sortDescending],
    [AppCommands.groupBy],
  ];

  static ExplorerCommandGroups view(CommandScope s, {required bool touch}) => [
    [
      for (final v in AppCommands.views)
        // The tree needs a mouse; a pane on a phone refuses it.
        if (v != AppCommands.viewTree || !touch) v,
    ],
    [for (final group in AppCommands.thumbnails.children!(s)) ...group],
    [
      AppCommands.extensions,
      hiddenItems,
      if (!touch) ...[AppCommands.compactView, AppCommands.checkBoxes],
    ],
    // Only to undo one that was made in a larger window.
    if (s.split) [AppCommands.splitView],
  ];

  /// The buttons over [more].
  static List<AppCommand> moreStrip(CommandScope s) => [
    if (s.files.isNotEmpty) ...[
      cut,
      copy,
      AppCommands.rename,
      AppCommands.properties,
    ] else if (s.remote != null) ...[
      AppCommands.refresh,
      AppCommands.selectAll,
      AppCommands.properties,
      settings,
    ],
  ];

  /// "More": about the selection when there is one, or else about the folder
  /// and the app.
  static ExplorerCommandGroups more(CommandScope s, {required bool touch}) =>
      s.files.isNotEmpty
      ? [
          [
            AppCommands.selectAll,
            AppCommands.selectNone,
            AppCommands.invertSelection,
          ],
          ..._item(s),
        ]
      : [
          if (s.place != null) ...place(s),
          if (s.remote != null) ...[
            [
              AppCommands.searchSubfolders,
              AppCommands.paste,
              AppCommands.pin,
              AppCommands.copyPath,
            ],
            [
              AppCommands.sync,
              AppCommands.setSyncSource,
              AppCommands.syncToHere,
              AppCommands.compare,
            ],
            [
              AppCommands.folderSize,
              AppCommands.storageBreakdown,
              AppCommands.findDuplicates,
              AppCommands.emptyTrash,
            ],
          ],
          [
            AppCommands.savedTasks,
            AppCommands.backupWizard,
            AppCommands.bandwidth,
          ],
          [console, AppCommands.mount, AppCommands.serve],
          [
            AppCommands.palette,
            if (!touch) AppCommands.keyboardHelp,
            if (s.remote == null) settings,
          ],
        ];

  /// The buttons over [item].
  static final itemStrip = [
    cut,
    copy,
    AppCommands.rename,
    AppCommands.share,
    AppCommands.delete,
  ];

  /// The menu of one entry, such as a search result.
  static ExplorerCommandGroups item(CommandScope s) => [
    [AppCommands.pasteInto, AppCommands.copyTo, AppCommands.moveTo],
    ..._item(s),
  ];

  /// The menu of an entry without what the command bar has already.
  static ExplorerCommandGroups _item(CommandScope s) => _alone(s, [
    for (final group in explorerOpening(s, CommandMenus.item))
      [
        for (final c in group)
          if (c == AppCommands.transfer) ...[
            AppCommands.pasteInto,
            AppCommands.sync,
            AppCommands.setSyncSource,
            AppCommands.syncToHere,
          ] else
            c,
      ],
  ]);

  /// The menu of a place on This PC or in the navigation pane.
  static ExplorerCommandGroups place(CommandScope s) =>
      _alone(s, CommandMenus.place);

  /// [groups] without the other pane while there is none, as there is no room
  /// here to open one.
  static ExplorerCommandGroups _alone(
    CommandScope s,
    ExplorerCommandGroups groups,
  ) => [
    for (final group in groups)
      [
        for (final c in group)
          if (c != AppCommands.openOtherPane || s.split) c,
      ],
  ];
}

class _SettingsPage extends StatelessWidget {
  const _SettingsPage();

  @override
  Widget build(BuildContext context) {
    final s = ExplorerStyle.of(context);
    return Scaffold(
      backgroundColor: s.content,
      appBar: AppBar(
        // What is below has the title.
        backgroundColor: s.chrome,
        foregroundColor: s.c.text,
        scrolledUnderElevation: 0,
      ),
      body: const SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.all(Space.x4),
          child: SettingsContent(embedded: true),
        ),
      ),
    );
  }
}

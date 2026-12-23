/// What the menus of the television form have in them, from the same list of
/// commands as every other form.
///
/// Left out on purpose, because a remote control has no use for them:
///  * Navigation pane, because the rail is always there, and Settings and
///    Transfers, which are on it;
///  * the command palette and the list of keyboard shortcuts;
///  * starting a split view, for which there is no room. One that came from
///    elsewhere can still be put together again;
///  * the views that look like one of the two there are here;
///  * grouping, compact view and check boxes, which are for rows under a mouse,
///    and file name extensions, which only a rename would need.
library;

import 'package:airclone_rc/airclone_rc.dart' show RcloneFile;
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/explorer_view.dart';
import '../../state/window_tabs.dart';
import '../commands/app_commands.dart';
import '../commands/command_menus.dart';
import '../commands/entry_target.dart';
import '../layout_kit/menu.dart';
import '../layout_kit/menu_panel.dart';
import '../layout_kit/places.dart';
import 'explorer_compact_commands.dart';
import 'explorer_menu_commands.dart';
import 'explorer_tv_menu.dart';

const _line = KitMenuSeparator();

/// Whether the files are shown as pictures rather than as rows.
bool explorerTvPictures(ExplorerView view) => switch (view) {
  ExplorerView.extraLarge ||
  ExplorerView.large ||
  ExplorerView.medium ||
  ExplorerView.small ||
  ExplorerView.gallery => true,
  _ => false,
};

KitMenuItem _more(
  String label,
  IconData icon,
  List<KitMenuEntry> Function() rows,
) => KitMenuItem(label: label, icon: icon, children: rows);

/// What can be done here, apart from the selection: the folder, how it is shown,
/// the tabs and the tools.
List<KitMenuEntry> explorerTvFolderRows(
  BuildContext context,
  WidgetRef ref, {
  VoidCallback? onSearch,
}) {
  final s = CommandScope(context, ref, background: true);
  List<KitMenuEntry> rows(List<List<AppCommand>> groups) =>
      explorerMenuRows(s, groups);
  final folder = s.remote != null && !s.state.activeIsConsole;
  return [
    ...rows([
      [AppCommands.paste],
    ]),
    if (onSearch != null)
      KitMenuItem(
        label: AppCommands.search.label(s),
        icon: FluentIcons.search_20_regular,
        onSelected: onSearch,
      ),
    ...rows([
      [AppCommands.newMenu],
    ]),
    if (folder) ...[
      _more('View', FluentIcons.grid_20_regular, () => _viewRows(s)),
      ...rows([
        [AppCommands.sort, AppCommands.refresh],
      ]),
    ],
    _line,
    ...rows([
      [AppCommands.up, AppCommands.forward],
      [AppCommands.pin, AppCommands.properties, AppCommands.copyPath],
      [AppCommands.selectAll, AppCommands.invertSelection],
      [AppCommands.sync, AppCommands.setSyncSource, AppCommands.syncToHere],
    ]),
    _line,
    _more(
      s.tabs.tabs.length < 2 ? 'Tabs' : 'Tabs: ${s.tabs.tabs.length} open',
      FluentIcons.tab_desktop_20_regular,
      () => _tabRows(s),
    ),
    if (s.split)
      ...rows([
        [AppCommands.splitView, AppCommands.compare],
      ]),
    _line,
    ...rows([
      [
        AppCommands.folderSize,
        AppCommands.storageBreakdown,
        AppCommands.findDuplicates,
        AppCommands.emptyTrash,
      ],
      [
        AppCommands.networkStream,
        // The shared one is for desktops only.
        ExplorerCompactCommands.console,
        AppCommands.mount,
        AppCommands.serve,
      ],
      [AppCommands.savedTasks, AppCommands.backupWizard, AppCommands.bandwidth],
    ]),
  ];
}

List<KitMenuEntry> _viewRows(CommandScope s) {
  final views = s.ref.read(explorerViewProvider.notifier);
  final pictures = explorerTvPictures(views.viewOf(s.state));
  return [
    for (final (label, view, on) in [
      ('Rows', ExplorerView.details, !pictures),
      ('Pictures', ExplorerView.large, pictures),
    ])
      KitMenuItem(
        label: label,
        mark: CommandMark.radio,
        on: on,
        onSelected: () => views.choose(s.pane, view),
      ),
    _line,
    ...explorerMenuRows(s, AppCommands.thumbnails.children!(s)),
    _line,
    ...explorerMenuRows(s, [
      [AppCommands.hiddenItems],
    ]),
  ];
}

List<KitMenuEntry> _tabRows(CommandScope s) => [
  for (final (i, tab) in s.tabs.tabs.indexed)
    KitMenuItem(
      label: tab.label,
      mark: CommandMark.radio,
      on: i == s.tabs.current,
      onSelected: () => s.ref.read(windowTabsProvider.notifier).select(tab.id),
    ),
  _line,
  ...explorerMenuRows(s, CommandMenus.tab),
];

/// The menu of an entry of [pane], or without [clicked] of the selection.
/// [onDetails] shows what the entry is; [onSelect] starts or changes a
/// selection.
Future<void> showExplorerTvItemMenu(
  BuildContext context,
  WidgetRef ref, {
  required int pane,
  required EntryLoc? clicked,
  required VoidCallback onDetails,
  required VoidCallback? onSelect,
  required VoidCallback onSearch,
}) {
  final s = CommandScope(context, ref, pane: pane, clicked: clicked);
  final many = s.files.length != 1;
  final RcloneFile? one = many ? null : s.files.single;
  final selected =
      clicked != null &&
      s.state.isSelected(clicked.file.name) &&
      onSelect != null;
  return showExplorerTvMenu(
    context,
    title: one?.name ?? '${s.files.length} items',
    rows: [
      ...explorerMenuRows(s, [
        [
          AppCommands.open,
          AppCommands.openFile,
          AppCommands.openExternal,
          AppCommands.showInFolder,
        ],
        [
          AppCommands.copyTo,
          AppCommands.moveTo,
          if (s.split) ...[AppCommands.copyToOther, AppCommands.moveToOther],
        ],
        [
          AppCommands.copy,
          AppCommands.cut,
          AppCommands.pasteInto,
          AppCommands.rename,
          AppCommands.delete,
        ],
      ]),
      _line,
      if (onSelect != null && clicked != null)
        KitMenuItem(
          label: selected ? 'Unselect' : 'Select',
          icon: FluentIcons.checkbox_checked_20_regular,
          onSelected: onSelect,
        ),
      if (!many)
        KitMenuItem(
          label: AppCommands.properties.label(s),
          icon: FluentIcons.info_20_regular,
          onSelected: onDetails,
        ),
      ...explorerMenuRows(s, [
        [AppCommands.openNewTab, AppCommands.pin],
        [
          // Where both lead to the same link, once is enough.
          if (!AppCommands.publicLink.applies(s)) AppCommands.share,
          AppCommands.publicLink,
          AppCommands.checksums,
          AppCommands.showThumbnail,
          AppCommands.copyPath,
          AppCommands.reveal,
        ],
        [
          AppCommands.download,
          AppCommands.compress,
          AppCommands.extractHere,
          AppCommands.extractTo,
          AppCommands.listArchive,
          AppCommands.sync,
          AppCommands.setSyncSource,
          AppCommands.syncToHere,
        ],
      ]),
      _line,
      // From the middle of a long folder the buttons above it are far away.
      _more(
        'This folder',
        FluentIcons.folder_20_regular,
        () => explorerTvFolderRows(context, ref, onSearch: onSearch),
      ),
    ],
  );
}

/// The menu of a tile of This PC or a place on the rail.
Future<void> showExplorerTvPlaceMenu(
  BuildContext context,
  WidgetRef ref,
  KitPlace place,
) => showExplorerTvMenu(
  context,
  title: place.label,
  rows: explorerMenuRows(
    CommandScope(context, ref, place: explorerCommandPlace(place)),
    CommandMenus.place,
  ),
);

/// What the menus of the television form have in them, from the same list of
/// commands as every other form.
///
/// Left out on purpose, because a remote control has no use for them:
///  * Navigation pane, because the rail is always there, and Settings and
///    Transfers, which are on it;
///  * the command palette and the list of keyboard shortcuts;
///  * the views that look like one of the two there are here;
///  * grouping, compact view and check boxes, which are for rows under a mouse,
///    and file name extensions, which only a rename would need;
///  * whatever would open as a small window over the files, which a remote
///    control could not get into or out of.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/display_name.dart';
import '../../state/window_tabs.dart';
import '../commands/app_commands.dart';
import '../commands/command_menus.dart';
import '../commands/entry_target.dart';
import '../commands/split_commands.dart';
import '../commands/touch_commands.dart';
import '../icons/command_glyphs.dart';
import '../icons/glyphs.dart';
import 'kit_tv_look.dart';
import 'kit_tv_menu.dart';
import 'menu_panel.dart';
import 'places.dart';
import 'side_order.dart';

const _line = KitMenuSeparator();

/// What the page of the files does itself for the menu of an entry.
typedef KitTvItemActs = ({
  /// Does what OK does on the entry when nothing is selected. Null for several.
  VoidCallback? open,

  /// Shows what the entry is.
  VoidCallback details,

  /// Starts or changes a selection. Null where there can be none.
  VoidCallback? select,

  /// The entry is part of the selection.
  bool selected,
  VoidCallback search,
});

/// The menus of a layout. As they are here they have the order of Windows Style.
/// Another one gives its [label]s and [art], and overrides [folder], [item] or
/// [place] where its order is another.
abstract class KitTvMenus {
  const KitTvMenus();

  KitTvStyle get style;

  /// What [c] is called here.
  String label(AppCommand c, CommandScope s) => c.label(s);

  /// The icon of [c], or null. Size and color come from the [IconTheme].
  Widget? art(AppCommand c, CommandScope s) => null;

  /// [groups] as menu rows, leaving out what does not apply.
  List<KitMenuEntry> rows(CommandScope s, List<List<AppCommand>> groups) => [
    for (final (n, group) in menuGroups(s, groups).indexed) ...[
      if (n > 0) _line,
      for (final c in group)
        KitMenuItem(
          label: label(c, s),
          art: art(c, s),
          blocked: c.blocked(s),
          tooltip: c.detail?.call(s),
          mark: c.mark,
          on: c.isOn?.call(s) ?? false,
          children: c.children == null ? null : () => rows(s, c.children!(s)),
          onSelected: () => c.call(s),
        ),
    ],
  ];

  /// A row that is no command, or opens [children].
  KitMenuItem row(
    String label,
    KitTvIcon icon, {
    VoidCallback? run,
    List<KitMenuEntry> Function()? children,
  }) => KitMenuItem(
    label: label,
    art: style.icon(icon),
    onSelected: run,
    children: children,
  );

  /// What can be done here, apart from the selection: the folder, how it is
  /// shown, the tabs and the tools.
  List<KitMenuEntry> folder(CommandScope s, {VoidCallback? onSearch}) => [
    ...rows(s, [
      [AppCommands.paste, AppCommands.undo],
    ]),
    if (onSearch != null) search(s, onSearch),
    ...rows(s, [
      [AppCommands.newMenu],
    ]),
    if (_inFolder(s)) ...[
      view(s),
      ...rows(s, [
        [AppCommands.sort, AppCommands.refresh],
      ]),
    ],
    _line,
    ...rows(s, [
      [AppCommands.up, AppCommands.forward],
      [AppCommands.pin, AppCommands.properties, AppCommands.copyPath],
      [AppCommands.selectAll, AppCommands.invertSelection],
      [AppCommands.sync, AppCommands.setSyncSource, AppCommands.syncToHere],
    ]),
    _line,
    tabs(s),
    ...sides(s),
    _line,
    ...rows(s, tools),
  ];

  static bool _inFolder(CommandScope s) =>
      s.remote != null && !s.state.activeIsConsole;

  /// What the app can do besides files.
  static final tools = [
    [
      AppCommands.folderSize,
      AppCommands.calculateFolderSizes,
      AppCommands.storageBreakdown,
      AppCommands.findDuplicates,
      AppCommands.emptyTrash,
    ],
    [
      AppCommands.networkStream,
      TouchCommands.console,
      AppCommands.mount,
      AppCommands.serve,
    ],
    [AppCommands.savedTasks, AppCommands.backupWizard, AppCommands.bandwidth],
  ];

  KitMenuItem search(CommandScope s, VoidCallback run) => KitMenuItem(
    label: label(AppCommands.search, s),
    art: style.icon(KitTvIcon.search),
    onSelected: run,
  );

  KitMenuItem view(CommandScope s) => row(
    style.words.view,
    KitTvIcon.viewMenu,
    children: () {
      final pictures = style.views.pictures(s.ref, s.state);
      return [
        for (final (label, picked) in [
          (style.words.asRows, false),
          (style.words.asPictures, true),
        ])
          KitMenuItem(
            label: label,
            mark: CommandMark.radio,
            on: picked == pictures,
            onSelected: () =>
                style.views.choose(s.ref, s.pane, pictures: picked),
          ),
        _line,
        ...rows(s, AppCommands.thumbnails.children!(s)),
        _line,
        ...rows(s, [
          // A layout has one of the two.
          [AppCommands.hiddenItems, MoreCommands.hiddenItems],
        ]),
      ];
    },
  );

  KitMenuItem tabs(CommandScope s) => row(
    s.tabs.tabs.length < 2
        ? style.words.tabs
        : '${style.words.tabs}: ${s.tabs.tabs.length} open',
    KitTvIcon.tabsMenu,
    children: () => [
      for (final (i, tab) in s.tabs.tabs.indexed)
        KitMenuItem(
          label: tab.front.isHome ? style.words.home : displayName(tab.label),
          mark: CommandMark.radio,
          on: i == s.tabs.current,
          onSelected: () =>
              s.ref.read(windowTabsProvider.notifier).select(tab.id),
        ),
      _line,
      ...rows(s, CommandMenus.tab),
    ],
  );

  /// The two sides of a split, which are shown one at a time. The menu of the
  /// tabs starts one, as the button above the files does.
  List<KitMenuEntry> sides(CommandScope s) => s.split
      ? [
          ...rows(s, [
            [AppCommands.splitView, AppCommands.splitOrientation],
          ]),
          row(
            style.words.closeSide,
            KitTvIcon.cancelMenu,
            run: () => closeSplitSide(s.context, s.ref, s.pane),
          ),
          ...rows(s, [
            [AppCommands.compare],
          ]),
        ]
      : const [];

  /// The menu of an entry, or of the selection when it was opened without one.
  List<KitMenuEntry> item(CommandScope s, KitTvItemActs acts) => [
    ...rows(s, [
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
        AppCommands.calculateFolder,
        AppCommands.delete,
      ],
    ]),
    _line,
    ...select(acts),
    if (s.files.length == 1) details(acts),
    ...rows(s, [
      [AppCommands.openNewTab, AppCommands.openOtherPane, AppCommands.pin],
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
    thisFolder(s, acts),
  ];

  List<KitMenuItem> select(KitTvItemActs acts) => [
    if (acts.select case final select?)
      row(
        acts.selected ? style.words.unselect : style.words.select,
        KitTvIcon.selectMenu,
        run: select,
      ),
  ];

  KitMenuItem details(KitTvItemActs acts) =>
      row(style.words.info, KitTvIcon.infoMenu, run: acts.details);

  /// From the middle of a long folder the buttons above it are far away.
  KitMenuItem thisFolder(CommandScope s, KitTvItemActs acts) => row(
    style.words.thisFolder,
    KitTvIcon.folderMenu,
    children: () => folder(
      CommandScope(s.context, s.ref, background: true),
      onSearch: acts.search,
    ),
  );

  /// The menu of a tile of the start page or a place on the rail.
  List<KitMenuEntry> place(CommandScope s) => rows(s, CommandMenus.place);
}

/// What the commands call [place].
CommandPlace kitTvPlace(KitPlace place) => CommandPlace(
  switch (place.kind) {
    KitPlaceKind.location => PlaceKind.location,
    KitPlaceKind.drive => PlaceKind.disk,
    KitPlaceKind.remote => PlaceKind.cloud,
    KitPlaceKind.favorite || KitPlaceKind.folder => PlaceKind.favorite,
  },
  place.remote,
  path: place.path,
);

/// The places under "Copy to" have ids made from their addresses, so those go by
/// the icon they were given.
final _places = {
  Icons.folder_open_outlined: Glyph.folderOpen,
  Icons.push_pin_outlined: Glyph.pin,
  Icons.folder_outlined: Glyph.folder,
  Icons.computer: Glyph.drive,
  Icons.cloud_outlined: Glyph.cloud,
};

/// The drawing of our own set for [c] as it stands in [s], for a layout that
/// uses that.
Glyph? kitTvGlyph(AppCommand c, CommandScope s) {
  final own = c.icon?.call(s);
  if (c == AppCommands.pin && own == Icons.push_pin) return Glyph.unpin;
  return kCommandGlyphs[c.id] ?? c.glyph ?? _places[own];
}

/// Opens the menu of the open folder, or of the start page.
Future<void> showKitTvFolderMenu(
  BuildContext context,
  WidgetRef ref, {
  required String title,
  VoidCallback? onSearch,
}) => showKitTvMenu(
  context,
  title: title,
  rows: KitTvTheme.read(context).menus.folder(
    CommandScope(context, ref, background: true),
    onSearch: onSearch,
  ),
);

/// Opens the menu of an entry of [pane], or without [clicked] of the selection.
/// [onOpen] opens it, [onDetails] shows what it is, and [onSelect] starts or
/// changes a selection.
Future<void> showKitTvItemMenu(
  BuildContext context,
  WidgetRef ref, {
  required int pane,
  required EntryLoc? clicked,
  required VoidCallback? onOpen,
  required VoidCallback onDetails,
  required VoidCallback? onSelect,
  required VoidCallback onSearch,
}) {
  final s = CommandScope(context, ref, pane: pane, clicked: clicked);
  return showKitTvMenu(
    context,
    title: s.files.length == 1
        ? s.files.single.name
        : '${s.files.length} items',
    rows: KitTvTheme.read(context).menus.item(s, (
      open: s.files.length == 1 ? onOpen : null,
      details: onDetails,
      select: clicked == null ? null : onSelect,
      selected:
          clicked != null &&
          onSelect != null &&
          s.state.isSelected(clicked.file.name),
      search: onSearch,
    )),
  );
}

/// Opens the menu of a tile of the start page or a place on the [rail]. There its
/// group can be moved as well.
Future<void> showKitTvPlaceMenu(
  BuildContext context,
  WidgetRef ref,
  KitPlace place, {
  bool rail = false,
}) {
  final style = KitTvTheme.read(context);
  return showKitTvMenu(
    context,
    title: place.label,
    rows: [
      ...style.menus.place(
        CommandScope(context, ref, place: kitTvPlace(place)),
      ),
      ...kitPlaceMoveRows(
        ref,
        style.side,
        place,
        withGroup: rail,
        folders: false,
      ),
    ],
  );
}

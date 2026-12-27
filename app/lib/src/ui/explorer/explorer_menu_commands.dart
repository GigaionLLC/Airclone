/// The right-click menus of the Explorer layout, made from the shared commands.
///
/// All of them take the shell's own `context` and `ref`, never those of a row
/// or tile: dialogs open after the menu is gone, and by then the row that was
/// clicked may be too.
library;

import '../../state/display_name.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../../state/device_form.dart';
import '../commands/app_commands.dart';
import '../commands/command_menus.dart';
import '../commands/entry_target.dart';
import '../layout_kit/home_pick.dart';
import '../layout_kit/menu.dart';
import '../layout_kit/menu_panel.dart';
import '../layout_kit/places.dart';
import '../layout_kit/side_order.dart';
import 'explorer_command_icons.dart';
import 'explorer_menu.dart';
import 'explorer_nav_row_path.dart' show explorerNameBeside;
import 'explorer_side.dart';

/// What [c] is called here. The two that send across name the folder they send
/// to, since there is room for it and "the other side" makes one look for it.
String explorerCommandLabel(AppCommand c, CommandScope s) {
  if (c.points == null || c.short == null) return c.label(s);
  final remote = s.other.remote;
  if (remote == null) return c.label(s);
  final all = explorerNameBeside(
    (remote, s.other.openFolder),
    (s.remote, s.state.openFolder),
    home: s.ref.read(deviceFormProvider).thisOneTitle,
  ).characters;
  // The middle goes: folders often differ only at the end.
  final name = all.length <= 24
      ? '$all'
      : '${all.take(12)}\u2026${all.takeLast(11)}';
  return '${c.short} to ${displayName(name)}';
}

/// The menu of an entry as Windows has it: Open comes first and does what a
/// double-click does. A second row that does the same is left out.
List<List<AppCommand>> explorerOpening(
  CommandScope s,
  List<List<AppCommand>> groups,
) {
  final inItsApp = AppCommands.openWith.applies(s);
  return [
    for (final g in groups)
      [
        for (final c in g)
          if (c != AppCommands.openWith &&
              (c != AppCommands.preview || inItsApp))
            c,
      ],
  ];
}

/// What the commands call [place].
CommandPlace explorerCommandPlace(KitPlace place) => CommandPlace(
  switch (place.kind) {
    KitPlaceKind.location => PlaceKind.location,
    KitPlaceKind.drive => PlaceKind.disk,
    KitPlaceKind.remote => PlaceKind.cloud,
    // A folder of the tree can do what a pin can: be opened, pinned and
    // pasted into. Neither has a connection of its own to manage.
    KitPlaceKind.favorite || KitPlaceKind.folder => PlaceKind.favorite,
  },
  place.remote,
  path: place.path,
);

/// What the buttons and keys of the window act on: the selection of the active
/// pane, which on This PC is the selected tile.
CommandScope explorerScope(BuildContext context, WidgetRef ref) {
  final picked = ref.read(homePickedProvider(ref.read(activePaneProvider)));
  return CommandScope(
    context,
    ref,
    place: picked == null ? null : explorerCommandPlace(picked),
  );
}

/// [groups] as menu rows, leaving out what does not apply.
List<KitMenuEntry> explorerMenuRows(
  CommandScope s,
  List<List<AppCommand>> groups,
) => [
  for (final (n, group) in menuGroups(s, groups).indexed) ...[
    if (n > 0) const KitMenuSeparator(),
    for (final c in group) _row(s, c),
  ],
];

KitMenuItem _row(CommandScope s, AppCommand c) => KitMenuItem(
  label: explorerCommandLabel(c, s),
  art: explorerCommandArt(c, s),
  shortcut: s.shortcutOf(c),
  blocked: c.blocked(s),
  tooltip: c.detail?.call(s),
  mark: c.mark,
  on: c.isOn?.call(s) ?? false,
  children: c.children == null
      ? null
      : () => explorerMenuRows(s, c.children!(s)),
  onSelected: () => c.call(s),
);

void _activate(WidgetRef ref, int pane) {
  if (ref.read(activePaneProvider) != pane) {
    ref.read(activePaneProvider.notifier).state = pane;
  }
}

/// Right-click on an entry of [pane]: for the whole selection when [clicked] is
/// part of it, and for that entry alone when it is not. Without [clicked], as
/// from the keyboard, for the selection; with nothing selected it is the menu
/// of the folder.
Future<void> showExplorerItemMenu(
  BuildContext context,
  WidgetRef ref, {
  required int pane,
  required Offset at,
  EntryLoc? clicked,
}) {
  _activate(ref, pane);
  final s = CommandScope(context, ref, pane: pane, clicked: clicked);
  if (s.files.isEmpty) {
    return showExplorerFolderMenu(context, ref, pane: pane, at: at);
  }
  return showExplorerMenu(
    context,
    at,
    explorerMenuRows(s, explorerOpening(s, CommandMenus.item)),
    strip: [
      for (final c in menuGroups(s, CommandMenus.itemStrip).expand((g) => g))
        _row(s, c),
    ],
  );
}

/// Right-click on empty space in the folder [pane] shows.
Future<void> showExplorerFolderMenu(
  BuildContext context,
  WidgetRef ref, {
  required int pane,
  required Offset at,
}) {
  _activate(ref, pane);
  final s = CommandScope(context, ref, pane: pane, background: true);
  return showExplorerMenu(
    context,
    at,
    explorerMenuRows(s, CommandMenus.folder),
  );
}

/// Right-click on a row of the navigation pane or a tile of This PC.
Future<void> showExplorerPlaceMenu(
  BuildContext context,
  WidgetRef ref, {
  required KitPlace place,
  required Offset at,
}) {
  final s = CommandScope(context, ref, place: explorerCommandPlace(place));
  return showExplorerMenu(context, at, [
    ...explorerMenuRows(s, CommandMenus.place),
    ...kitPlaceMoveRows(ref, explorerSide, place),
  ]);
}

/// Right-click on the window tab with this id.
Future<void> showExplorerTabMenu(
  BuildContext context,
  WidgetRef ref, {
  required int tabId,
  required Offset at,
}) {
  final s = CommandScope(context, ref, clickedTab: tabId);
  return showExplorerMenu(context, at, explorerMenuRows(s, CommandMenus.tab));
}

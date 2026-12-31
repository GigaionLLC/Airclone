import 'dart:math' show max;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../../state/explorer_view.dart' show ExplorerFileAsk, askExplorerFiles;
import '../../state/pane_layout.dart' show singlePaneProvider;
import '../../state/shell_layout.dart';
import '../../state/window_tabs.dart';
import '../commands/app_commands.dart';
import '../layout_kit/address.dart';
import '../layout_kit/menu.dart';
import '../layout_kit/text_size.dart';
import '../title_bar_row.dart';
import 'linux_bottom_bar.dart' show LinuxTabsButton;
import 'linux_button.dart';
import 'linux_file_area.dart';
import 'linux_icons.dart';
import 'linux_item.dart' show linuxTextWidth;
import 'linux_jobs_row.dart';
import 'linux_menu.dart';
import 'linux_path_field.dart';
import 'linux_search_field.dart';
import 'linux_sidebar.dart' show LinuxMainMenuButton;
import 'linux_split_button.dart';
import 'linux_style.dart';
import 'linux_view_button.dart';

/// What a window, a tab and the side bar call the open folder of [s]: the name
/// of the remote at its top, and [linuxPlaces] without one.
String linuxTitle(BrowserState s) => s.activeIsConsole
    ? 'Console'
    : s.remote == null
    ? linuxPlaces
    : s.openFolder.isEmpty
    ? s.remote!.name
    : s.openFolder.split('/').last;

/// What the page with the remotes and disks is called.
const linuxPlaces = 'All locations';

/// Whether the system has given this window the keyboard.
bool linuxWindowIsActive() {
  final now = WidgetsBinding.instance.lifecycleState;
  return now == null || now == AppLifecycleState.resumed;
}

/// Gives the keyboard to the files of [pane]: where it was, or with [first] to
/// the first of them unless something is selected.
void linuxFocusFiles(WidgetRef ref, int pane, {bool first = false}) {
  final now = FocusManager.instance.primaryFocus;
  final there =
      now?.context?.findAncestorWidgetOfExactType<LinuxFileArea>() != null;
  // Whether the files take it or not, it does not stay in a field. The window as
  // a whole keeps it, or no key would work.
  if (!there && now is! FocusScopeNode) now?.unfocus();
  askExplorerFiles(
    ref,
    pane,
    first ? ExplorerFileAsk.focusFirst : ExplorerFileAsk.focus,
  );
}

/// The parts of the title bar that move the window, for `TitleBarRoom.drag`. The
/// strip of the side bar and that of the files are one bar together, and no two
/// parts may have one number.
abstract final class LinuxDrag {
  static const sidebar = 0;

  /// Before the buttons of the window, and over and under everything else.
  static const header = 1;
  static const above = 2;
  static const below = 3;
}

/// The strip above the files, which on Windows is the title bar together with
/// that of the side bar.
///
/// In a [narrow] window it has the path and the search, and the rest is in the
/// strip at the bottom; with [oneRow] the window is too low for two, and this
/// one has everything.
class LinuxHeader extends ConsumerWidget {
  const LinuxHeader({super.key, this.narrow = false, this.oneRow = false});
  final bool narrow;
  final bool oneRow;

  /// Whether one row holds everything in a window [width] wide, with some of the
  /// path left.
  static bool fitsOneRow(BuildContext context, double width) {
    final touch = LinuxStyle.of(context).size.input == LinuxInput.touch;
    return width >= (touch ? 655 : 556) * (textScaleOf(context) + 3) / 4;
  }

  /// Whether the path has a row of its own: on a phone with large text a name
  /// would have three letters beside the buttons.
  static bool _stacks(BuildContext context) =>
      LinuxStyle.of(context).size.input == LinuxInput.touch &&
      textScaleOf(context) > 1.35 &&
      MediaQuery.sizeOf(context).height >= 560;

  /// What a button with a word can have, which is nothing where the path needs it.
  static double _wordRoom(BuildContext context) {
    final scale = textScaleOf(context);
    return MediaQuery.sizeOf(context).width >= 860 * scale ? 200 * scale : 0;
  }

  /// Whether Split has its word where the path, the search and Split share
  /// [width]: the names of the remote and of the open folder come first. On
  /// either side, so that the word does not come and go with the side in use.
  static bool _hasWord(
    BuildContext context,
    WidgetRef ref,
    int pane,
    double width,
  ) {
    final s = LinuxStyle.of(context);
    final touch = s.size.input == LinuxInput.touch;
    final button = touch ? LinuxSizes.finger : LinuxSizes.searchWidth;
    double room(String text) =>
        linuxTextWidth(context, text, s.text(bold: true));
    final scale = textScaleOf(context);
    var names = room(linuxPlaces);
    for (final side in ref.watch(singlePaneProvider) ? [pane] : const [0, 1]) {
      final (remote, folder) = ref.watch(
        paneProvider(
          side,
        ).select((p) => (p.remote?.name, p.openFolder.split('/').last)),
      );
      if (remote == null) continue;
      final open = room(folder);
      names = max(
        names,
        touch
            // Under each other.
            ? max(room(remote), open.clamp(110 * scale, 200 * scale))
            : LinuxSizes.stripIcon +
                  room(remote) +
                  // With the slash and what is around them.
                  (open + 50).clamp(110 * scale, 250 * scale),
      );
    }
    return width -
            2 * button -
            3 * LinuxSizes.stripInset -
            LinuxSplitButton.wordWidth(context) >=
        2 * LinuxSizes.pathText +
            names +
            max(button, LinuxSizes.folderMenuWidth);
  }

  /// Whether the path has enough left beside a button for the console, which is
  /// in the main menu too. With large text it needs more.
  static bool hasConsole(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= 790 * (textScaleOf(context) + 3) / 4;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = LinuxStyle.of(context);
    final pane = ref.watch(activePaneProvider);
    final sidebar = !narrow && ref.watch(sidebarVisibleProvider);
    final steps = !narrow || oneRow;
    final (searching, place, console) = ref.watch(
      paneProvider(
        pane,
      ).select((p) => (linuxIsSearching(p), p.remote?.name, p.activeIsConsole)),
    );
    final searchable = !console;
    const gap = SizedBox(width: LinuxSizes.stripInset);
    if (narrow && !oneRow && _stacks(context)) {
      return Container(
        color: s.strip,
        padding: const EdgeInsets.symmetric(horizontal: LinuxSizes.stripInset),
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: s.size.strip,
                child: Row(
                  children: [
                    LinuxCommandButton(
                      AppCommands.navPane,
                      width: LinuxSizes.searchWidth,
                    ),
                    const Spacer(),
                    _SearchButton(
                      pane: pane,
                      on: searching,
                      enabled: searchable,
                    ),
                    gap,
                    const LinuxMainMenuButton(),
                  ],
                ),
              ),
              _PathOrSearch(
                key: ValueKey(pane),
                pane: pane,
                searching: searching,
              ),
              const SizedBox(height: LinuxSizes.stripInset),
            ],
          ),
        ),
      );
    }
    final edge = (s.size.strip - s.size.button) / 2;
    return TitleBarRow(
      builder: (context, bar) => Container(
        height: s.size.strip,
        color: s.strip,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (bar.shown)
              for (final (part, top) in [
                (LinuxDrag.above, true),
                (LinuxDrag.below, false),
              ])
                PositionedDirectional(
                  start: 0,
                  // Parts may not overlap: one that is covered is left out.
                  end: bar.buttons + LinuxSizes.stripGrip,
                  top: top ? 0 : null,
                  bottom: top ? null : 0,
                  height: edge,
                  child: bar.drag(part: part),
                ),
            Row(
              children: [
                Expanded(
                  child: Opacity(
                    opacity: s.windowActive || s.lines
                        ? 1
                        : LinuxSizes.stripOff,
                    // Inside of the ground of the strip, or that would cover
                    // what the buttons paint behind themselves.
                    child: Material(
                      type: MaterialType.transparency,
                      child: Row(
                        children: [
                          gap,
                          if (!sidebar) ...[
                            LinuxCommandButton(
                              AppCommands.navPane,
                              width: LinuxSizes.searchWidth,
                            ),
                            gap,
                          ],
                          if (steps) ...const [
                            LinuxStep(back: true),
                            gap,
                            LinuxStep(back: false),
                            gap,
                          ],
                          // Another side of a split has its own path and search.
                          Expanded(
                            child: LayoutBuilder(
                              builder: (context, box) => Row(
                                children: [
                                  Expanded(
                                    child: _PathOrSearch(
                                      key: ValueKey(pane),
                                      pane: pane,
                                      searching: searching,
                                    ),
                                  ),
                                  gap,
                                  _SearchButton(
                                    pane: pane,
                                    on: searching,
                                    enabled: searchable,
                                  ),
                                  gap,
                                  if (steps) ...[
                                    LinuxSplitButton(
                                      word: _hasWord(
                                        context,
                                        ref,
                                        pane,
                                        box.maxWidth,
                                      ),
                                    ),
                                    gap,
                                  ],
                                ],
                              ),
                            ),
                          ),
                          if (!narrow && hasConsole(context)) ...[
                            LinuxCommandButton(AppCommands.console),
                            gap,
                          ],
                          // The place of the jobs while the side bar is not there.
                          if (!sidebar && steps)
                            LinuxJobsButton(
                              room: narrow ? 0 : _wordRoom(context),
                            ),
                          if (oneRow) const LinuxTabsButton(),
                          if (steps) ...const [LinuxViewButton(), gap],
                          if (!sidebar) ...const [LinuxMainMenuButton(), gap],
                        ],
                      ),
                    ),
                  ),
                ),
                if (bar.shown)
                  SizedBox(
                    width: LinuxSizes.stripGrip,
                    child: bar.drag(part: LinuxDrag.header),
                  ),
                SizedBox(width: bar.buttons),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Both are always there: the search has to be able to take the keyboard.
class _PathOrSearch extends StatelessWidget {
  const _PathOrSearch({super.key, required this.pane, required this.searching});
  final int pane;
  final bool searching;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Offstage(
        offstage: searching,
        child: LinuxPathField(pane: pane),
      ),
      Offstage(
        offstage: !searching,
        child: LinuxSearchField(pane: pane),
      ),
    ],
  );
}

class _SearchButton extends ConsumerWidget {
  const _SearchButton({
    required this.pane,
    required this.on,
    required this.enabled,
  });
  final int pane;
  final bool on;
  final bool enabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    watchCommands(ref);
    final scope = CommandScope(context, ref);
    final keys = scope.shortcutOf(AppCommands.search);
    final name = AppCommands.search.label(scope);
    // Part of the field: a press on it must not end the search by itself.
    return TextFieldTapRegion(
      child: LinuxButton(
        glyph: Glyph.searchFolder,
        label: name,
        tooltip: !enabled
            ? 'Open a folder to search it'
            : on
            ? 'End the search (Esc)'
            : keys == null
            ? name
            : '$name ($keys)',
        width: LinuxSizes.searchWidth,
        on: on,
        onPressed: !enabled
            ? null
            : on
            ? () => endLinuxSearch(ref, pane)
            : () => AppCommands.search.call(CommandScope(context, ref)),
      ),
    );
  }
}

/// Back or Forward. Its menu has the places on the way, and the middle button
/// opens the next of them in a tab.
class LinuxStep extends ConsumerWidget {
  const LinuxStep({super.key, required this.back});
  final bool back;

  /// As many places as a menu shows.
  static const _most = 15;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    watchCommands(ref);
    final command = back ? AppCommands.back : AppCommands.forward;
    final scope = CommandScope(context, ref);
    final why = command.blocked(scope);
    final keys = scope.shortcutOf(command);
    final name = command.label(scope);
    final pane = scope.controller;
    List<PanePlace> ahead() => [
      if (back)
        ...pane.places.take(pane.placeIndex).toList().reversed
      else
        ...pane.places.skip(pane.placeIndex + 1),
    ];
    void menu(Offset at) {
      final tab = pane.currentTab;
      showLinuxMenuRows(
        context,
        [
          for (final p in ahead().take(_most))
            KitMenuItem(
              label: p.isHome
                  ? linuxPlaces
                  : p.path.isEmpty
                  ? p.remote!.name
                  : p.path.split('/').last,
              tooltip: p.isHome ? null : addressOf(p.remote!, p.path),
              onSelected: () {
                // Keys work while a menu is open: the step may have moved.
                if (!identical(pane.currentTab, tab)) return;
                pane.goToPlace(
                  pane.places.indexWhere((q) => q.visit == p.visit),
                );
              },
            ),
        ],
        title: name,
        at: at,
      );
    }

    return GestureDetector(
      excludeFromSemantics: true,
      onTertiaryTapUp: (_) {
        final next = ahead().firstOrNull;
        if (next == null) return;
        ref
            .read(windowTabsProvider.notifier)
            .openNew(remote: next.remote, path: next.path, background: true);
      },
      child: LinuxButton(
        glyph: back ? Glyph.chevronLeft : Glyph.chevronRight,
        label: name,
        tooltip: why ?? (keys == null ? name : '$name ($keys)'),
        width: LinuxSizes.searchWidth,
        onPressed: why == null
            ? () => command.call(CommandScope(context, ref))
            : null,
        onMenu: why == null ? menu : null,
      ),
    );
  }
}

/// The button for the menu of the open folder. The key for it opens the menu
/// here too: [linuxOpenFolderMenu].
class LinuxFolderMenuButton extends ConsumerWidget {
  const LinuxFolderMenuButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => LinuxButton(
    key: _folderMenuKey,
    glyph: Glyph.moreVertical,
    label: 'Folder menu',
    tooltip: 'Folder menu (F10)',
    width: LinuxSizes.folderMenuWidth,
    onPressed: () => MoreCommands.folderMenu.call(CommandScope(context, ref)),
  );
}

final _folderMenuKey = GlobalKey(debugLabel: 'folder menu');

/// Where [LinuxFolderMenuButton] is on the screen, or null while it is not.
Rect? linuxFolderMenuPlace() => switch (_folderMenuKey.currentContext) {
  final at? => linuxPlaceOf(at),
  null => null,
};

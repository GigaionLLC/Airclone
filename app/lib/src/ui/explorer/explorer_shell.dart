import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../../state/engine_controller.dart';
import '../../state/explorer_view.dart';
import '../../state/pane_layout.dart';
import '../../state/shell_layout.dart';
import '../../state/window_tabs.dart';
import '../commands/app_commands.dart';
import '../commands/entry_target.dart';
import '../commands/window_scope.dart';
import '../console_pane.dart';
import '../engine_gate.dart';
import '../inspector_panel.dart' show inspectorVisibleProvider;
import '../pane_drag.dart';
import '../shell/with_jobs_dock.dart';
import 'explorer_command_bar.dart';
import 'explorer_details_pane.dart';
import 'explorer_file_area.dart';
import 'explorer_menu_commands.dart';
import 'explorer_nav_pane.dart';
import 'explorer_nav_pane_place.dart';
import 'explorer_nav_row.dart';
import 'explorer_pane_caption.dart';
import 'explorer_place_drop.dart';
import 'explorer_session.dart';
import 'explorer_status_bar.dart';
import 'explorer_style.dart';
import 'explorer_tabs.dart';
import 'explorer_this_pc.dart';

/// What opens the right-click menus, and what takes files dropped on a place.
typedef _Menus = ({
  ExplorerPlaceMenu place,
  ExplorerPlaceDrop drop,
  void Function(int pane, EntryLoc item, Offset at) item,
  void Function(int pane, Offset at) folder,
});

/// The Explorer layout: tabs, address and commands over the whole window; below
/// them the navigation pane, the files in one or two panes and the details; and
/// a status bar with the transfers.
///
/// [ExplorerSession] turns the panes into window tabs just after the first
/// frame.
class ExplorerShell extends ConsumerWidget {
  const ExplorerShell({super.key});

  /// What dragging the navigation pane wide leaves for the files.
  static const double _leastFiles = 320;
  static const double _leastSplit = 440;

  static const _digits = [
    LogicalKeyboardKey.digit1,
    LogicalKeyboardKey.digit2,
    LogicalKeyboardKey.digit3,
    LogicalKeyboardKey.digit4,
    LogicalKeyboardKey.digit5,
    LogicalKeyboardKey.digit6,
    LogicalKeyboardKey.digit7,
    LogicalKeyboardKey.digit8,
    LogicalKeyboardKey.digit9,
  ];

  /// Keys nothing inside has used.
  KeyEventResult _key(BuildContext context, WidgetRef ref, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    if (keys.isControlPressed && !keys.isAltPressed && !keys.isMetaPressed) {
      final win = ref.read(windowTabsProvider.notifier);
      if (e.logicalKey == LogicalKeyboardKey.tab) {
        keys.isShiftPressed ? win.previous() : win.next();
        return KeyEventResult.handled;
      }
      final n = keys.isShiftPressed ? -1 : _digits.indexOf(e.logicalKey);
      if (n >= 0) {
        final tabs = ref.read(windowTabsProvider).tabs;
        // 9 is the last one, however many there are.
        final to = n == 8 ? tabs.lastOrNull : tabs.elementAtOrNull(n);
        if (to != null) win.select(to.id);
        return KeyEventResult.handled;
      }
    }
    // With the keyboard on a folder of the navigation pane, these would take the
    // files highlighted elsewhere.
    final onPlace =
        FocusManager.instance.primaryFocus?.context
            ?.findAncestorWidgetOfExactType<ExplorerNavPane>() !=
        null;
    return runCommandKey(
      e,
      () => explorerScope(context, ref),
      except: {
        if (onPlace) ...[
          AppCommands.delete,
          AppCommands.cut,
          AppCommands.rename,
          AppCommands.selectAll,
        ],
      },
    );
  }

  /// The extra buttons of a mouse, wherever the pointer is. The pane under it
  /// was made the active one before this hears of it.
  void _pointerDown(BuildContext context, WidgetRef ref, PointerDownEvent e) {
    final command = switch (e.buttons) {
      kBackMouseButton => AppCommands.back,
      kForwardMouseButton => AppCommands.forward,
      _ => null,
    };
    command?.call(CommandScope(context, ref));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ExplorerStyle.of(context);
    final engine = ref.watch(engineControllerProvider);
    final ready = engine.phase == EnginePhase.ready;
    // What is open belongs to the layout before this one until the session has
    // begun.
    final begun = ref.watch(explorerSessionProvider);
    final split = !ref.watch(singlePaneProvider);
    final window = MediaQuery.sizeOf(context).width;
    final details =
        begun &&
        ready &&
        ref.watch(inspectorVisibleProvider) &&
        explorerDetailsFit(window);
    final nav = ref.watch(sidebarVisibleProvider);
    final files = split ? _leastSplit : _leastFiles;
    // A small window squeezes it without forgetting the chosen width.
    final detailsWidth = !details
        ? 0.0
        : min(
            ref.watch(explorerDetailsWidthProvider),
            max(
              ExplorerDetailsPane.minWidth,
              window - files - (nav ? ExplorerNavPane.minWidth : 0),
            ),
          );
    // With the context of the window: a dialog opens after its menu is gone, and
    // by then the pane it was for may be too.
    final menus = (
      place: (ExplorerPlace place, Offset at) =>
          showExplorerPlaceMenu(context, ref, place: place, at: at),
      drop: (PaneDragData files, ExplorerPlace to, {bool? move}) {
        final w = windowOf(context, ref);
        explorerDrop(w.context, w.ref, files, to, move: move);
      },
      item: (int pane, EntryLoc item, Offset at) =>
          showExplorerItemMenu(context, ref, pane: pane, at: at, clicked: item),
      folder: (int pane, Offset at) =>
          showExplorerFolderMenu(context, ref, pane: pane, at: at),
    );
    // A scope, so that keys still arrive after whatever had the focus is gone.
    return FocusScope(
      debugLabel: 'Explorer window',
      autofocus: true,
      onKeyEvent: (_, e) => _key(context, ref, e),
      child: Listener(
        onPointerDown: (e) => _pointerDown(context, ref, e),
        child: Material(
          color: s.content,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ExplorerTabStrip(
                onMenu: (id, at) =>
                    showExplorerTabMenu(context, ref, tabId: id, at: at),
              ),
              ExplorerNavRow(
                onFocusFiles: ({required first}) => askExplorerFiles(
                  ref,
                  ref.read(activePaneProvider),
                  first ? ExplorerFileAsk.focusFirst : ExplorerFileAsk.focus,
                ),
              ),
              const ExplorerCommandBar(),
              Divider(height: 1, thickness: 1, color: s.c.border),
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (nav)
                      ExplorerNavPane(
                        onMenu: menus.place,
                        onDrop: menus.drop,
                        room: window - detailsWidth - files,
                      ),
                    Expanded(
                      child: !ready
                          ? EngineGate(engine: engine)
                          : begun
                          ? WithJobsDock(
                              onClose: () =>
                                  ref
                                          .read(
                                            jobsDockExpandedProvider.notifier,
                                          )
                                          .state =
                                      false,
                              child: _Panes(split: split, menus: menus),
                            )
                          : const SizedBox.expand(),
                    ),
                    if (details) ExplorerDetailsPane(width: detailsWidth),
                  ],
                ),
              ),
              _StatusBar(
                onShowAll: () =>
                    ref.read(jobsDockExpandedProvider.notifier).state = true,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The status bar, which counts places instead of files on This PC.
class _StatusBar extends ConsumerWidget {
  const _StatusBar({required this.onShowAll});
  final VoidCallback onShowAll;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pane = ref.watch(activePaneProvider);
    final home = ref.watch(
      paneProvider(
        pane,
      ).select((st) => st.remote == null && !st.activeIsConsole),
    );
    return ExplorerStatusBar(
      onShowAllTransfers: onShowAll,
      landing:
          !home || !ref.watch(engineControllerProvider.select((e) => e.isReady))
          ? null
          : ExplorerStatusTexts.landing(
              items:
                  ref.watch(explorerPinsProvider).length +
                  ref.watch(explorerDrivesProvider).length +
                  (ref.watch(explorerRemotesProvider).valueOrNull?.length ?? 0),
              selected: ref.watch(explorerPcPickedProvider(pane)) == null
                  ? 0
                  : 1,
            ),
    );
  }
}

/// One pane, or two with a line between them that can be dragged.
class _Panes extends ConsumerWidget {
  const _Panes({required this.split, required this.menus});
  final bool split;
  final _Menus menus;

  static const double _grip = 7;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final left = split ? clampSplitRatio(ref.watch(paneSplitRatioProvider)) : 1;
    return LayoutBuilder(
      builder: (context, box) {
        final line = max(0.0, box.maxWidth - 1) * left;
        return Stack(
          children: [
            // The left pane is the same widget with and without a split, so it
            // keeps its place and the keyboard.
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: split ? line : box.maxWidth,
              child: _Pane(pane: 0, caption: split, menus: menus),
            ),
            if (split) ...[
              Positioned(
                left: line + 1,
                top: 0,
                bottom: 0,
                right: 0,
                child: _Pane(pane: 1, caption: true, menus: menus),
              ),
              Positioned(
                left: line - _grip ~/ 2,
                top: 0,
                bottom: 0,
                width: _grip,
                child: _Grip(room: box.maxWidth),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _Grip extends ConsumerStatefulWidget {
  const _Grip({required this.room});
  final double room;

  @override
  ConsumerState<_Grip> createState() => _GripState();
}

class _GripState extends ConsumerState<_Grip> {
  bool _hover = false;
  double? _from;
  double _x = 0;

  PaneSplitRatio get _ratio => ref.read(paneSplitRatioProvider.notifier);
  void _end() => setState(() => _from = null);

  @override
  Widget build(BuildContext context) {
    final c = ExplorerStyle.of(context).c;
    final lit = _hover || _from != null;
    return MouseRegion(
      cursor: SystemMouseCursors.resizeLeftRight,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        dragStartBehavior: DragStartBehavior.down,
        onDoubleTap: () => _ratio.set(.5),
        onHorizontalDragStart: (d) => setState(() {
          _from = ref.read(paneSplitRatioProvider);
          _x = d.globalPosition.dx;
        }),
        // From where the drag began, so the line stays under the pointer after
        // it was pushed past a limit.
        onHorizontalDragUpdate: (d) =>
            _ratio.set(_from! + (d.globalPosition.dx - _x) / widget.room),
        onHorizontalDragEnd: (_) => _end(),
        onHorizontalDragCancel: _end,
        child: Center(
          child: Container(
            width: lit ? 3 : 1,
            color: lit ? c.primary : c.border,
          ),
        ),
      ),
    );
  }
}

/// One side of the window: This PC, a folder or a console.
class _Pane extends ConsumerWidget {
  const _Pane({required this.pane, required this.caption, required this.menus});
  final int pane;
  final bool caption;
  final _Menus menus;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (home, console) = ref.watch(
      paneProvider(pane).select(
        (st) => (
          st.remote == null,
          st.activeIsConsole ? st.tabs[st.activeTab].consoleId : null,
        ),
      ),
    );
    // Commands act on the active pane, so it is always the one that was pressed
    // or has the keyboard.
    void activate() {
      final active = ref.read(activePaneProvider.notifier);
      if (active.state != pane) active.state = pane;
    }

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => activate(),
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onFocusChange: (has) => has ? activate() : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (caption) ExplorerPaneCaption(pane: pane),
            Expanded(
              // Keeps the view, and with it the keyboard, when a split starts.
              key: const ValueKey('content'),
              child: console != null
                  ? ConsolePane(key: ValueKey(console), consoleId: console)
                  : home
                  ? ExplorerThisPc(
                      pane: pane,
                      onMenu: menus.place,
                      onDrop: menus.drop,
                    )
                  : ExplorerFileArea(
                      pane: pane,
                      onItemMenu: (item, at) => menus.item(pane, item, at),
                      onFolderMenu: (at) => menus.folder(pane, at),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

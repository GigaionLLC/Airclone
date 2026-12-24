import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../../state/engine_controller.dart';
import '../../state/pane_layout.dart';
import '../../state/shell_layout.dart';
import '../commands/entry_target.dart';
import '../commands/window_scope.dart';
import '../console_pane.dart';
import '../engine_gate.dart';
import '../layout_kit/places.dart';
import '../layout_kit/text_size.dart';
import '../pane_drag.dart';
import '../shell/with_jobs_dock.dart';
import '../with_console.dart';
import 'explorer_file_area.dart';
import 'explorer_form.dart';
import 'explorer_menu_commands.dart';
import 'explorer_pane_caption.dart';
import 'explorer_place_drop.dart';
import 'explorer_regions.dart';
import 'explorer_session.dart';
import 'explorer_style.dart';
import 'explorer_this_pc.dart';

/// What opens the menus, and what takes files dropped on a place.
typedef ExplorerMenus = ({
  KitPlaceMenu place,
  KitPlaceDrop drop,
  void Function(int pane, EntryLoc item, Offset at) item,
  void Function(int pane, Offset at) folder,
});

/// The menus of the window, for a region. [context] is that of a shell or of
/// something that lives as long: a dialog opens after its menu is gone, and by
/// then the row or pane it was for may be too.
ExplorerMenus explorerMenus(BuildContext context, WidgetRef ref) => (
  place: (KitPlace place, Offset at) =>
      showExplorerPlaceMenu(context, ref, place: place, at: at),
  drop: (PaneDragData files, KitPlace to, {bool? move}) {
    final w = windowOf(context, ref);
    explorerDrop(w.context, w.ref, files, to, move: move);
  },
  item: (int pane, EntryLoc item, Offset at) =>
      showExplorerItemMenu(context, ref, pane: pane, at: at, clicked: item),
  folder: (int pane, Offset at) =>
      showExplorerFolderMenu(context, ref, pane: pane, at: at),
);

/// The main area of every form: the files or This PC, in one or two panes, with
/// the transfers under them when they are open, and until the engine runs what
/// it is waiting for.
///
/// `ExplorerShell` makes the only one and hands it to the form in use. Its key
/// keeps it the same widget when the form changes, and with it the scroll
/// position, the keyboard and a name that is being typed.
class ExplorerContent extends ConsumerWidget {
  const ExplorerContent({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final engine = ref.watch(engineControllerProvider);
    if (engine.phase != EnginePhase.ready) return EngineGate(engine: engine);
    // What is open belongs to the layout before this one until the session has
    // begun.
    if (!ref.watch(explorerSessionProvider)) return const SizedBox.expand();
    return WithJobsDock(
      onClose: () => ref.read(jobsDockExpandedProvider.notifier).state = false,
      child: _Panes(
        split: !ref.watch(singlePaneProvider),
        menus: explorerMenus(context, ref),
      ),
    );
  }
}

/// One pane, or two with a line between them that can be dragged. Two without
/// the room for it are shown one at a time, with both names above to change.
class _Panes extends ConsumerWidget {
  const _Panes({required this.split, required this.menus});
  final bool split;
  final ExplorerMenus menus;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (split && !ExplorerFormScope.of(context).splits) {
      final pane = ref.watch(activePaneProvider);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              for (final side in const [0, 1])
                Expanded(
                  child: ExplorerPaneCaption(
                    pane: side,
                    onTap: () =>
                        ref.read(activePaneProvider.notifier).state = side,
                  ),
                ),
            ],
          ),
          Expanded(
            child: _Pane(
              key: ValueKey(pane),
              pane: pane,
              caption: false,
              menus: menus,
            ),
          ),
        ],
      );
    }
    final grip = ExplorerSizing.of(context).grip;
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
                left: line - grip ~/ 2,
                top: 0,
                bottom: 0,
                width: grip,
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
  const _Pane({
    super.key,
    required this.pane,
    required this.caption,
    required this.menus,
  });
  final int pane;
  final bool caption;
  final ExplorerMenus menus;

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
      child: WithConsole(
        pane: pane,
        files: ExplorerRegion(
          onFocusChange: (has) => has ? activate() : null,
          child: _AtLeast(
            // The titles and a row, also between a low window and the transfers.
            height: 3 * scaledHeight(context, 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (caption) ExplorerPaneCaption(pane: pane),
                StorageAccessHint(pane: pane),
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
        ),
      ),
    );
  }
}

/// Lays [child] out [height] high when there is less, and cuts off the rest.
class _AtLeast extends StatelessWidget {
  const _AtLeast({required this.height, required this.child});
  final double height;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => ClipRect(
      child: OverflowBox(
        alignment: Alignment.topCenter,
        minHeight: max(height, box.maxHeight),
        maxHeight: max(height, box.maxHeight),
        child: child,
      ),
    ),
  );
}

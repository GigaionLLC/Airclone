import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../layouts/layout_session.dart';
import '../../state/browser_controller.dart';
import '../../state/engine_controller.dart';
import '../../state/host_platform.dart';
import '../../state/shell_layout.dart';
import '../commands/entry_target.dart';
import '../commands/window_scope.dart';
import '../console_pane.dart';
import '../engine_gate.dart';
import '../layout_kit/places.dart';
import '../layout_kit/sides.dart';
import '../layout_kit/text_size.dart';
import '../pane_drag.dart';
import '../shell/with_jobs_dock.dart';
import '../theme/tokens.dart';
import '../with_console.dart';
import 'explorer_compact_home.dart';
import 'explorer_compact_sheet.dart' show ExplorerCompactText;
import 'explorer_file_area.dart';
import 'explorer_file_area_drag.dart' show ExplorerDropLabel;
import 'explorer_form.dart';
import 'explorer_menu_commands.dart';
import 'explorer_pane_caption.dart';
import 'explorer_place_drop.dart';
import 'explorer_regions.dart';
import 'explorer_session.dart';
import 'explorer_style.dart';
import 'explorer_this_pc.dart';
import '../startup_content_trace.dart';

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
    if (HostPlatform.isWeb && engine.phase != EnginePhase.ready) {
      return EngineGate(engine: engine);
    }
    // What is open belongs to the layout before this one until the session has
    // begun.
    if (!ref.watch(explorerSessionProvider) &&
        ref.watch(waitForLayoutContentProvider)) {
      return const SizedBox.expand();
    }
    traceStartupContent(ref);
    return WithJobsDock(
      onClose: () => ref.read(jobsDockExpandedProvider.notifier).state = false,
      child: KitSides(
        look: _sidesLook(context),
        head: (_, pane, {onShow}) =>
            ExplorerPaneCaption(pane: pane, onShow: onShow),
        side: (_, pane) =>
            _Pane(pane: pane, menus: explorerMenus(context, ref)),
      ),
    );
  }
}

/// How two sides look here.
KitSidesLook _sidesLook(BuildContext context) {
  final s = ExplorerStyle.of(context);
  final sizing = ExplorerSizing.of(context);
  return KitSidesLook(
    heights: (
      head: ExplorerPaneCaption.heightOf(context),
      titles: scaledHeight(context, sizing.columnTitles),
      row: scaledHeight(context, sizing.row),
    ),
    touch: sizing.touch,
    grip: sizing.grip,
    line: s.c.border,
    accent: s.c.primary,
    // Over the headings of This PC.
    notePadding: const EdgeInsetsDirectional.only(start: 20, end: Space.x3),
    note: TextStyle(fontSize: 13, color: s.c.text),
    noteFill: s.content,
    link: TextStyle(fontSize: 13, color: s.c.primary),
    dropLabel: ExplorerDropLabel.new,
  );
}

/// One side of the window: This PC, a folder or a console.
class _Pane extends ConsumerWidget {
  const _Pane({required this.pane, required this.menus});
  final int pane;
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
    // Commands act on the active pane, so it is always the one that has the
    // keyboard, or was pressed.
    void activate() {
      final active = ref.read(activePaneProvider.notifier);
      if (active.state != pane) active.state = pane;
    }

    final fit = ExplorerFormScope.of(context);
    return WithConsole(
      pane: pane,
      files: ExplorerRegion(
        onFocusChange: (has) => has ? activate() : null,
        child: _AtLeast(
          // The titles and a row, also between a low window and the transfers.
          height: 3 * scaledHeight(context, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              StorageAccessHint(pane: pane),
              Expanded(
                // Keeps the view, and with it the keyboard, when a split starts.
                key: const ValueKey('content'),
                child: console != null
                    ? ConsolePane(key: ValueKey(console), consoleId: console)
                    : home && fit.touch && fit.form == ExplorerForm.compact
                    ? ExplorerCompactText(
                        child: ExplorerCompactHome(pane: pane),
                      )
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

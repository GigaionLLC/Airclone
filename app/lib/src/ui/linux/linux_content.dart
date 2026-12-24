import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/app_layout.dart';
import '../../state/browser_controller.dart';
import '../../state/engine_controller.dart';
import '../../state/pane_layout.dart';
import '../../state/shell_layout.dart';
import '../console_pane.dart';
import '../engine_gate.dart';
import '../inspector_panel.dart';
import '../layouts/layout_session.dart';
import '../pane_split.dart';
import '../with_console.dart';
import '../shell/with_jobs_dock.dart';
import 'linux_file_area.dart';
import 'linux_header.dart' show linuxTitle;
import 'linux_item.dart' show LinuxName;
import 'linux_jobs_page.dart';
import 'linux_places_page.dart';
import 'linux_region.dart';
import 'linux_style.dart';

/// The files, in one or two panes, with the details beside them and the jobs
/// under them while those are open, and until the engine runs what it waits for.
class LinuxContent extends ConsumerWidget {
  const LinuxContent({super.key, required this.splits, this.narrow = false});

  /// There is room for two panes. Without it a split tab shows its active side.
  final bool splits;

  /// There is no room for anything beside or under the files either: the list of
  /// jobs lies over them, and the details are the properties.
  final bool narrow;

  /// A narrow window takes from the details first.
  static const double _leastFiles = 340;

  /// But only down to this, which their buttons need with text at 200%.
  static const double _leastDetails = 240;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final engine = ref.watch(engineControllerProvider);
    if (engine.phase != EnginePhase.ready) return EngineGate(engine: engine);
    // What is open belongs to the layout before this one until then.
    if (!ref.watch(layoutSessionProvider(AppLayout.linux))) {
      return const SizedBox.expand();
    }
    final split = !ref.watch(singlePaneProvider);
    final files = split && splits
        ? const PaneSplit(
            axis: Axis.horizontal,
            first: _Pane(pane: 0, titled: true),
            second: _Pane(pane: 1, titled: true),
          )
        : split
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const _Sides(),
              Expanded(child: _Pane(pane: ref.watch(activePaneProvider))),
            ],
          )
        : const _Pane(pane: 0);
    if (narrow) return LinuxJobsOver(child: files);
    final details = ref.watch(inspectorVisibleProvider);
    return WithJobsDock(
      onClose: () => ref.read(jobsDockExpandedProvider.notifier).state = false,
      child: LayoutBuilder(
        builder: (context, box) => Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: files),
            if (details) ...[
              VerticalDivider(
                width: 1,
                color: LinuxStyle.of(context).color.edge,
              ),
              SizedBox(
                width: min(
                  ref.watch(detailsWidthProvider),
                  max(
                    box.maxWidth - _leastFiles,
                    min(_leastDetails, box.maxWidth / 2),
                  ),
                ),
                child: Stack(
                  children: [
                    const Positioned.fill(
                      child: LinuxRegion(child: InspectorPanel()),
                    ),
                    PositionedDirectional(
                      start: 0,
                      top: 0,
                      bottom: 0,
                      width: LinuxStyle.of(context).size.grip,
                      child: const _DetailsEdge(),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Both sides of a split that has room for one: a press shows the other.
class _Sides extends ConsumerWidget {
  const _Sides();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = LinuxStyle.of(context);
    final active = ref.watch(activePaneProvider);
    return Material(
      color: s.color.content,
      child: Row(
        children: [
          for (final side in const [0, 1])
            Expanded(
              child: Semantics(
                button: true,
                selected: side == active,
                inMutuallyExclusiveGroup: true,
                child: InkWell(
                  splashFactory: NoSplash.splashFactory,
                  hoverColor: s.color.menuHover,
                  focusColor: s.color.menuHover,
                  onTap: () =>
                      ref.read(activePaneProvider.notifier).state = side,
                  child: Container(
                    height: s.size.tab,
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(
                      horizontal: LinuxSizes.pathText,
                    ),
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(
                          width: LinuxSizes.frame,
                          color: side == active
                              ? s.color.accent
                              : s.color.groupLine,
                        ),
                      ),
                    ),
                    child: LinuxName(
                      ref.watch(paneProvider(side).select(linuxTitle)),
                      style: side == active ? s.title : s.second,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The edge of the details, which makes them wider or narrower.
class _DetailsEdge extends ConsumerWidget {
  const _DetailsEdge();

  static const double _least = 220;
  static const double _most = 560;

  @override
  Widget build(BuildContext context, WidgetRef ref) => MouseRegion(
    cursor: SystemMouseCursors.resizeLeftRight,
    child: GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragUpdate: (d) {
        final rtl = Directionality.of(context) == TextDirection.rtl;
        ref
            .read(detailsWidthProvider.notifier)
            .update(
              (w) =>
                  (w + (rtl ? d.delta.dx : -d.delta.dx)).clamp(_least, _most),
            );
      },
    ),
  );
}

/// One side of the window: all locations, a folder or a console.
class _Pane extends ConsumerWidget {
  const _Pane({required this.pane, this.titled = false});
  final int pane;

  /// The name of its folder stands on top, bold on the active side.
  final bool titled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (home, console, title) = ref.watch(
      paneProvider(pane).select(
        (st) => (
          st.remote == null,
          st.activeIsConsole ? st.tabs[st.activeTab].consoleId : null,
          linuxTitle(st),
        ),
      ),
    );
    // Commands act on the active pane, so it is always the one that was pressed
    // or has the keyboard.
    void activate() {
      final active = ref.read(activePaneProvider.notifier);
      if (active.state != pane) active.state = pane;
    }

    final s = LinuxStyle.of(context);
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => activate(),
      child: WithConsole(
        pane: pane,
        files: LinuxRegion(
          onFocusChange: (has) => has ? activate() : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (titled)
                Container(
                  height: s.size.listHeader,
                  color: s.color.content,
                  padding: const EdgeInsets.symmetric(
                    horizontal: LinuxSizes.pathText,
                  ),
                  alignment: AlignmentDirectional.centerStart,
                  child: LinuxName(
                    title,
                    style: ref.watch(activePaneProvider) == pane
                        ? s.text(size: LinuxStyle.smallSize, bold: true)
                        : s.caption,
                  ),
                ),
              StorageAccessHint(pane: pane),
              Expanded(
                child: console != null
                    ? ConsolePane(key: ValueKey(console), consoleId: console)
                    : home
                    ? LinuxPlacesPage(pane: pane)
                    : LinuxFileArea(pane: pane),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

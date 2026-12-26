import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/app_layout.dart';
import '../../state/browser_controller.dart';
import '../../state/engine_controller.dart';
import '../../state/host_platform.dart';
import '../../state/pane_layout.dart';
import '../../state/shell_layout.dart';
import '../console_pane.dart';
import '../engine_gate.dart';
import '../inspector_panel.dart';
import '../layout_kit/sides.dart';
import '../layouts/layout_session.dart';
import '../with_console.dart';
import '../shell/with_jobs_dock.dart';
import 'linux_file_area.dart';
import 'linux_jobs_page.dart';
import 'linux_places_page.dart';
import 'linux_region.dart';
import 'linux_side_head.dart';
import 'linux_style.dart';
import '../startup_content_trace.dart';

/// The files, in one or two panes, with the details beside them and the jobs
/// under them while those are open, and until the engine runs what it waits for.
class LinuxContent extends ConsumerWidget {
  const LinuxContent({super.key, this.narrow = false});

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
    if (HostPlatform.isWeb && engine.phase != EnginePhase.ready) {
      return EngineGate(engine: engine);
    }
    // What is open belongs to the layout before this one until then.
    if (!ref.watch(layoutSessionProvider(AppLayout.linux)) &&
        ref.watch(waitForLayoutContentProvider)) {
      return const SizedBox.expand();
    }
    traceStartupContent(ref);
    final files = KitSides(
      look: linuxSidesLook(context),
      head: (_, pane, {onShow}) => LinuxSideHead(pane: pane, onShow: onShow),
      side: (_, pane) => _Pane(pane: pane),
    );
    if (narrow) return LinuxJobsOver(child: files);
    final details = ref.watch(inspectorVisibleProvider);
    final least = ref.watch(singlePaneProvider)
        ? _leastFiles
        : max(
            _leastFiles,
            leastSplitWidth(
              context,
              touch: LinuxStyle.of(context).size.input == LinuxInput.touch,
            ),
          );
    return WithJobsDock(
      onClose: () => ref.read(jobsDockExpandedProvider.notifier).state = false,
      child: LayoutBuilder(
        builder: (context, box) => Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: KitSidesRoom(
                width: details
                    ? box.maxWidth - min(_leastDetails, box.maxWidth / 2) - 1
                    : 0,
                child: files,
              ),
            ),
            if (details) ...[
              VerticalDivider(
                width: 1,
                color: LinuxStyle.of(context).color.edge,
              ),
              SizedBox(
                width: min(
                  ref.watch(detailsWidthProvider),
                  max(
                    box.maxWidth - least - 1,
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
  const _Pane({required this.pane});
  final int pane;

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

    return WithConsole(
      pane: pane,
      files: LinuxRegion(
        onFocusChange: (has) => has ? activate() : null,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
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
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../state/browser_controller.dart';
import '../../state/explorer_view.dart' show ExplorerFileAsk, askExplorerFiles;
import '../../state/local_locations.dart' show LocalKind;
import '../../state/shell_layout.dart';
import '../commands/app_commands.dart';
import '../layout_kit/places.dart';
import '../title_bar_row.dart';
import 'linux_button.dart';
import 'linux_fit.dart';
import 'linux_header.dart' show LinuxDrag, linuxPlaces;
import 'linux_icons.dart';
import 'linux_jobs_row.dart';
import 'linux_menus.dart';
import 'linux_sidebar_row.dart';
import 'linux_style.dart';

/// The places on the left, over the whole height of the window: a strip on top
/// with the main menu, three groups of places, and the running jobs at the
/// bottom.
///
/// `LinuxShell` looks for this widget to know that the keyboard is on a place,
/// and then keeps the keys that are for files away from them.
///
/// Stand-in: no drops, no unmounting, no recent folders.
class LinuxSidebar extends ConsumerWidget {
  const LinuxSidebar({super.key, required this.width, this.onOpened});

  /// As `LinuxFit` says.
  final double width;

  /// A place was opened, for a side bar that then goes away.
  final VoidCallback? onOpened;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = LinuxStyle.of(context);
    final here = ref.watch(
      paneProvider(ref.watch(activePaneProvider)).select(
        (p) => p.remote == null ? null : placeKey(p.remote!, p.openFolder),
      ),
    );
    final drives = ref.watch(drivePlacesProvider);
    bool isHome(KitPlace p) => p.localKind == LocalKind.home;
    final groups = <List<KitPlace?>>[
      // Null is the page with all of them.
      [...drives.where(isHome), null],
      [
        for (final p in ref.watch(pinnedPlacesProvider))
          if (!isHome(p)) p,
      ],
      [
        ...ref.watch(remotePlacesProvider).valueOrNull ?? const <KitPlace>[],
        for (final p in drives)
          if (!isHome(p)) p,
      ],
    ].where((g) => g.isNotEmpty).toList();
    // The deepest place that holds the open folder.
    KitPlace? open;
    for (final p in groups.expand((g) => g).nonNulls) {
      if (here == null || !placeIsWithin(here, p.address)) continue;
      if (p.address.length > (open?.address.length ?? 0)) open = p;
    }

    void go(KitPlace? place) {
      openPlace(ref, place);
      onOpened?.call();
      askExplorerFiles(
        ref,
        ref.read(activePaneProvider),
        ExplorerFileAsk.focus,
      );
    }

    return SizedBox(
      width: width,
      child: Stack(
        children: [
          Positioned.fill(
            child: Material(
              color: s.sidebar,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const _Strip(),
                  Expanded(
                    child: ListView(
                      primary: false,
                      padding: const EdgeInsets.only(
                        top: LinuxSizes.sidebarTop,
                        bottom: LinuxSizes.sidebarInset,
                      ),
                      children: [
                        for (final (i, group) in groups.indexed) ...[
                          if (i > 0) const LinuxSidebarLine(),
                          for (final p in group)
                            LinuxSidebarRow(
                              glyph: p == null
                                  ? Glyph.network
                                  : linuxPlaceGlyph(p),
                              label: p == null
                                  ? linuxPlaces
                                  : isHome(p)
                                  ? 'Home'
                                  : p.label,
                              open: p == null
                                  ? here == null
                                  : identical(p, open),
                              onTap: () => go(p),
                              onMenu: p == null
                                  ? null
                                  : (at) => showLinuxMenu(
                                      context,
                                      LinuxMenu.place,
                                      CommandScope(
                                        context,
                                        ref,
                                        place: linuxPlace(p),
                                      ),
                                      at: at,
                                    ),
                            ),
                        ],
                      ],
                    ),
                  ),
                  const LinuxJobsRow(),
                ],
              ),
            ),
          ),
          if (!LinuxScope.of(context).sidebarFloats)
            PositionedDirectional(
              end: 0,
              top: 0,
              bottom: 0,
              width: s.size.grip,
              child: MouseRegion(
                cursor: SystemMouseCursors.resizeLeftRight,
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onHorizontalDragUpdate: (d) {
                    final rtl = Directionality.of(context) == TextDirection.rtl;
                    ref
                        .read(sidebarWidthProvider.notifier)
                        .state = (width + (rtl ? -d.delta.dx : d.delta.dx))
                        .clamp(LinuxFit.sidebarLeast, LinuxFit.sidebarMost);
                  },
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// (q), the name of the app, and the main menu. It moves the window.
class _Strip extends ConsumerWidget {
  const _Strip();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = LinuxStyle.of(context);
    return TitleBarRow(
      builder: (context, bar) => SizedBox(
        height: s.size.strip,
        child: Row(
          children: [
            const SizedBox(width: LinuxSizes.stripInset),
            LinuxButton(
              glyph: Glyph.search,
              label: 'Go to a place or command',
              onPressed: () =>
                  AppCommands.palette.call(CommandScope(context, ref)),
            ),
            Expanded(
              child: bar.drag(
                part: LinuxDrag.sidebar,
                child: Center(
                  child: Text(
                    'Airclone',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: s.text(color: s.color.sidebarText, bold: true),
                  ),
                ),
              ),
            ),
            Builder(
              builder: (context) => LinuxButton(
                glyph: Glyph.menu,
                label: 'Main menu',
                onPressed: () => showLinuxMenu(
                  context,
                  LinuxMenu.main,
                  CommandScope(context, ref),
                  below: linuxPlaceOf(context),
                ),
              ),
            ),
            const SizedBox(width: LinuxSizes.stripInset),
          ],
        ),
      ),
    );
  }
}

import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../rclone/models/remote.dart';
import '../../state/browser_controller.dart';
import '../../state/shell_layout.dart';
import '../commands/app_commands.dart';
import '../layout_kit/menu.dart';
import '../layout_kit/text_size.dart';
import '../title_bar_row.dart';
import 'mac_button.dart';
import 'mac_icons.dart';
import 'mac_item.dart' show macTextWidth;
import 'mac_menu.dart';
import 'mac_menus.dart';
import 'mac_region.dart';
import 'mac_search_field.dart';
import 'mac_style.dart';
import 'mac_transfers.dart';

/// What the window, a tab and the path bar call the open folder of [s]: the
/// name of the remote at its top, and [macHome] on the start page.
String macTitle(BrowserState s) => s.activeIsConsole
    ? 'Console'
    : macFolderName(s.remote, s.remote == null ? '' : s.openFolder);

String macFolderName(Remote? remote, String path) => remote == null
    ? macHome
    : path.isEmpty
    ? remote.name
    : path.split('/').last;

/// What the start page is called here, whatever the computer is.
const macHome = 'Computer';

/// What leaves the toolbar for the (...) menu when there is no room, in this
/// order: the last one on it first. Back, the title and the search stay.
enum MacToolbarPart { transfers, share, views }

/// What fits in [room], the search included: [round] is the width of its button,
/// which is all of it that shows when it has no room either.
({Set<MacToolbarPart> parts, double search}) macToolbarFit(
  double room, {
  required double title,
  required double round,
  required bool searching,
}) {
  const gap = MacSizes.toolbarGap;
  final widths = {
    MacToolbarPart.transfers: round + 2 + gap,
    MacToolbarPart.share: MacSizes.selectedViewWidth,
    MacToolbarPart.views: MacSizes.viewsWidth + gap,
  };
  const more = MacSizes.selectedViewWidth + 2;
  final fixed =
      gap +
      MacSizes.backForwardWidth +
      MacSizes.titleGap +
      title +
      gap +
      more +
      gap +
      gap;
  final least = searching ? 180.0 : round;
  final parts = {...MacToolbarPart.values};
  double left() => room - fixed - parts.fold(0.0, (w, p) => w + widths[p]!);
  for (final p in MacToolbarPart.values) {
    if (left() >= least) break;
    parts.remove(p);
  }
  final free = left();
  return (
    parts: parts,
    search: searching || free >= 130
        ? free.clamp(min(round, 110), MacSizes.searchWidth).toDouble()
        : round,
  );
}

/// The row on top, which on Windows is the title bar.
class MacToolbar extends ConsumerWidget {
  const MacToolbar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = MacStyle.of(context);
    final pane = ref.watch(activePaneProvider);
    final title = ref.watch(paneProvider(pane).select(macTitle));
    final searches = ref.watch(paneProvider(pane).select(macSearching));
    final focus = ref.watch(paneFilterFocusProvider(pane));
    final besides =
        ref.watch(macSideMovesWindowProvider) &&
        ref.watch(sidebarVisibleProvider);
    const gap = SizedBox(width: MacSizes.toolbarGap);
    final round = s.size.capsule;
    // Some of it always stays empty, to move the window by.
    final titleWidth = (macTextWidth(context, title, s.titleText) + 32).clamp(
      72.0,
      220 * textScaleOf(context),
    );
    void history(BuildContext context, Rect button) =>
        _showHistory(context, ref, pane, button);
    return TitleBarRow(
      builder: (context, bar) => Container(
        height: s.size.toolbar,
        decoration: BoxDecoration(
          color: s.toolbar,
          border: Border(bottom: BorderSide(color: s.line)),
        ),
        child: LayoutBuilder(
          builder: (context, box) => ListenableBuilder(
            listenable: focus,
            builder: (context, _) {
              final fit = macToolbarFit(
                box.maxWidth - bar.buttons,
                title: titleWidth,
                round: round,
                searching: focus.hasFocus || searches,
              );
              final name = Align(
                alignment: AlignmentDirectional.centerStart,
                child: Semantics(
                  header: true,
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: s.titleText,
                  ),
                ),
              );
              return Row(
                children: [
                  gap,
                  MacCapsule(
                    width: MacSizes.backForwardWidth,
                    children: [
                      MacCommandButton(
                        AppCommands.back,
                        glyph: Glyph.chevronLeft,
                        onMenu: history,
                      ),
                      MacCommandButton(
                        AppCommands.forward,
                        glyph: Glyph.chevronRight,
                        onMenu: history,
                      ),
                    ],
                  ),
                  const SizedBox(width: MacSizes.titleGap),
                  Expanded(
                    child: besides
                        ? MouseRegion(
                            onEnter: (_) =>
                                ref
                                        .read(
                                          macSideMovesWindowProvider.notifier,
                                        )
                                        .state =
                                    false,
                            child: SizedBox.expand(child: name),
                          )
                        : bar.drag(child: name),
                  ),
                  _Stop(key: ValueKey('stop-$pane'), pane: pane),
                  if (fit.parts.contains(MacToolbarPart.views)) ...[
                    gap,
                    MacCapsule(
                      width: MacSizes.viewsWidth,
                      children: [
                        MacCommandButton(AppCommands.viewIcons),
                        MacCommandButton(AppCommands.viewFolders),
                        MacCommandButton(AppCommands.viewColumns),
                        MacCommandButton(AppCommands.viewOneLarge),
                      ],
                    ),
                  ],
                  gap,
                  MacCapsule(
                    children: [
                      if (fit.parts.contains(MacToolbarPart.share))
                        MacCommandButton(AppCommands.share),
                      _More(
                        gone: [
                          for (final p in MacToolbarPart.values.reversed)
                            if (!fit.parts.contains(p))
                              switch (p) {
                                MacToolbarPart.views => AppCommands.view,
                                MacToolbarPart.share => AppCommands.share,
                                MacToolbarPart.transfers =>
                                  AppCommands.transfersPanel,
                              },
                        ],
                      ),
                    ],
                  ),
                  if (fit.parts.contains(MacToolbarPart.transfers)) ...[
                    gap,
                    const MacTransfersButton(),
                  ],
                  gap,
                  SizedBox(
                    width: fit.search,
                    child: MacSearchField(
                      key: ValueKey(pane),
                      pane: pane,
                      round: fit.search <= round,
                    ),
                  ),
                  gap,
                  SizedBox(width: bar.buttons),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Where the tab in front has been, the newest on top and the one on screen
/// marked. The nearest dozen each way.
void _showHistory(BuildContext context, WidgetRef ref, int pane, Rect button) {
  final ctrl = ref.read(paneProvider(pane).notifier);
  final tab = ctrl.currentTab;
  final places = ctrl.places;
  final now = ctrl.placeIndex;
  showMacMenuRows(context, [
    for (var i = min(places.length - 1, now + 12); i >= max(0, now - 12); i--)
      KitMenuItem(
        label: macFolderName(places[i].remote, places[i].path),
        art: MacIcon(
          places[i].remote == null
              ? Glyph.computer
              : macFolderGlyph(places[i].remote!, places[i].path),
        ),
        mark: CommandMark.radio,
        on: i == now,
        onSelected: () {
          // Keys work while a menu is open, so the step may have moved.
          if (!identical(ctrl.currentTab, tab)) return;
          final visit = places[i].visit;
          unawaited(
            ctrl.goToPlace(ctrl.places.indexWhere((p) => p.visit == visit)),
          );
        },
      ),
  ], below: button);
}

/// Stops the listing or the search, once it has taken a moment. It takes its
/// room from the empty part, so nothing else moves.
class _Stop extends ConsumerStatefulWidget {
  const _Stop({super.key, required this.pane});
  final int pane;

  @override
  ConsumerState<_Stop> createState() => _StopState();
}

class _StopState extends ConsumerState<_Stop> {
  Timer? _wait;
  bool _shown = false;

  @override
  void dispose() {
    _wait?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final provider = paneProvider(widget.pane);
    final (busy, scanning, title) = ref.watch(
      provider.select(
        (s) => (
          s.isListing || s.search.status == SearchScanStatus.scanning,
          s.search.status == SearchScanStatus.scanning,
          macTitle(s),
        ),
      ),
    );
    if (!busy) {
      _wait?.cancel();
      _wait = null;
      _shown = false;
      return const SizedBox.shrink();
    }
    _wait ??= Timer(const Duration(milliseconds: 500), () {
      if (mounted) setState(() => _shown = true);
    });
    if (!_shown) return const SizedBox.shrink();
    return MacToolbarButton(
      glyph: Glyph.close,
      label: 'Stop',
      tooltip: scanning ? 'Stop searching $title' : 'Stop loading $title',
      onPressed: () {
        final ctrl = ref.read(provider.notifier);
        ctrl.cancelSearch();
        ctrl.stop();
      },
    );
  }
}

/// Everything else, below what had to leave the toolbar.
class _More extends ConsumerWidget {
  const _More({required this.gone});
  final List<AppCommand> gone;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void open(BuildContext context, Rect button) {
      final groups = macMenuGroups(MacMenu.more);
      final there = {for (final g in groups) ...g};
      final extra = [
        for (final c in gone)
          if (!there.contains(c)) c,
      ];
      showMacMenuRows(
        context,
        macMenuRows(CommandScope(context, ref), [
          if (extra.isNotEmpty) extra,
          ...groups,
        ]),
        below: button,
      );
    }

    return MacToolbarButton(
      glyph: Glyph.more,
      label: 'More',
      onPressed: () {
        final box = context.findRenderObject()! as RenderBox;
        open(context, box.localToGlobal(Offset.zero) & box.size);
      },
      onMenu: open,
    );
  }
}
